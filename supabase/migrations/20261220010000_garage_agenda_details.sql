-- Add the trip responsible person and movement details to the garage agenda read.
-- The function stays a scoped snapshot. No new write path and no extra tables.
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
          exists(select 1 from proguard_private.nautical_photos p where p.vessel_id=v.id) has_photo
        from visible v
      ) x),'[]'::jsonb),
      'schedule',coalesce((select jsonb_agg(to_jsonb(s) order by s.time,s.name) from schedule s),'[]'::jsonb),
      'care',public.garage_care_summary()
    )
  );
end $$;
