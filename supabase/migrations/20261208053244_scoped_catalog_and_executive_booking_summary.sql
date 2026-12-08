
-- Externally authenticated employees are not yet mapped to ERP identities.
alter table public.mary_review_requests add constraint mary_finance_internal_only check(action_type<>'financial_question' or channel='erp');
create function proguard_private.list_staff_services() returns table(id uuid,department_id uuid,code text,name text,kind text,pricing_unit text,minimum_minutes integer,buffer_before_minutes integer,buffer_after_minutes integer)
language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null then raise exception 'Access denied' using errcode='42501'; end if;
 return query select s.id,s.department_id,s.code,s.name,s.kind,s.pricing_unit,s.minimum_minutes,s.buffer_before_minutes,s.buffer_after_minutes from proguard_private.services s where s.active and public.can_access_crm(s.department_id) order by s.name,s.id limit 500;
end; $$;
revoke all on function proguard_private.list_staff_services() from public,anon,authenticated;
grant execute on function proguard_private.list_staff_services() to authenticated;
create function public.list_staff_services() returns table(id uuid,department_id uuid,code text,name text,kind text,pricing_unit text,minimum_minutes integer,buffer_before_minutes integer,buffer_after_minutes integer)
language sql stable security invoker set search_path='' as $$ select * from proguard_private.list_staff_services(); $$;
revoke all on function public.list_staff_services() from public,anon,authenticated;
grant execute on function public.list_staff_services() to authenticated;
-- Candidate exclusive resources only; never promises availability until atomic hold succeeds.
create function proguard_private.find_exclusive_resources(p_service uuid,p_start timestamptz,p_end timestamptz) returns table(id uuid,name text)
language plpgsql stable security definer set search_path='' as $$
declare s proguard_private.services%rowtype; requested tstzrange;
begin
 if auth.uid() is null or p_start is null or p_end is null or p_start<=now() or p_end<=p_start or p_end-p_start>interval '365 days' then raise exception 'Invalid query' using errcode='22023'; end if;
 select * into s from proguard_private.services where services.id=p_service and active;
 if not found or not public.can_access_crm(s.department_id) then raise exception 'Access denied' using errcode='42501'; end if;
 if s.minimum_minutes is not null and p_end-p_start<make_interval(mins=>s.minimum_minutes) then raise exception 'Duration too short' using errcode='23514'; end if;
 requested:=tstzrange(p_start-make_interval(mins=>s.buffer_before_minutes),p_end+make_interval(mins=>s.buffer_after_minutes),'[)');
 return query select r.id,r.name from proguard_private.service_resources sr join proguard_private.booking_resources r on r.id=sr.resource_id
 where sr.service_id=s.id and r.active and r.department_id=s.department_id and r.kind=s.kind and not exists(select 1 from proguard_private.booking_allocations a where a.resource_id=r.id and a.blocks and a.slot&&requested) order by r.name,r.id limit 500;
end; $$;
revoke all on function proguard_private.find_exclusive_resources(uuid,timestamptz,timestamptz) from public,anon,authenticated;
grant execute on function proguard_private.find_exclusive_resources(uuid,timestamptz,timestamptz) to authenticated;
create function public.find_exclusive_resources(p_service uuid,p_start timestamptz,p_end timestamptz) returns table(id uuid,name text)
language sql stable security invoker set search_path='' as $$ select * from proguard_private.find_exclusive_resources(p_service,p_start,p_end); $$;
revoke all on function public.find_exclusive_resources(uuid,timestamptz,timestamptz) from public,anon,authenticated;
grant execute on function public.find_exclusive_resources(uuid,timestamptz,timestamptz) to authenticated;
create function proguard_private.staff_booking_summary(p_from timestamptz,p_to timestamptz) returns table(department_id uuid,status text,booking_count bigint)
language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or p_from is null or p_to is null or p_to<=p_from or p_to-p_from>interval '366 days' then raise exception 'Invalid query' using errcode='22023'; end if;
 return query select b.department_id,b.status,count(*) from proguard_private.bookings b where b.service_start>=p_from and b.service_start<p_to and public.can_access_crm(b.department_id) group by b.department_id,b.status;
end; $$;
revoke all on function proguard_private.staff_booking_summary(timestamptz,timestamptz) from public,anon,authenticated;
grant execute on function proguard_private.staff_booking_summary(timestamptz,timestamptz) to authenticated;
create function public.staff_booking_summary(p_from timestamptz,p_to timestamptz) returns table(department_id uuid,status text,booking_count bigint)
language sql stable security invoker set search_path='' as $$ select * from proguard_private.staff_booking_summary(p_from,p_to); $$;
revoke all on function public.staff_booking_summary(timestamptz,timestamptz) from public,anon,authenticated;
grant execute on function public.staff_booking_summary(timestamptz,timestamptz) to authenticated;
