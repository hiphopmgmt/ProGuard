insert into proguard_private.nautical_technical_fields(field_key,kind,options) values
('lifejackets_expiry','date','[]'::jsonb)
on conflict (field_key) do nothing;

create function proguard_private.nautical_profile_date(p jsonb, k text) returns date
language sql immutable set search_path='' as $$
 select case when coalesce(p->>k,'') ~ '^\d{4}-\d{2}-\d{2}$' then (p->>k)::date else null end
$$;
revoke all on function proguard_private.nautical_profile_date(jsonb,text) from public,anon,authenticated;

create or replace function proguard_private.nautical_garage_read() returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if not proguard_private.nautical_staff() then raise exception 'Access denied' using errcode='42501';end if;
 return jsonb_build_object(
  'blocks',(select coalesce(jsonb_agg(b.code order by b.code),'[]'::jsonb) from proguard_private.nautical_berth_blocks b),
  'slips',(select coalesce(jsonb_agg(jsonb_build_object(
    'code',s.code,'block',s.block_code,'occupied',s.vessel_id is not null,
    'vessel_id',case when v.id is not null and proguard_private.nautical_can_vessel(v.department_id,v.department_ids) then v.id end,
    'name',case when v.id is not null and proguard_private.nautical_can_vessel(v.department_id,v.department_ids) then v.name end,
    'registration',case when v.id is not null and proguard_private.nautical_can_vessel(v.department_id,v.department_ids) then v.registration end,
    'owner_name',case when v.id is not null and proguard_private.nautical_can_vessel(v.department_id,v.department_ids) then o.name end,
    'stage',case when v.id is not null and proguard_private.nautical_can_vessel(v.department_id,v.department_ids) then c.stage end,
    'fuel_percent',case when v.id is not null and proguard_private.nautical_can_vessel(v.department_id,v.department_ids) then v.fuel_percent end,
    'trips',case when v.id is not null and proguard_private.nautical_can_vessel(v.department_id,v.department_ids) then coalesce((select count(*)::int from proguard_private.nautical_cycles c where c.vessel_id=v.id and (c.actual_departure is not null or c.stage in ('navigating','ascent','returned'))),0) else 0 end,
    'has_photo',case when v.id is not null and proguard_private.nautical_can_vessel(v.department_id,v.department_ids) then exists(select 1 from proguard_private.nautical_photos p where p.vessel_id=v.id) else false end,
    'version',case when v.id is not null and proguard_private.nautical_can_vessel(v.department_id,v.department_ids) then v.version end
   ) order by s.code),'[]'::jsonb)
   from proguard_private.nautical_slips s
   left join proguard_private.nautical_vessels v on v.id=s.vessel_id
   left join public.customers o on o.id=v.owner_id
   left join lateral (select stage from proguard_private.nautical_cycles c0 where c0.vessel_id=v.id order by c0.requested_at desc limit 1) c on true)
 );
end $$;

create function proguard_private.nautical_usage_digest(p_days int) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare today date:=(now() at time zone 'America/Fortaleza')::date; result jsonb;
begin
 if not proguard_private.nautical_staff() or p_days is null or p_days not between 1 and 90 then raise exception 'Access or horizon invalid' using errcode='42501';end if;
 with visible as (
  select v.* from proguard_private.nautical_vessels v where proguard_private.nautical_can_vessel(v.department_id,v.department_ids)
 ), latest as (
  select distinct on (c.vessel_id) c.vessel_id,c.stage,c.completed_at from proguard_private.nautical_cycles c join visible v on v.id=c.vessel_id order by c.vessel_id,c.requested_at desc
 ), trips as (
  select c.vessel_id,
   count(*) filter (where c.actual_departure is not null or c.stage in ('navigating','ascent','returned'))::int trips,
   count(*) filter (where c.actual_departure is not null and c.actual_departure>=now()-interval '90 days')::int trips90
  from proguard_private.nautical_cycles c join visible v on v.id=c.vessel_id group by c.vessel_id
 ), dates as (
  select v.id,v.name,v.registration,x.label,x.due,(x.due-today)::int days_left,'vessel'::text entity
  from visible v
  cross join lateral (values
   (case when v.technical_profile->>'title_kind' in ('TIE','TIEM (documento anterior)') then 'TIE' else 'Título de inscrição' end, proguard_private.nautical_profile_date(v.technical_profile,'title_expiry')),
   ('DPEM', proguard_private.nautical_profile_date(v.technical_profile,'dpem_expiry')),
   ('Apólice de seguro', proguard_private.nautical_profile_date(v.technical_profile,'insurance_expiry')),
   ('Extintores', proguard_private.nautical_profile_date(v.technical_profile,'extinguishers_expiry')),
   ('Coletes', proguard_private.nautical_profile_date(v.technical_profile,'lifejackets_expiry')),
   ('Sinalizadores', proguard_private.nautical_profile_date(v.technical_profile,'signals_expiry')),
   ('Vistoria', proguard_private.nautical_profile_date(v.technical_profile,'next_survey'))
  ) x(label,due)
  where x.due is not null and x.due<=today+p_days
  union all
  select p.id,p.name,'',c.kind||' · '||c.category,c.expires_on,(c.expires_on-today)::int,'pilot'
  from proguard_private.nautical_pilots p
  join proguard_private.nautical_credentials c on c.pilot_id=p.id
  where c.expires_on is not null and c.expires_on<=today+p_days and proguard_private.nautical_access(p.department_id)
 )
 select jsonb_build_object(
  'idle',coalesce((select jsonb_agg(jsonb_build_object('id',q.id,'name',q.name,'registration',q.registration,'days',q.days) order by q.days desc,q.name) from (
    select v.id,v.name,v.registration,greatest(0,(today-coalesce(l.completed_at,v.last_ascent,v.created_at)::date))::int days
    from visible v left join latest l on l.vessel_id=v.id
    where l.stage is null or l.stage='returned'
    order by days desc,v.name limit 12) q),'[]'::jsonb),
  'used',coalesce((select jsonb_agg(jsonb_build_object('id',q.id,'name',q.name,'registration',q.registration,'trips',q.trips) order by q.trips desc,q.name) from (
    select v.id,v.name,v.registration,coalesce(t.trips,0) trips from visible v left join trips t on t.vessel_id=v.id
    order by trips desc,v.name limit 12) q),'[]'::jsonb),
  'failures',coalesce((select jsonb_agg(jsonb_build_object('id',q.id,'name',q.name,'registration',q.registration,'failures',q.failures,'last',q.last_on) order by q.failures desc,q.last_on desc) from (
    select v.id,v.name,v.registration,count(m.id)::int failures,max(m.created_at)::date last_on
    from visible v
    join public.company_assets a on a.department_id=v.department_id and a.category='vessel' and lower(trim(a.name))=lower(trim(v.name))
    join public.maintenance_orders m on m.asset_id=a.id and m.kind='corrective' and m.status<>'cancelled'
    group by v.id,v.name,v.registration
    order by failures desc,last_on desc limit 12) q),'[]'::jsonb),
  'fuel',coalesce((select jsonb_agg(jsonb_build_object('id',q.id,'name',q.name,'registration',q.registration,'percent',q.percent,'liters',q.liters,'tank',q.tank,'trips90',q.trips90,'requested',q.requested) order by q.requested desc,q.percent nulls last,q.trips90 desc) from (
    select v.id,v.name,v.registration,v.fuel_percent percent,v.fuel_liters liters,
     case when coalesce(v.technical_profile->>'fuel_tank_l','') ~ '^[0-9]+(\.[0-9]+)?$' then (v.technical_profile->>'fuel_tank_l')::numeric end tank,
     coalesce(t.trips90,0) trips90,(v.technical_profile->>'fuel_request'='Solicitado') requested
    from visible v left join trips t on t.vessel_id=v.id
    where v.fuel_percent is not null or v.fuel_liters is not null or v.technical_profile->>'fuel_request'='Solicitado' or coalesce(t.trips90,0)>0
    order by requested desc,v.fuel_percent nulls last,trips90 desc limit 30) q),'[]'::jsonb),
  'expiries',coalesce((select jsonb_agg(jsonb_build_object('id',q.id,'name',q.name,'registration',q.registration,'label',q.label,'due',q.due,'days_left',q.days_left,'entity',q.entity) order by q.due,q.name) from (
    select id,name,registration,label,due,days_left,entity from dates order by due,name limit 40) q),'[]'::jsonb),
  'lifejackets_undated',(select count(*)::int from visible v where (coalesce(v.technical_profile->>'lifejackets_adult','') ~ '^[1-9]' or coalesce(v.technical_profile->>'lifejackets_child','') ~ '^[1-9]') and proguard_private.nautical_profile_date(v.technical_profile,'lifejackets_expiry') is null)
 ) into result;
 return result;
end $$;

create function public.nautical_usage_digest(p_days int) returns jsonb
language sql stable security invoker set search_path='' as $$ select proguard_private.nautical_usage_digest(p_days) $$;

revoke execute on function proguard_private.nautical_usage_digest(int),public.nautical_usage_digest(int) from public,anon,authenticated;
grant execute on function proguard_private.nautical_usage_digest(int),public.nautical_usage_digest(int) to authenticated;
