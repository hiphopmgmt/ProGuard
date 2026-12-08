
-- Atomic holds with server-generated codes and idempotent replay. No payment or confirmation capability.
alter table proguard_private.bookings add column service_id uuid references proguard_private.services(id);
create index booking_service_idx on proguard_private.bookings(service_id);
grant usage on schema proguard_private to authenticated;
create function proguard_private.create_booking_hold(p_customer uuid,p_service uuid,p_resource uuid,p_start timestamptz,p_end timestamptz,p_key text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare s proguard_private.services%rowtype; b proguard_private.bookings%rowtype; v_hash text; existing proguard_private.booking_idempotency%rowtype; v_date date; v_prefix text; v_sequence integer; v_code text; v_id uuid; v_actor uuid:=auth.uid(); v_now timestamptz:=clock_timestamp();
begin
 if v_actor is null or p_key is null or p_key !~ '^[A-Za-z0-9_-]{16,100}$' or p_start is null or p_end is null or p_start<=v_now or p_end<=p_start or p_end-p_start>interval '365 days' then raise exception 'Invalid booking input' using errcode='22023'; end if;
 select * into s from proguard_private.services where id=p_service and active for share;
 if not found or not public.can_access_crm(s.department_id) then raise exception 'Booking access denied' using errcode='42501'; end if;
 if not exists(select 1 from public.customers where id=p_customer and department_id=s.department_id and archived_at is null) or not exists(select 1 from proguard_private.service_resources sr join proguard_private.booking_resources r on r.id=sr.resource_id where sr.service_id=p_service and r.id=p_resource and r.active and r.department_id=s.department_id and r.kind=s.kind) then raise exception 'Incompatible booking' using errcode='23514'; end if;
 if s.minimum_minutes is not null and p_end-p_start<make_interval(mins=>s.minimum_minutes) then raise exception 'Duration too short' using errcode='23514'; end if;
 v_hash:=encode(sha256(convert_to(jsonb_build_array(p_customer,p_service,p_resource,p_start,p_end)::text,'UTF8')),'hex');
 insert into proguard_private.booking_idempotency(actor_scope,operation,request_key,request_hash) values(v_actor::text,'hold',p_key,v_hash) on conflict do nothing;
 select * into existing from proguard_private.booking_idempotency where actor_scope=v_actor::text and operation='hold' and request_key=p_key for update;
 if existing.request_hash<>v_hash then raise exception 'Idempotency conflict' using errcode='23505'; end if;
 if existing.booking_id is not null then
  select * into b from proguard_private.bookings where id=existing.booking_id;
  select code into v_code from proguard_private.booking_codes where booking_id=b.id and is_current;
  return jsonb_build_object('id',b.id,'code',v_code,'status',b.status,'hold_expires_at',b.hold_expires_at,'version',b.version);
 end if;
 v_date:=(p_start at time zone 'America/Fortaleza')::date;
 v_prefix:=case s.kind when 'lancha' then 'RL' when 'restaurante' then 'RR' when 'jetski' then 'RJ' when 'catamaran' then 'RC' when 'pousada' then 'RP' when 'evento' then 'RE' when 'garagem' then 'RG' when 'zeladoria' then 'RZ' end;
 insert into proguard_private.booking_daily_sequences(prefix,service_date,last_sequence) values(v_prefix,v_date,1)
 on conflict(prefix,service_date) do update set last_sequence=proguard_private.booking_daily_sequences.last_sequence+1 returning last_sequence into v_sequence;
 v_code:='#'||v_prefix||to_char(v_date,'DDMMYY')||lpad(v_sequence::text,3,'0');
 insert into proguard_private.bookings(customer_id,department_id,kind,service_id,status,service_start,service_end,hold_expires_at,version) values(p_customer,s.department_id,s.kind,p_service,'HELD',p_start,p_end,least(v_now+interval '15 minutes',p_start),1) returning * into b;
 insert into proguard_private.booking_allocations(booking_id,resource_id,reason,slot) values(b.id,p_resource,'booking',tstzrange(p_start-make_interval(mins=>s.buffer_before_minutes),p_end+make_interval(mins=>s.buffer_after_minutes),'[)'));
 insert into proguard_private.booking_codes(code,booking_id) values(v_code,b.id);
 update proguard_private.booking_idempotency set booking_id=b.id where actor_scope=v_actor::text and operation='hold' and request_key=p_key;
 insert into proguard_private.booking_events(booking_id,version,actor_id,event_type,prior_status,next_status) values(b.id,1,v_actor,'HOLD','DRAFT','HELD');
 insert into proguard_private.outbox(event_key,aggregate_id,event_type,payload) values(b.id::text||':1',b.id,'booking.held',jsonb_build_object('booking_id',b.id,'version',1));
 return jsonb_build_object('id',b.id,'code',v_code,'status',b.status,'hold_expires_at',b.hold_expires_at,'version',b.version);
end; $$;
revoke all on function proguard_private.create_booking_hold(uuid,uuid,uuid,timestamptz,timestamptz,text) from public,anon,authenticated;
grant execute on function proguard_private.create_booking_hold(uuid,uuid,uuid,timestamptz,timestamptz,text) to authenticated;
create function public.create_booking_hold(p_customer uuid,p_service uuid,p_resource uuid,p_start timestamptz,p_end timestamptz,p_key text) returns jsonb language sql security invoker set search_path='' as $$
 select proguard_private.create_booking_hold(p_customer,p_service,p_resource,p_start,p_end,p_key);
$$;
revoke all on function public.create_booking_hold(uuid,uuid,uuid,timestamptz,timestamptz,text) from public,anon,authenticated;
grant execute on function public.create_booking_hold(uuid,uuid,uuid,timestamptz,timestamptz,text) to authenticated;
-- Staff can release only their authorized department holds; optimistic version protects concurrent changes.
create function proguard_private.release_booking_hold(p_id uuid,p_version bigint) returns jsonb language plpgsql security definer set search_path='' as $$
declare b proguard_private.bookings%rowtype; next_status text;
begin
 if auth.uid() is null then raise exception 'Access denied' using errcode='42501'; end if;
 select * into b from proguard_private.bookings where id=p_id for update;
 if not found or not public.can_access_crm(b.department_id) then raise exception 'Access denied' using errcode='42501'; end if;
 if p_version is null or b.version<>p_version or b.status not in ('HELD','PENDING_PAYMENT') then raise exception 'Invalid state or version' using errcode='23514'; end if;
 next_status:=case when b.hold_expires_at<=clock_timestamp() then 'EXPIRED' else 'CANCELLED' end;
 update proguard_private.bookings set status=next_status,version=version+1 where id=b.id;
 update proguard_private.booking_allocations set blocks=false where booking_id=b.id and reason='booking';
 insert into proguard_private.booking_events(booking_id,version,actor_id,event_type,prior_status,next_status) values(b.id,b.version+1,auth.uid(),'RELEASE',b.status,next_status);
 insert into proguard_private.outbox(event_key,aggregate_id,event_type,payload) values(b.id::text||':'||(b.version+1),b.id,'booking.released',jsonb_build_object('booking_id',b.id,'version',b.version+1));
 return jsonb_build_object('id',b.id,'status',next_status,'version',b.version+1);
end; $$;
revoke all on function proguard_private.release_booking_hold(uuid,bigint) from public,anon,authenticated;
grant execute on function proguard_private.release_booking_hold(uuid,bigint) to authenticated;
create function public.release_booking_hold(p_id uuid,p_version bigint) returns jsonb language sql security invoker set search_path='' as $$ select proguard_private.release_booking_hold(p_id,p_version); $$;
revoke all on function public.release_booking_hold(uuid,bigint) from public,anon,authenticated;
grant execute on function public.release_booking_hold(uuid,bigint) to authenticated;
