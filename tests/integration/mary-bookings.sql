begin;
set local search_path=proguard_private,public;
set local request.jwt.claims='{}';
do $$
declare actor uuid:=gen_random_uuid(); dept uuid; cust uuid; svc uuid; res uuid;
 reviewer uuid:=gen_random_uuid(); obligation uuid; expected bigint; settlement uuid; movement uuid; line uuid; proposal uuid; day_paid date:=(now() at time zone 'America/Fortaleza')::date;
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
 -- A hold or an on-site promise is never settlement evidence.
 begin
  perform public.confirm_paid_booking(bid,3);
  raise exception 'Unpaid booking confirmed';
 exception when check_violation then null; end;
 insert into auth.users(id) values(reviewer);
 insert into memberships(user_id,role) values(reviewer,'admin');
 perform set_config('request.jwt.claims',jsonb_build_object('sub',reviewer,'role','authenticated','aal','aal2')::text,true);
 obligation:=(public.review_finance_draft((select draft_id from booking_payment_terms where booking_id=bid),
  'approved','Synthetic approval')->>'obligation_id')::uuid;
 select amount_minor into expected from finance_obligations where id=obligation;
 assert not has_function_privilege('authenticated','public.record_asaas_sandbox_evidence(text,text,text,uuid,bigint,text)','execute');
 perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 perform public.record_asaas_sandbox_evidence('evt_a','PAYMENT_RECEIVED','pay_a',obligation,expected,'RECEIVED');
 perform public.record_asaas_sandbox_evidence('evt_a','PAYMENT_RECEIVED','pay_a',obligation,expected,'REFUNDED');
 begin
  perform public.record_asaas_sandbox_evidence('evt_a','PAYMENT_RECEIVED','pay_b',obligation,expected,'RECEIVED');
  raise exception 'Conflicting replay accepted';
 exception when unique_violation then null; end;
 perform public.record_asaas_sandbox_evidence('evt_b','PAYMENT_REFUNDED','pay_a',obligation,expected,'REFUNDED');
 perform public.record_asaas_sandbox_evidence('evt_c','PAYMENT_RECEIVED','pay_c',obligation,expected+1,'RECEIVED');
 assert (select count(*) from asaas_sandbox_events where obligation_id=obligation)=3;
 assert (select finding from asaas_sandbox_events where event_id='evt_b')='reversal_review';
 assert (select finding from asaas_sandbox_events where event_id='evt_c')='amount_mismatch';
 assert not exists(select from finance_cash_movements where obligation_id=obligation);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated','aal','aal2')::text,true);
 settlement:=public.submit_settlement(obligation,2000,day_paid,'cash','Synthetic receipt',bid);
 assert settlement=public.submit_settlement(obligation,2000,day_paid,'cash','Synthetic receipt',bid);
 begin
  perform public.review_settlement(settlement,'verified','Self approval');
  raise exception 'Self approval accepted';
 exception when insufficient_privilege then null; end;
 begin
  perform public.confirm_paid_booking(bid,3);
  raise exception 'Pending settlement accepted';
 exception when check_violation then null; end;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',reviewer,'role','authenticated','aal','aal2')::text,true);
 perform public.review_settlement(settlement,'verified','Synthetic receipt verified');
 perform public.review_settlement(settlement,'verified','Synthetic receipt verified');
 select id into strict movement from finance_cash_movements where settlement_id=settlement;
 assert public.confirm_paid_booking(bid,3)->>'status'='CONFIRMED';
 line:=public.record_bank_line(dept,'Synthetic account','Synthetic line',day_paid,'receivable',2000);
 proposal:=public.propose_bank_match(line,movement);
 begin
  perform public.review_bank_match(proposal,true,'Self approval');
  raise exception 'Self match accepted';
 exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated','aal','aal2')::text,true);
 assert public.review_bank_match(proposal,true,'Synthetic match');
 assert not public.review_bank_match(proposal,true,'Synthetic match');
end $$;
rollback;
