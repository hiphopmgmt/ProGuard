-- The registration form stores the title and the uploaded file. The board needs the
-- file name so the vessel sheet can open it again, without sending the bytes in the list.
CREATE OR REPLACE FUNCTION proguard_private.nautical_board()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a uuid:=auth.uid();
begin
 if a is null or not exists(select 1 from public.memberships where user_id=a and active) then raise exception 'Staff required' using errcode='42501';end if;
 return jsonb_build_object('vessels',coalesce((select jsonb_agg(to_jsonb(x) order by x.updated_at desc) from (
 select v.id,v.department_id,v.department_ids,d.name department,v.name,v.registration,v.owner_id,o.name owner_name,v.capacity,v.fuel_liters,v.fuel_percent,v.trailer,v.last_engine_turn,v.last_launch,v.last_ascent,v.notes,v.version,v.updated_at,v.engine_interval_days,v.fuel_warning_percent,v.technical_profile,
 (select count(*) from jsonb_each_text(v.technical_profile) kv where case when kv.key in ('title_expiry','csn_expiry','crew_certificate_expiry','radio_expiry','insurance_expiry','dpem_expiry','extinguishers_expiry','signals_expiry','next_survey') then kv.value::date < (now() at time zone 'America/Fortaleza')::date else false end) recorded_expired_dates,
 (v.engine_interval_days is not null and (v.last_engine_turn is null or v.last_engine_turn+make_interval(days=>v.engine_interval_days)<=now())) engine_due,
 (v.fuel_warning_percent is not null and v.fuel_percent is not null and v.fuel_percent<=v.fuel_warning_percent) fuel_low,
 c.id cycle_id,c.stage,c.requested_at,c.planned_departure,c.planned_return,c.actual_departure,c.actual_return,c.completed_at,c.occupancy,c.responsible,c.destination,
 exists(select 1 from proguard_private.nautical_photos p where p.vessel_id=v.id) has_photo,
 (select coalesce(jsonb_agg(jsonb_build_object('id',f.id,'kind',f.kind,'filename',f.filename,'mime',f.mime,'created_at',f.created_at) order by f.created_at),'[]'::jsonb) from proguard_private.nautical_files f where f.vessel_id=v.id) files,
 (select count(*) from proguard_private.nautical_finance_links l where l.vessel_id=v.id) finance_link_count,
 (select count(*) from proguard_private.nautical_finance_links l join public.finance_obligations f on f.id=l.obligation_id where l.vessel_id=v.id and f.amount_minor>coalesce((select sum(m.amount_minor) from public.finance_cash_movements m where m.obligation_id=f.id),0)) finance_pending,
 (select count(*) from proguard_private.nautical_finance_links l join public.finance_obligations f on f.id=l.obligation_id where l.vessel_id=v.id and f.due_date<(now() at time zone 'America/Fortaleza')::date and f.amount_minor>coalesce((select sum(m.amount_minor) from public.finance_cash_movements m where m.obligation_id=f.id),0)) finance_overdue,
 (select coalesce(sum(greatest(f.amount_minor-coalesce((select sum(m.amount_minor) from public.finance_cash_movements m where m.obligation_id=f.id),0),0)),0) from proguard_private.nautical_finance_links l join public.finance_obligations f on f.id=l.obligation_id where l.vessel_id=v.id) finance_remaining_minor,
 (select coalesce(jsonb_agg(to_jsonb(e) order by e.created_at desc),'[]'::jsonb) from (select operation,prior_stage,next_stage,source,evidence,created_at from proguard_private.nautical_events where vessel_id=v.id order by created_at desc limit 15)e) history
 from proguard_private.nautical_vessels v join public.departments d on d.id=v.department_id join public.customers o on o.id=v.owner_id
 left join lateral (select * from proguard_private.nautical_cycles c0 where c0.vessel_id=v.id order by c0.requested_at desc limit 1)c on true
 where proguard_private.nautical_can_vessel(v.department_id, v.department_ids) order by v.updated_at desc limit 300)x),'[]'::jsonb),
 'departments',coalesce((select jsonb_agg(jsonb_build_object('id',d.id,'name',d.name) order by d.name) from public.departments d where proguard_private.nautical_access(d.id)),'[]'::jsonb),
 'owners',coalesce((select jsonb_agg(jsonb_build_object('id',x.id,'name',x.name,'department_id',x.department_id) order by x.name) from (select id,name,department_id from public.customers where archived_at is null and (proguard_private.nautical_access(department_id) or (proguard_private.ops_is_admin() and department_id in (select id from public.departments where name='Comercial'))) order by name limit 1000)x),'[]'::jsonb),
 'obligations',case when proguard_private.ops_is_admin() then coalesce((select jsonb_agg(to_jsonb(x)) from (select f.id,f.department_id,f.description,f.amount_minor,f.due_date from public.finance_obligations f where f.direction='receivable' and proguard_private.nautical_dept(f.department_id) and not exists(select 1 from proguard_private.nautical_finance_links l where l.obligation_id=f.id) order by f.created_at desc limit 300)x),'[]'::jsonb) else '[]'::jsonb end);
end;$function$;

create function proguard_private.nautical_file_read(p_file uuid) returns jsonb
language sql stable security definer set search_path='' as $$
 select jsonb_build_object('mime',f.mime,'filename',f.filename,'base64',encode(f.bytes,'base64'))
 from proguard_private.nautical_files f
 join proguard_private.nautical_vessels v on v.id=f.vessel_id
 where f.id=p_file and auth.uid() is not null and proguard_private.nautical_can_vessel(v.department_id, v.department_ids)
$$;
revoke execute on function proguard_private.nautical_file_read(uuid) from public,anon,authenticated;
create function public.nautical_file_read(p_file uuid) returns jsonb
language sql stable security invoker set search_path='' as $$ select proguard_private.nautical_file_read(p_file) $$;
revoke execute on function public.nautical_file_read(uuid) from public,anon;
grant execute on function proguard_private.nautical_file_read(uuid), public.nautical_file_read(uuid) to authenticated;
