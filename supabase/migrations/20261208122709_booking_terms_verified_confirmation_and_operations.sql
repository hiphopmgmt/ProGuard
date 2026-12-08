
-- Booking payment terms are explicit staff-approved commercial inputs, not model-generated prices.
create table proguard_private.booking_payment_terms(
 booking_id uuid primary key references proguard_private.bookings(id),
 draft_id uuid not null unique references public.finance_drafts(id),
 total_minor bigint not null check(total_minor between 1 and 1000000000000),
 required_minor bigint not null check(required_minor between 1 and total_minor),
 terms_reference text not null check(char_length(trim(terms_reference)) between 2 and 500),
 approved_by uuid not null,
 created_at timestamptz not null default now()
);
alter table proguard_private.booking_payment_terms enable row level security;
revoke all on proguard_private.booking_payment_terms from public,anon,authenticated;
create function proguard_private.set_booking_terms(p_id uuid,p_version bigint,p_total bigint,p_required bigint,p_reference text) returns jsonb language plpgsql security definer set search_path='' as $$
declare b proguard_private.bookings%rowtype; t proguard_private.booking_payment_terms%rowtype; d uuid; a uuid:=auth.uid();
begin
 if a is null or p_total is null or p_required is null or p_total not between 1 and 1000000000000 or p_required not between 1 and p_total or p_reference is null or char_length(trim(p_reference)) not between 2 and 500 then raise exception 'Invalid terms' using errcode='22023';end if;
 select * into b from proguard_private.bookings where id=p_id for update;
 if not found or not public.can_manage_catalog(b.department_id) then raise exception 'Booking management denied' using errcode='42501';end if;
 select * into t from proguard_private.booking_payment_terms where booking_id=b.id;
 if found then
  if t.total_minor<>p_total or t.required_minor<>p_required or t.terms_reference<>trim(p_reference) then raise exception 'Terms conflict' using errcode='23505';end if;
  return jsonb_build_object('booking_id',b.id,'draft_id',t.draft_id,'status',b.status,'version',b.version);
 end if;
 if p_version is null or b.version<>p_version or b.status<>'HELD' or b.hold_expires_at<=clock_timestamp() then raise exception 'Invalid hold state' using errcode='23514';end if;
 insert into public.finance_drafts(department_id,direction,amount_minor,description,due_date,created_by)
 values(b.department_id,'receivable',p_required,'Booking payment requirement: '||b.id::text,(clock_timestamp() at time zone 'America/Fortaleza')::date,a) returning id into d;
 insert into proguard_private.booking_payment_terms(booking_id,draft_id,total_minor,required_minor,terms_reference,approved_by) values(b.id,d,p_total,p_required,trim(p_reference),a);
 update proguard_private.bookings set status='PENDING_PAYMENT',version=version+1 where id=b.id;
 insert into proguard_private.booking_events(booking_id,version,actor_id,event_type,prior_status,next_status) values(b.id,b.version+1,a,'TERMS_APPROVED',b.status,'PENDING_PAYMENT');
 insert into proguard_private.outbox(event_key,aggregate_id,event_type,payload) values(b.id::text||':'||(b.version+1),b.id,'booking.payment_required',jsonb_build_object('booking_id',b.id,'draft_id',d));
 return jsonb_build_object('booking_id',b.id,'draft_id',d,'status','PENDING_PAYMENT','version',b.version+1);
end; $$;
revoke all on function proguard_private.set_booking_terms(uuid,bigint,bigint,bigint,text) from public,anon,authenticated;
grant execute on function proguard_private.set_booking_terms(uuid,bigint,bigint,bigint,text) to authenticated;
create function public.set_booking_terms(p_id uuid,p_version bigint,p_total bigint,p_required bigint,p_reference text) returns jsonb language sql security invoker set search_path='' as $$ select proguard_private.set_booking_terms(p_id,p_version,p_total,p_required,p_reference); $$;
revoke all on function public.set_booking_terms(uuid,bigint,bigint,bigint,text) from public,anon,authenticated;
grant execute on function public.set_booking_terms(uuid,bigint,bigint,bigint,text) to authenticated;
-- Confirmation uses independently verified settlement records and live allocation state, never a client flag.
create function proguard_private.confirm_paid_booking(p_id uuid,p_version bigint) returns jsonb language plpgsql security definer set search_path='' as $$
declare b proguard_private.bookings%rowtype; t proguard_private.booking_payment_terms%rowtype; paid numeric; next_status text; a uuid:=auth.uid();
begin
 if a is null then raise exception 'Access denied' using errcode='42501';end if;
 select * into b from proguard_private.bookings where id=p_id for update;
 if not found or not public.can_manage_catalog(b.department_id) then raise exception 'Booking management denied' using errcode='42501';end if;
 if b.status in ('CONFIRMED','NEEDS_RECONCILIATION') then return jsonb_build_object('id',b.id,'status',b.status,'version',b.version);end if;
 if p_version is null or b.version<>p_version or b.status not in ('PENDING_PAYMENT','EXPIRED','CANCELLED') then raise exception 'Invalid booking state' using errcode='23514';end if;
 select * into t from proguard_private.booking_payment_terms where booking_id=b.id;
 if not found then raise exception 'Payment terms missing' using errcode='23514';end if;
 select coalesce(sum(c.amount_minor),0) into paid from public.finance_obligations o join public.finance_cash_movements c on c.obligation_id=o.id
 where o.draft_id=t.draft_id and o.department_id=b.department_id and o.direction='receivable' and c.direction='receivable';
 if paid<=0 then raise exception 'Verified payment missing' using errcode='23514';end if;
 if b.status in ('EXPIRED','CANCELLED') or b.hold_expires_at<=clock_timestamp() or b.service_start<=clock_timestamp() or not exists(select 1 from proguard_private.booking_allocations where booking_id=b.id and reason='booking' and blocks) then
  next_status:='NEEDS_RECONCILIATION';
  update proguard_private.booking_allocations set blocks=false where booking_id=b.id and reason='booking';
 elsif paid>=t.required_minor then next_status:='CONFIRMED';
 else raise exception 'Required payment not fully verified' using errcode='23514';end if;
 update proguard_private.bookings set status=next_status,version=version+1 where id=b.id;
 insert into proguard_private.booking_events(booking_id,version,actor_id,event_type,prior_status,next_status) values(b.id,b.version+1,a,'VERIFY_PAYMENT',b.status,next_status);
 insert into proguard_private.outbox(event_key,aggregate_id,event_type,payload) values(b.id::text||':'||(b.version+1),b.id,case when next_status='CONFIRMED' then 'booking.confirmed' else 'booking.reconciliation_required' end,jsonb_build_object('booking_id',b.id,'version',b.version+1));
 return jsonb_build_object('id',b.id,'status',next_status,'version',b.version+1);
end; $$;
revoke all on function proguard_private.confirm_paid_booking(uuid,bigint) from public,anon,authenticated;
grant execute on function proguard_private.confirm_paid_booking(uuid,bigint) to authenticated;
create function public.confirm_paid_booking(p_id uuid,p_version bigint) returns jsonb language sql security invoker set search_path='' as $$ select proguard_private.confirm_paid_booking(p_id,p_version); $$;
revoke all on function public.confirm_paid_booking(uuid,bigint) from public,anon,authenticated;
grant execute on function public.confirm_paid_booking(uuid,bigint) to authenticated;
-- Operational transitions; cancellation never triggers a refund.
create function proguard_private.advance_booking(p_id uuid,p_version bigint,p_event text,p_reason text) returns jsonb language plpgsql security definer set search_path='' as $$
declare b proguard_private.bookings%rowtype; n text; a uuid:=auth.uid();
begin
 if a is null or p_reason is null or char_length(trim(p_reason)) not between 2 and 500 then raise exception 'Invalid transition' using errcode='22023';end if;
 select * into b from proguard_private.bookings where id=p_id for update;
 if not found or not public.can_access_crm(b.department_id) then raise exception 'Booking access denied' using errcode='42501';end if;
 if p_version is null or b.version<>p_version then raise exception 'Version conflict' using errcode='23514';end if;
 if p_event='CHECK_IN' and b.status='CONFIRMED' then n:='CHECKED_IN';
 elsif p_event='START' and b.status in ('CONFIRMED','CHECKED_IN') then n:='IN_PROGRESS';
 elsif p_event='COMPLETE' and b.status in ('CHECKED_IN','IN_PROGRESS') then n:='COMPLETED';
 elsif p_event='NO_SHOW' and b.status='CONFIRMED' and clock_timestamp()>=b.service_start and public.can_manage_catalog(b.department_id) then n:='NO_SHOW';
 elsif p_event='CANCEL' and b.status='CONFIRMED' and public.can_manage_catalog(b.department_id) then n:='CANCELLED';
 else raise exception 'Invalid booking transition' using errcode='23514';end if;
 update proguard_private.bookings set status=n,version=version+1 where id=b.id;
 if n='CANCELLED' then update proguard_private.booking_allocations set blocks=false where booking_id=b.id and reason='booking';end if;
 insert into proguard_private.booking_events(booking_id,version,actor_id,event_type,prior_status,next_status,reason) values(b.id,b.version+1,a,p_event,b.status,n,trim(p_reason));
 insert into proguard_private.outbox(event_key,aggregate_id,event_type,payload) values(b.id::text||':'||(b.version+1),b.id,'booking.'||lower(n),jsonb_build_object('booking_id',b.id,'version',b.version+1,'refund_review_required',n='CANCELLED'));
 return jsonb_build_object('id',b.id,'status',n,'version',b.version+1);
end; $$;
revoke all on function proguard_private.advance_booking(uuid,bigint,text,text) from public,anon,authenticated;
grant execute on function proguard_private.advance_booking(uuid,bigint,text,text) to authenticated;
create function public.advance_booking(p_id uuid,p_version bigint,p_event text,p_reason text) returns jsonb language sql security invoker set search_path='' as $$ select proguard_private.advance_booking(p_id,p_version,p_event,p_reason); $$;
revoke all on function public.advance_booking(uuid,bigint,text,text) from public,anon,authenticated;
grant execute on function public.advance_booking(uuid,bigint,text,text) to authenticated;
