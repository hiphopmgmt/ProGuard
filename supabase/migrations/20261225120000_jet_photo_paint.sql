-- Store only a validated palette alongside the version-checked principal image.
alter table proguard_private.nautical_photos add column jet_paint jsonb
 check (jet_paint is null or (
  jsonb_typeof(jet_paint)='object'
  and jet_paint ?& array['hull','panel','seat','hood']
  and (jet_paint - array['hull','panel','seat','hood'])='{}'::jsonb
  and coalesce(jet_paint->>'hull','') ~ '^#[0-9a-fA-F]{6}$'
  and coalesce(jet_paint->>'panel','') ~ '^#[0-9a-fA-F]{6}$'
  and coalesce(jet_paint->>'seat','') ~ '^#[0-9a-fA-F]{6}$'
  and coalesce(jet_paint->>'hood','') ~ '^#[0-9a-fA-F]{6}$'
 ));

create function proguard_private.nautical_photo_put(p_vessel uuid,p_mime text,p_base64 text,p_version bigint,p_paint jsonb) returns boolean language plpgsql security definer set search_path='' as $$
declare v proguard_private.nautical_vessels%rowtype; b bytea;
begin
 select * into v from proguard_private.nautical_vessels where id=p_vessel for update;
 if auth.uid() is null or not found or not proguard_private.nautical_can_vessel(v.department_id, v.department_ids) then raise exception 'Access denied' using errcode='42501';end if;
 if v.version is distinct from p_version or p_base64 is null or char_length(p_base64)>470000 or p_mime not in ('image/jpeg','image/png') then raise exception 'Invalid photo/version' using errcode='22023';end if;
 b:=decode(p_base64,'base64');
 if octet_length(b) not between 16 and 350000 or (p_mime='image/jpeg' and substring(b from 1 for 3)<>decode('ffd8ff','hex')) or (p_mime='image/png' and substring(b from 1 for 8)<>decode('89504e470d0a1a0a','hex')) then raise exception 'Invalid image' using errcode='22023';end if;
 insert into proguard_private.nautical_photos(vessel_id,mime,bytes,jet_paint) values(v.id,p_mime,b,p_paint) on conflict(vessel_id) do update set jet_paint=excluded.jet_paint,mime=excluded.mime,bytes=excluded.bytes,updated_at=clock_timestamp();
 update proguard_private.nautical_vessels set version=version+1,updated_at=clock_timestamp() where id=v.id;
 insert into proguard_private.nautical_events(vessel_id,actor_id,source,operation) values(v.id,auth.uid(),'erp','photo_updated');return true;
end;$$;

-- Replacements from older clients clear any prior paint.
create or replace function proguard_private.nautical_photo_put(p_vessel uuid,p_mime text,p_base64 text,p_version bigint)
 returns boolean language sql security invoker set search_path='' as $$
 select proguard_private.nautical_photo_put(p_vessel,p_mime,p_base64,p_version,null)
$$;
create function public.nautical_photo_put(p_vessel uuid,p_mime text,p_base64 text,p_version bigint,p_paint jsonb)
 returns boolean language sql security invoker set search_path='' as $$
 select proguard_private.nautical_photo_put(p_vessel,p_mime,p_base64,p_version,p_paint)
$$;
revoke execute on function public.nautical_photo_put(uuid,text,text,bigint,jsonb),
 proguard_private.nautical_photo_put(uuid,text,text,bigint,jsonb) from public,anon,authenticated;
grant execute on function public.nautical_photo_put(uuid,text,text,bigint,jsonb),
 proguard_private.nautical_photo_put(uuid,text,text,bigint,jsonb) to authenticated;

-- Join only to authorized vessels. Never include image bytes in the map.
create or replace function proguard_private.garage_snapshot() returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare
  layout jsonb := proguard_private.nautical_garage_read();
  day_start timestamptz := date_trunc('day',now(),'America/Fortaleza');
  is_admin boolean := proguard_private.ops_is_admin();
begin
  return (
    with visible as materialized (
      select v.*, o.name owner_name, s.code, c.stage, c.planned_departure, c.planned_return
      from proguard_private.nautical_vessels v
      join public.customers o on o.id=v.owner_id
      left join proguard_private.nautical_slips s on s.vessel_id=v.id
      left join lateral (
        select * from proguard_private.nautical_cycles c where c.vessel_id=v.id
        order by c.requested_at desc limit 1
      ) c on true
      where proguard_private.nautical_can_vessel(v.department_id,v.department_ids)
    ), schedule as (
      select v.id vessel_id, v.name, v.code, c.stage, e.time, e.label,
        e.planned, e.label='Retorno previsto' and e.time<now() and c.stage in ('navigating','ascent') as late,
        v.owner_name, c.responsible, c.destination, c.occupancy,
        c.planned_departure, c.planned_return
      from visible v join proguard_private.nautical_cycles c on c.vessel_id=v.id
      cross join lateral (values
        (coalesce(c.actual_departure,c.planned_departure), c.planned_departure,
          case when c.actual_departure is not null then 'Saída realizada' else 'Saída prevista' end),
        (coalesce(c.actual_return,c.completed_at,c.planned_return), c.planned_return,
          case when c.actual_return is not null or c.completed_at is not null then 'Retorno realizado' else 'Retorno previsto' end)
      ) e(time,planned,label)
      where (e.time>=day_start and e.time<day_start+interval '24 hours')
        or (e.label='Retorno previsto' and e.time<day_start and c.stage in ('navigating','ascent'))
    )
    select jsonb_build_object(
      'blocks',layout->'blocks',
      'slips',coalesce((select jsonb_agg(
        (case when is_admin then item else item-'finance_pending' end)
        || jsonb_build_object('rules',s.rules) order by s.code)
        from jsonb_array_elements(layout->'slips') item
        join proguard_private.nautical_slips s on s.code=item->>'code'),'[]'::jsonb),
      'vessels',coalesce((select jsonb_agg(to_jsonb(x) order by x.name) from (
        select v.id vessel_id, v.department_id, v.name, v.registration, v.owner_name, v.version,
          v.stage, v.planned_departure, v.planned_return, v.trailer, v.fuel_percent, v.last_engine_turn,
          v.technical_profile->>'vessel_type' vessel_type, v.technical_profile->>'manufacturer' manufacturer,
          v.technical_profile->>'model' model, v.technical_profile->>'hull_color' hull_color,
          v.technical_profile->>'length_m' length_m, v.technical_profile->>'beam_m' beam_m,
          v.technical_profile->>'height_m' height_m, v.technical_profile->>'displacement_kg' displacement_kg,
          coalesce(v.last_launch,v.last_ascent) last_use,
          (v.engine_interval_days is not null and (v.last_engine_turn is null or
            v.last_engine_turn+make_interval(days=>v.engine_interval_days)<=now())) engine_due,
          coalesce(v.fuel_percent<=v.fuel_warning_percent,false) or
            coalesce(v.technical_profile->>'fuel_request'='Solicitado',false) fuel_alert,
          p.vessel_id is not null has_photo, p.jet_paint, p.updated_at photo_revision
        from visible v left join proguard_private.nautical_photos p on p.vessel_id=v.id
      ) x),'[]'::jsonb),
      'schedule',coalesce((select jsonb_agg(to_jsonb(s) order by s.time,s.name) from schedule s),'[]'::jsonb),
      'care',public.garage_care_summary()
    )
  );
end $$;
