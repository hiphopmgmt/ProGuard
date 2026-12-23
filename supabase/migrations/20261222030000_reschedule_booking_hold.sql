-- Staff may move a single unpriced hold without resetting its expiry or duration.
create function proguard_private.reschedule_booking_hold(p_id uuid,p_version bigint,p_start timestamptz)
returns jsonb language plpgsql security definer set search_path='' as $$
declare b proguard_private.bookings%rowtype; s proguard_private.services%rowtype;
 a proguard_private.booking_allocations%rowtype; finish timestamptz; code_now text;
 local_date date; seq integer; prefix_now text; actor uuid:=auth.uid();
begin
 select * into b from proguard_private.bookings where id=p_id for update;
 if not found or actor is null or not public.can_access_crm(b.department_id) then
  raise exception 'Access denied' using errcode='42501';
 end if;
 if p_version is distinct from b.version or b.status<>'HELD' or b.hold_expires_at<=clock_timestamp()
    or p_start is null or not isfinite(p_start) or p_start<=clock_timestamp() or p_start=b.service_start
    or exists(select from proguard_private.booking_payment_terms where booking_id=b.id)
    or exists(select from proguard_private.mary_sales_quotes where booking_id=b.id)
    or not exists(select from public.customers where id=b.customer_id and department_id=b.department_id and archived_at is null)
 then raise exception 'Hold requires review' using errcode='23514'; end if;
 select * into strict a from proguard_private.booking_allocations
  where booking_id=b.id and blocks and reason='booking' for update;
 select svc.* into s from proguard_private.services svc
  join proguard_private.service_resources sr on sr.service_id=svc.id
  join proguard_private.booking_resources r on r.id=sr.resource_id
  where svc.id=b.service_id and svc.active and r.id=a.resource_id and r.active
   and svc.kind=b.kind and r.kind=b.kind and svc.department_id=b.department_id and r.department_id=b.department_id
   and b.service_end-b.service_start>=make_interval(mins=>coalesce(svc.minimum_minutes,0)) for share;
 if not found then raise exception 'Incompatible resource' using errcode='23514'; end if;
 finish:=p_start+(b.service_end-b.service_start);
 -- GiST exclusion arbitrates competing transactions. A conflict rolls back the entire move.
 update proguard_private.booking_allocations set slot=tstzrange(p_start-make_interval(mins=>s.buffer_before_minutes),
    finish+make_interval(mins=>s.buffer_after_minutes),'[)') where id=a.id;
 select code into strict code_now from proguard_private.booking_codes where booking_id=b.id and is_current;
 local_date:=(p_start at time zone 'America/Fortaleza')::date;
 if local_date<>(b.service_start at time zone 'America/Fortaleza')::date then
  prefix_now:=substr(code_now,2,2);
  insert into proguard_private.booking_daily_sequences(prefix,service_date,last_sequence) values(prefix_now,local_date,1)
   on conflict(prefix,service_date) do update set last_sequence=proguard_private.booking_daily_sequences.last_sequence+1
   returning last_sequence into seq;
  update proguard_private.booking_codes set is_current=false where booking_id=b.id and is_current;
  code_now:='#'||prefix_now||to_char(local_date,'DDMMYY')||lpad(seq::text,3,'0');
  insert into proguard_private.booking_codes(code,booking_id) values(code_now,b.id);
 end if;
 update proguard_private.bookings set service_start=p_start,service_end=finish,
   hold_expires_at=least(hold_expires_at,p_start),version=version+1
   where id=b.id and least(hold_expires_at,p_start)>clock_timestamp() returning * into b;
 if not found then raise exception 'Expired hold' using errcode='23514'; end if;
 insert into proguard_private.booking_events(booking_id,version,actor_id,event_type,prior_status,next_status,reason)
  values(b.id,b.version,actor,'RESCHEDULE','HELD','HELD',jsonb_build_object('previous_slot',a.slot,'start',p_start,'end',finish)::text);
 insert into proguard_private.outbox(event_key,aggregate_id,event_type,payload)
  values(b.id::text||':'||b.version,b.id,'booking.rescheduled',jsonb_build_object('booking_id',b.id,'version',b.version));
 return jsonb_build_object('id',b.id,'code',code_now,'status',b.status,'version',b.version,'hold_expires_at',b.hold_expires_at);
end $$;

create function public.reschedule_booking_hold(p_id uuid,p_version bigint,p_start timestamptz)
returns jsonb language sql security invoker set search_path='' as $$
 select proguard_private.reschedule_booking_hold(p_id,p_version,p_start)
$$;
revoke all on function public.reschedule_booking_hold(uuid,bigint,timestamptz),
 proguard_private.reschedule_booking_hold(uuid,bigint,timestamptz) from public,anon,service_role;
grant execute on function public.reschedule_booking_hold(uuid,bigint,timestamptz),
 proguard_private.reschedule_booking_hold(uuid,bigint,timestamptz) to authenticated;
