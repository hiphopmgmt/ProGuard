begin;
set local search_path=proguard_private,public;
set local request.jwt.claims='{}';
do $$
declare actor uuid:=gen_random_uuid(); dept uuid; cust uuid; svc uuid; res uuid;
 first_hold jsonb; moved jsonb; bid uuid; other uuid; ts timestamptz:=now()+interval '2 days';
begin
 select id into strict dept from departments where name='Marina';
 insert into auth.users(id) values(actor);
 insert into memberships(user_id,role) values(actor,'admin');
 perform set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated','aal','aal2')::text,true);
 insert into customers(name,department_id) values('Synthetic Guest',dept) returning id into cust;
 insert into services(department_id,code,name,kind,pricing_unit,minimum_minutes,buffer_after_minutes,active)
 values(dept,'TEST_MOVE','Synthetic rental','jetski','hour',60,15,true) returning id into svc;
 insert into booking_resources(department_id,name,kind) values(dept,'Synthetic Jet','jetski') returning id into res;
 insert into service_resources values(svc,res);
 first_hold:=public.create_booking_hold(cust,svc,res,ts,ts+interval '1 hour','synthetic_hold_01');
 bid:=(first_hold->>'id')::uuid;
 assert first_hold=public.create_booking_hold(cust,svc,res,ts,ts+interval '1 hour','synthetic_hold_01');
 other:=(public.create_booking_hold(cust,svc,res,ts+interval '3 hours',ts+interval '4 hours','synthetic_hold_02')->>'id')::uuid;
 begin
  perform public.reschedule_booking_hold(bid,1,ts+interval '2 hours');
  raise exception 'Buffer overlap accepted';
 exception when exclusion_violation then null; end;
 assert exists(select from booking_allocations where booking_id=bid and blocks and lower(slot)=ts);
 moved:=public.reschedule_booking_hold(bid,1,ts+interval '1 day');
 assert moved->>'status'='HELD' and moved->>'code'<>first_hold->>'code' and moved->>'hold_expires_at'=first_hold->>'hold_expires_at';
 assert (select count(*) from booking_codes where booking_id=bid and is_current)=1;
 begin
  perform public.reschedule_booking_hold(bid,1,ts);
  raise exception 'Stale update accepted';
 exception when check_violation then null; end;
 assert (select count(*) from outbox where aggregate_id=bid and event_type='booking.rescheduled')=1;
 assert public.release_booking_hold(other,1)->>'status'='CANCELLED';
 assert not exists(select from booking_allocations where booking_id=other and blocks);
 assert public.set_booking_terms(bid,2,10000,2000,'Synthetic approval')->>'status'='PENDING_PAYMENT';
 begin
  perform public.reschedule_booking_hold(bid,3,ts);
  raise exception 'Priced move accepted';
 exception when check_violation then null; end;
 assert (select status from bookings where id=bid)='PENDING_PAYMENT';
end $$;
rollback;
