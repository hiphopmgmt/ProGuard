begin;
set local lock_timeout='3s';

create function proguard_private.mary_confirm_onsite(p_data jsonb) returns jsonb
language plpgsql set search_path='' as $$
declare b proguard_private.bookings%rowtype;
 q proguard_private.mary_sales_quotes%rowtype;
 allocation proguard_private.booking_allocations%rowtype;
 valid_to date:=(p_data->>'valid_through')::date;
 evidence text:=btrim(p_data->>'evidence');
begin
 if p_data-ARRAY['id','version','evidence','valid_through','confirmed']<>'{}'::jsonb
  or p_data->'confirmed' is distinct from 'true'::jsonb or coalesce(length(evidence),0) not between 3 and 160
  or evidence~'[[:cntrl:]]' or valid_to is null or not isfinite(valid_to) then
  raise exception 'Explicit eligibility review required' using errcode='22023';
 end if;
 -- Quote conversion locks the quote before the booking. Keep that order.
 select * into q from proguard_private.mary_sales_quotes where booking_id=(p_data->>'id')::uuid for update;
 select * into b from proguard_private.bookings where id=q.booking_id for update;
 if not found or not public.can_manage_catalog(b.department_id) then raise exception 'Manager required' using errcode='42501';end if;
 if b.status<>'HELD' or b.version is distinct from (p_data->>'version')::bigint
  or b.hold_expires_at<=clock_timestamp() or b.service_start<=clock_timestamp()
  or valid_to<(b.service_end at time zone 'America/Fortaleza')::date
  or q.required_minor<>0 or q.status<>'converted'
  or not proguard_private.mary_sales_identity(q.thread_id,b.customer_id,b.department_id)
  or not exists(select from public.customers c where c.id=b.customer_id and c.department_id=b.department_id and c.archived_at is null)
  or exists(select 1 from proguard_private.booking_payment_terms where booking_id=b.id) then
  raise exception 'Hold, terms or eligibility changed' using errcode='23514';
 end if;
 perform from proguard_private.services where id=q.service_id and active for share;
 if not found then raise exception 'Service inactive' using errcode='23514';end if;
 perform from proguard_private.mary_sales_policies p join proguard_private.mary_service_terms t
  on t.service_id=p.service_id and t.version=p.version and t.terms_reference=q.terms_reference
  where p.service_id=q.service_id and p.version=q.policy_version and p.enabled and p.deposit_bps=0
   and t.payment_method='pix_onsite' for share of p;
 if not found then raise exception 'Terms changed' using errcode='23514';end if;
 select * into allocation from proguard_private.booking_allocations
  where booking_id=b.id and resource_id=q.resource_id and reason='booking' and blocks for update;
 if not found or not (allocation.slot @> tstzrange(b.service_start,b.service_end,'[)'))
  or not proguard_private.mary_can_allocate(q.service_id,q.policy_version,q.resource_id,b.service_start,b.service_end,q.party_size)
  or not exists(select 1 from proguard_private.service_prices pr where pr.id=q.price_id and pr.service_id=q.service_id
    and pr.valid_from<=now() and (pr.valid_until is null or pr.valid_until>=b.service_end)) then
  raise exception 'Allocation, staffing or tariff changed' using errcode='23514';
 end if;
 insert into proguard_private.mary_onsite_terms(booking_id,quote_id,total_minor,terms_reference,approved_by,eligibility_ref,valid_through)
 values(b.id,q.id,q.total_minor,q.terms_reference,auth.uid(),evidence,valid_to);
 update proguard_private.bookings set status='CONFIRMED',version=b.version+1 where id=b.id;
 insert into proguard_private.booking_events(booking_id,version,actor_id,event_type,prior_status,next_status,reason)
 values(b.id,b.version+1,auth.uid(),'CONFIRM_ONSITE','HELD','CONFIRMED','Approved on-site Pix');
 insert into proguard_private.outbox(event_key,aggregate_id,event_type,payload)
 values(b.id||':'||(b.version+1),b.id,'booking.confirmed',jsonb_build_object('booking_id',b.id,'version',b.version+1));
 return jsonb_build_object('id',b.id,'version',b.version+1,'status','CONFIRMED');
end; $$;
revoke all on function proguard_private.mary_confirm_onsite(jsonb) from public,anon,authenticated,service_role;

-- For an on-site booking with unchanged terms and no financial draft, move the
-- existing allocation atomically. The exclusion constraint protects both the
-- old and new slots if a competing transaction gets there first.
create function proguard_private.mary_move_onsite(p_data jsonb) returns jsonb
language plpgsql set search_path='' as $$
declare b proguard_private.bookings%rowtype; q proguard_private.mary_sales_quotes%rowtype;
 a proguard_private.booking_allocations%rowtype; s proguard_private.services%rowtype;
 t proguard_private.mary_onsite_terms%rowtype; policy proguard_private.mary_service_terms%rowtype;
 start_at timestamptz:=(p_data->>'start')::timestamptz; end_at timestamptz;
 price jsonb;
begin
 if p_data->'confirmed' is distinct from 'true'::jsonb or coalesce(length(btrim(p_data->>'reason')),0) not between 3 and 160
   or start_at is null or start_at<=clock_timestamp() then raise exception 'Reviewed change required' using errcode='22023';end if;
 select * into q from proguard_private.mary_sales_quotes where booking_id=(p_data->>'id')::uuid for update;
 select * into b from proguard_private.bookings where id=q.booking_id for update;
 if not found or not public.can_manage_catalog(b.department_id) then raise exception 'Manager required' using errcode='42501';end if;
 select * into t from proguard_private.mary_onsite_terms where booking_id=b.id for update;
 select * into policy from proguard_private.mary_service_terms where service_id=q.service_id and version=q.policy_version;
 end_at:=start_at+(b.service_end-b.service_start);
 if b.status<>'CONFIRMED' or b.version is distinct from (p_data->>'version')::bigint or t.quote_id is null or t.draft_id is not null
  or policy.version is null or b.service_start<=clock_timestamp()+make_interval(mins=>policy.reschedule_minutes)
  or start_at=b.service_start or t.valid_through<(end_at at time zone 'America/Fortaleza')::date
  or not proguard_private.mary_sales_identity(q.thread_id,b.customer_id,b.department_id) then
  raise exception 'Booking needs manual reschedule review' using errcode='23514';
 end if;
 select * into s from proguard_private.services where id=q.service_id and active for share;
 if not found then raise exception 'Service inactive' using errcode='23514';end if;
 price:=proguard_private.mary_sales_calculate(q.service_id,start_at,end_at,q.party_size);
 if price->>'status' is distinct from 'priced' or (price->>'required_minor')::bigint is distinct from 0
   or (price->>'price_id')::uuid is distinct from q.price_id or (price->>'policy_version')::bigint is distinct from q.policy_version
   or (price->>'total_minor')::bigint is distinct from t.total_minor
   or not proguard_private.mary_can_allocate(q.service_id,q.policy_version,q.resource_id,start_at,end_at,q.party_size)
 then raise exception 'New slot requires a fresh quote' using errcode='23514';end if;
 select * into a from proguard_private.booking_allocations
 where booking_id=b.id and reason='booking' and blocks and resource_id=q.resource_id for update;
 if not found then raise exception 'Missing allocation' using errcode='23514';end if;
 update proguard_private.booking_allocations set slot=tstzrange(start_at-make_interval(mins=>s.buffer_before_minutes),
  end_at+make_interval(mins=>s.buffer_after_minutes),'[)') where id=a.id;
 update proguard_private.bookings set service_start=start_at,service_end=end_at,version=b.version+1 where id=b.id;
 insert into proguard_private.booking_events(booking_id,version,actor_id,event_type,prior_status,next_status,reason)
 values(b.id,b.version+1,auth.uid(),'RESCHEDULE','CONFIRMED','CONFIRMED',btrim(p_data->>'reason'));
 insert into proguard_private.outbox(event_key,aggregate_id,event_type,payload)
 values(b.id||':'||(b.version+1),b.id,'booking.rescheduled',jsonb_build_object('booking_id',b.id,'version',b.version+1));
 return jsonb_build_object('id',b.id,'status','CONFIRMED','version',b.version+1);
end; $$;
revoke all on function proguard_private.mary_move_onsite(jsonb) from public,anon,authenticated,service_role;

create function proguard_private.mary_onsite_collection(p_booking uuid,p_version bigint) returns jsonb
language plpgsql set search_path='' as $$
declare b proguard_private.bookings%rowtype; t proguard_private.mary_onsite_terms%rowtype; draft uuid;
begin
 select * into b from proguard_private.bookings where id=p_booking for update;
 if not found or not public.can_manage_catalog(b.department_id) then raise exception 'Manager required' using errcode='42501';end if;
 select * into t from proguard_private.mary_onsite_terms where booking_id=b.id for update;
 if not found or b.status<>'COMPLETED' or b.version is distinct from p_version then
  raise exception 'Completed on-site service required' using errcode='23514';
 end if;
 draft:=t.draft_id;
 if draft is null then
  insert into public.finance_drafts(department_id,direction,amount_minor,description,due_date,created_by)
  values(b.department_id,'receivable',t.total_minor,'Pix no local · reserva '||b.id,
   (b.service_end at time zone 'America/Fortaleza')::date,auth.uid()) returning id into draft;
  update proguard_private.mary_onsite_terms set draft_id=draft where booking_id=b.id;
 end if;
 return jsonb_build_object('id',draft,'status','draft');
end; $$;
revoke all on function proguard_private.mary_onsite_collection(uuid,bigint) from public,anon,authenticated,service_role;

create function proguard_private.mary_onsite_cancel_window() returns trigger
language plpgsql set search_path='' as $$
begin
 if exists(select 1 from proguard_private.mary_onsite_terms o
    join proguard_private.mary_sales_quotes q on q.id=o.quote_id
    join proguard_private.mary_service_terms t on t.service_id=q.service_id and t.version=q.policy_version
    where o.booking_id=old.id and old.service_start<=clock_timestamp()+make_interval(mins=>t.cancellation_minutes)) then
  raise exception 'Cancellation window passed; seek commercial review' using errcode='23514';
 end if;
 return new;
end; $$;
revoke all on function proguard_private.mary_onsite_cancel_window() from public,anon,authenticated,service_role;
create trigger mary_onsite_cancel_window before update of status on proguard_private.bookings
 for each row when(old.status='CONFIRMED' and new.status='CANCELLED') execute function proguard_private.mary_onsite_cancel_window();

create function proguard_private.mary_staff_operation(p_action text,p_data jsonb,p_key uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare d uuid; entity uuid; actor uuid:=auth.uid(); f text; result jsonb;
 existing proguard_private.mary_operation_receipts%rowtype;
begin
 if actor is null or p_key is null or jsonb_typeof(p_data) is distinct from 'object' or octet_length(p_data::text)>8192 then
  raise exception 'Invalid request' using errcode='22023';
 end if;
 if p_action in ('launch','fuel','advance') then
  entity:=(p_data->>'vessel_id')::uuid;
  select department_id into d from proguard_private.nautical_vessels where id=entity;
  if d is null or not proguard_private.nautical_access(d) then raise exception 'Vessel access denied' using errcode='42501';end if;
 elsif p_action in ('policy','shift','revoke_shift','disable_policy') then
  entity:=(p_data->>'service_id')::uuid;
  select department_id into d from proguard_private.services where id=entity;
  if d is null or not public.can_manage_catalog(d) then raise exception 'Manager required' using errcode='42501';end if;
 elsif p_action in ('confirm_onsite','reschedule','reschedule_onsite','cancel','onsite_collection') then
  entity:=(p_data->>'id')::uuid;
  select department_id into d from proguard_private.bookings where id=entity;
  if d is null or not public.can_manage_catalog(d) then raise exception 'Manager required' using errcode='42501';end if;
 else raise exception 'Unknown operation' using errcode='22023';
 end if;
 f:=encode(sha256(convert_to(jsonb_build_array(p_action,p_data)::text,'UTF8')),'hex');
 perform pg_advisory_xact_lock(hashtextextended('mary-staff-operation:'||actor||':'||p_key,0));
 select * into existing from proguard_private.mary_operation_receipts where actor_id=actor and request_key=p_key;
 if found then
  if existing.department_id<>d or existing.fingerprint<>f then raise exception 'Request reference changed' using errcode='23505';end if;
  return existing.result;
 end if;
 case p_action
 when 'launch' then result:=proguard_private.mary_launch_command(p_data,p_key);
 when 'fuel' then result:=proguard_private.mary_fuel_command(p_data,p_key);
 when 'advance' then result:=proguard_private.nautical_action('advance',p_data,p_key,'erp');
 when 'confirm_onsite' then result:=proguard_private.mary_confirm_onsite(p_data);
 when 'reschedule_onsite' then result:=proguard_private.mary_move_onsite(p_data);
 when 'onsite_collection' then result:=proguard_private.mary_onsite_collection(entity,(p_data->>'version')::bigint);
 when 'reschedule' then result:=jsonb_build_object('id',proguard_private.mary_reschedule_review(
   entity,(p_data->>'version')::bigint,(p_data->>'start')::timestamptz,p_key),'status','review_required');
 when 'cancel' then result:=proguard_private.advance_booking(entity,(p_data->>'version')::bigint,'CANCEL',p_data->>'reason');
 else result:=proguard_private.mary_catalog_command(p_action,p_data);
 end case;
 insert into proguard_private.mary_operation_receipts(actor_id,request_key,department_id,fingerprint,result)
 values(actor,p_key,d,f,result);
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation)
 values(actor,entity,'mary_staff_operation',p_action);
 return result;
end; $$;
create function public.mary_staff_operation(p_action text,p_data jsonb,p_key uuid) returns jsonb
language sql security invoker set search_path='' as $$select proguard_private.mary_staff_operation(p_action,p_data,p_key)$$;
revoke all on function proguard_private.mary_staff_operation(text,jsonb,uuid),public.mary_staff_operation(text,jsonb,uuid)
 from public,anon,authenticated,service_role;
grant execute on function proguard_private.mary_staff_operation(text,jsonb,uuid),public.mary_staff_operation(text,jsonb,uuid) to authenticated;

create function proguard_private.mary_close_reminders_for_erp_event() returns trigger
language plpgsql set search_path='' as $$
declare thread uuid;
begin
 if new.event_type='finance.pix_settled' then
  for thread in select l.thread_id from proguard_private.mary_customer_links l
   join proguard_private.mary_threads t on t.id=l.thread_id
   join proguard_private.mary_pix_charges c on c.id=new.aggregate_id and c.customer_id=l.customer_id and c.department_id=t.department_id
   where l.state='verified' and l.closed_at is null and c.mode='live' and c.status='settled' loop
   perform proguard_private.cancel_mary_dispatch(thread,'payment');
  end loop;
 elsif new.event_type='booking.confirmed' then
  select q.thread_id into thread from proguard_private.mary_sales_quotes q
  join proguard_private.bookings b on b.id=q.booking_id where b.id=new.aggregate_id and b.status='CONFIRMED';
  if thread is not null then perform proguard_private.cancel_mary_dispatch(thread,'closed'); end if;
 end if;
 return new;
end; $$;
revoke all on function proguard_private.mary_close_reminders_for_erp_event() from public,anon,authenticated,service_role;
create trigger mary_close_reminders_for_erp_event after insert on proguard_private.outbox
 for each row when(new.event_type in ('finance.pix_settled','booking.confirmed'))
 execute function proguard_private.mary_close_reminders_for_erp_event();

create function proguard_private.mary_close_launch_reminders() returns trigger
language plpgsql set search_path='' as $$
declare thread uuid;
begin
 select thread_id into thread from proguard_private.mary_contextual_turns where inbox_id=new.selection_id;
 if thread is not null then perform proguard_private.cancel_mary_dispatch(thread,'operation'); end if;
 return new;
end; $$;
revoke all on function proguard_private.mary_close_launch_reminders() from public,anon,authenticated,service_role;
create trigger mary_close_launch_reminders after update of selection_id on proguard_private.nautical_cycle_tasks
 for each row when(new.selection_id is not null and new.selection_id is distinct from old.selection_id)
 execute function proguard_private.mary_close_launch_reminders();

-- A test transport principal gets only this fixed-mode capability. A later
-- isolated environment can provision a login with membership in this role.
create role mary_pix_sandbox_worker nologin;
grant usage on schema proguard_private to mary_pix_sandbox_worker;
create function proguard_private.mary_pix_sandbox(p_action text,p_args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
begin
 if jsonb_typeof(p_args) is distinct from 'object' or octet_length(p_args::text)>4096 then
  raise exception 'Invalid sandbox request' using errcode='22023';
 end if;
 case p_action
 when 'balance' then return proguard_private.mary_pix_read('sandbox',(p_args->>'thread')::uuid,(p_args->>'obligation')::uuid,false);
 when 'statement' then return proguard_private.mary_pix_read('sandbox',(p_args->>'thread')::uuid,null,true);
 when 'claim_charge' then return proguard_private.mary_pix_claim_charge('sandbox');
 when 'finish_charge' then return to_jsonb(proguard_private.mary_pix_finish_charge(
   'sandbox',(p_args->>'charge')::uuid,(p_args->>'lease')::uuid,p_args->>'payment'));
 when 'enqueue_event' then return to_jsonb(proguard_private.mary_pix_enqueue_event(
   'sandbox',p_args->>'event',p_args->>'payment',p_args->>'kind'));
 when 'claim_event' then return proguard_private.mary_pix_claim_event('sandbox');
 when 'finish_event' then return to_jsonb(proguard_private.mary_pix_finish_event(
   'sandbox',p_args->>'event',(p_args->>'lease')::uuid,p_args->>'status',(p_args->>'amount')::bigint,(p_args->>'paid_on')::date));
 else raise exception 'Invalid sandbox operation' using errcode='22023';
 end case;
end; $$;
revoke all on function proguard_private.mary_pix_sandbox(text,jsonb) from public,anon,authenticated,service_role;
grant execute on function proguard_private.mary_pix_sandbox(text,jsonb) to mary_pix_sandbox_worker;
create or replace function proguard_private.mary_sales_quotes_read(p_customer uuid default null,p_thread uuid default null) returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc),'[]'::jsonb) from (
 select q.id,q.customer_id,c.name customer_name,q.thread_id,q.service_id,s.name service_name,r.name resource_name,q.service_start,q.service_end,q.party_size,q.total_minor,q.required_minor,q.terms_reference,case when q.status='offered' and q.expires_at<=now() then 'expired' else q.status end status,q.expires_at,q.booking_id,b.status booking_status,b.version booking_version,b.hold_expires_at,bc.code booking_code,t.draft_id is not null payment_terms_registered,q.created_at,public.can_manage_catalog(q.department_id) can_manage
 from proguard_private.mary_sales_quotes q join public.customers c on c.id=q.customer_id and c.archived_at is null join proguard_private.services s on s.id=q.service_id join proguard_private.booking_resources r on r.id=q.resource_id
 left join proguard_private.bookings b on b.id=q.booking_id left join proguard_private.booking_codes bc on bc.booking_id=b.id and bc.is_current left join proguard_private.booking_payment_terms t on t.booking_id=b.id
 where auth.uid() is not null and public.can_access_crm(q.department_id) and (p_customer is null or q.customer_id=p_customer) and (p_thread is null or q.thread_id=p_thread) order by q.created_at desc,q.id limit 100)x;
$$;
commit;
