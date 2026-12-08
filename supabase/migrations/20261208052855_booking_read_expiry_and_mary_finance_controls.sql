
-- Staff-only booking read model. No inferred prices or availability.
create function proguard_private.list_staff_bookings(p_from timestamptz,p_to timestamptz) returns table(id uuid,code text,department_id uuid,kind text,status text,service_start timestamptz,service_end timestamptz,hold_expires_at timestamptz,version bigint)
language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or p_from is null or p_to is null or p_to<=p_from or p_to-p_from>interval '366 days' then raise exception 'Invalid query' using errcode='22023'; end if;
 return query select b.id,c.code,b.department_id,b.kind,b.status,b.service_start,b.service_end,b.hold_expires_at,b.version
 from proguard_private.bookings b left join proguard_private.booking_codes c on c.booking_id=b.id and c.is_current
 where b.service_start<p_to and b.service_end>p_from and public.can_access_crm(b.department_id)
 order by b.service_start,b.id limit 500;
end; $$;
revoke all on function proguard_private.list_staff_bookings(timestamptz,timestamptz) from public,anon,authenticated;
grant execute on function proguard_private.list_staff_bookings(timestamptz,timestamptz) to authenticated;
create function public.list_staff_bookings(p_from timestamptz,p_to timestamptz) returns table(id uuid,code text,department_id uuid,kind text,status text,service_start timestamptz,service_end timestamptz,hold_expires_at timestamptz,version bigint)
language sql stable security invoker set search_path='' as $$ select * from proguard_private.list_staff_bookings(p_from,p_to); $$;
revoke all on function public.list_staff_bookings(timestamptz,timestamptz) from public,anon,authenticated;
grant execute on function public.list_staff_bookings(timestamptz,timestamptz) to authenticated;
-- Worker-only expiry batch; no schedule installed and no messaging.
create function proguard_private.expire_booking_holds(p_limit integer default 100) returns integer
language plpgsql security invoker set search_path='' as $$
declare b proguard_private.bookings%rowtype; n integer:=0;
begin
 if p_limit is null or p_limit not between 1 and 500 then raise exception 'Invalid batch size' using errcode='22023'; end if;
 for b in select * from proguard_private.bookings where status in ('HELD','PENDING_PAYMENT') and hold_expires_at<=clock_timestamp() order by hold_expires_at limit p_limit for update skip locked loop
 update proguard_private.bookings set status='EXPIRED',version=version+1 where id=b.id;
 update proguard_private.booking_allocations set blocks=false where booking_id=b.id and reason='booking';
 insert into proguard_private.booking_events(booking_id,version,event_type,prior_status,next_status) values(b.id,b.version+1,'EXPIRE',b.status,'EXPIRED');
 insert into proguard_private.outbox(event_key,aggregate_id,event_type,payload) values(b.id::text||':'||(b.version+1),b.id,'booking.expired',jsonb_build_object('booking_id',b.id,'version',b.version+1));
 n:=n+1;
 end loop;
 return n;
end; $$;
revoke all on function proguard_private.expire_booking_holds(integer) from public,anon,authenticated;
-- Financial questions and their summaries use finance authorization, not general CRM access.
drop policy mary_review_read on public.mary_review_requests;
drop policy mary_review_create on public.mary_review_requests;
create policy mary_review_read on public.mary_review_requests for select to authenticated using(case when action_type='financial_question' then public.can_access_finance(department_id) else public.can_access_crm(department_id) end);
create policy mary_review_create on public.mary_review_requests for insert to authenticated with check(created_by=(select auth.uid()) and status='pending' and case when action_type='financial_question' then public.can_access_finance(department_id) else public.can_access_crm(department_id) end);
alter table public.mary_review_requests add column reviewed_by uuid, add column reviewed_at timestamptz;
create function public.can_review_mary(dept uuid,action text) returns boolean language sql stable security invoker set search_path='' as $$
 select exists(select 1 from public.memberships m where m.user_id=(select auth.uid()) and m.active and (select auth.jwt()->>'aal')='aal2' and (m.role='admin' or (m.department_id=dept and ((m.role='finance' and action='financial_question') or (m.role='manager' and action<>'financial_question')))));
$$;
revoke all on function public.can_review_mary(uuid,text) from public,anon,authenticated;
grant execute on function public.can_review_mary(uuid,text) to authenticated;
grant update(status) on public.mary_review_requests to authenticated;
create policy mary_review_decide on public.mary_review_requests for update to authenticated using(status='pending' and public.can_review_mary(department_id,action_type) and created_by<>(select auth.uid())) with check(status in ('approved','rejected') and public.can_review_mary(department_id,action_type) and created_by<>(select auth.uid()));
create function proguard_private.mary_review_stamp() returns trigger language plpgsql security invoker set search_path='' as $$
begin new.reviewed_by:=auth.uid();new.reviewed_at:=now();return new;end; $$;
revoke all on function proguard_private.mary_review_stamp() from public,anon,authenticated;
create trigger mary_review_stamp before update on public.mary_review_requests for each row execute function proguard_private.mary_review_stamp();
create trigger mary_review_decision_audit after update on public.mary_review_requests for each row execute function proguard_private.erp_record_audit();
-- Approval records intent only; no payment, booking confirmation, or external communication occurs.
create function public.finance_draft_summary(p_from date,p_to date) returns table(department_id uuid,direction text,currency text,draft_count bigint,total_minor numeric) language sql stable security invoker set search_path='' as $$
 select f.department_id,f.direction,f.currency,count(*),sum(f.amount_minor) from public.finance_drafts f where p_to>p_from and p_to-p_from<=366 and f.created_at>=(p_from::timestamp at time zone 'America/Fortaleza') and f.created_at<(p_to::timestamp at time zone 'America/Fortaleza') and f.status='draft' group by f.department_id,f.direction,f.currency;
$$;
revoke all on function public.finance_draft_summary(date,date) from public,anon,authenticated;
grant execute on function public.finance_draft_summary(date,date) to authenticated;
