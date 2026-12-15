-- Keep the geometry, current operation and care counters in the same read snapshot.
-- Do not attach technical documents, photo bytes or the CRM directory to the map.
create function proguard_private.garage_snapshot() returns jsonb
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
        e.planned, e.label='Retorno previsto' and e.time<now() and c.stage in ('navigating','ascent') as late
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
          exists(select 1 from proguard_private.nautical_photos p where p.vessel_id=v.id) has_photo
        from visible v
      ) x),'[]'::jsonb),
      'schedule',coalesce((select jsonb_agg(to_jsonb(s) order by s.time,s.name) from schedule s),'[]'::jsonb),
      'care',public.garage_care_summary()
    )
  );
end $$;

-- Load extended data only after opening the drawer. Access is rechecked on every read.
create function proguard_private.garage_detail(p_vessel uuid) returns jsonb
language sql stable security definer set search_path='' as $$
  select to_jsonb(info) from (
    select v.id, v.version, v.owner_id, d.name department, v.technical_profile, v.notes, v.capacity,
      v.fuel_liters, v.last_launch, v.last_ascent, v.engine_interval_days, v.fuel_warning_percent,
      c.responsible, c.occupancy, c.destination, c.actual_departure, c.actual_return,
      coalesce((select jsonb_agg(jsonb_build_object('id',f.id,'filename',f.filename,'kind',f.kind) order by f.created_at)
        from proguard_private.nautical_files f where f.vessel_id=v.id),'[]'::jsonb) files,
      coalesce((select jsonb_agg(to_jsonb(h) order by h.created_at desc) from (
        select e.operation,e.next_stage,e.evidence,e.created_at from proguard_private.nautical_events e
        where e.vessel_id=v.id order by e.created_at desc limit 30
      ) h),'[]'::jsonb) history
    from proguard_private.nautical_vessels v join public.departments d on d.id=v.department_id
    left join lateral (
      select * from proguard_private.nautical_cycles c where c.vessel_id=v.id order by c.requested_at desc limit 1
    ) c on true
    where v.id=p_vessel and auth.uid() is not null
      and proguard_private.nautical_can_vessel(v.department_id,v.department_ids)
  ) info
$$;

create function public.garage_snapshot() returns jsonb language sql stable security invoker set search_path=''
  as $$ select proguard_private.garage_snapshot() $$;
create function public.garage_detail(p_vessel uuid) returns jsonb language sql stable security invoker set search_path=''
  as $$ select proguard_private.garage_detail(p_vessel) $$;
revoke execute on function proguard_private.garage_snapshot(),public.garage_snapshot(),
  proguard_private.garage_detail(uuid),public.garage_detail(uuid) from public,anon,service_role;
grant execute on function proguard_private.garage_snapshot(),public.garage_snapshot(),
  proguard_private.garage_detail(uuid),public.garage_detail(uuid) to authenticated;

-- Publish a single opaque invalidation token, never the private operational tables.
create table public.garage_revision (
  singleton boolean primary key default true check(singleton),
  revision uuid not null default gen_random_uuid()
);
insert into public.garage_revision default values;
alter table public.garage_revision enable row level security;
revoke all on public.garage_revision from public, anon, authenticated, service_role;
grant select on public.garage_revision to authenticated;
create policy garage_revision_staff on public.garage_revision for select to authenticated
  using (exists(select 1 from public.departments where name in
    ('Marina','Garagem Náutica','Zeladoria Náutica','Aluguel de Embarcações','Venda de Embarcações')
    and public.can_access_crm(id)));
create function proguard_private.garage_invalidate() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  update public.garage_revision set revision=gen_random_uuid();
  return null;
end $$;
revoke execute on function proguard_private.garage_invalidate() from public,anon,authenticated,service_role;
do $$
declare t text;
begin
  foreach t in array array['nautical_slips','nautical_berth_blocks','nautical_vessels','nautical_cycles',
    'nautical_files','nautical_photos','nautical_finance_links','garage_care_jobs','garage_inspections'] loop
    execute format('create trigger garage_changed after insert or update or delete on proguard_private.%I
      for each statement execute function proguard_private.garage_invalidate()',t);
  end loop;
  if exists(select 1 from pg_publication where pubname='supabase_realtime' and not puballtables) then
    alter publication supabase_realtime add table public.garage_revision;
  end if;
end $$;
