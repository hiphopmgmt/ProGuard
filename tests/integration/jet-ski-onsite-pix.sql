-- Synthetic regression: review-only on-site Pix, no provider or customer contact.
begin;
set local search_path=proguard_private,public;
do $$
declare admin_id uuid:=gen_random_uuid(); operator_id uuid:=gen_random_uuid(); outsider uuid:=gen_random_uuid();
 dept uuid; other_dept uuid; cust uuid; svc uuid; res uuid; price uuid; bid uuid; stale uuid; b2 uuid; v bigint;
 ts timestamptz:=clock_timestamp()+interval '2 days'; license_until date;
 result jsonb; replay jsonb; drafts bigint; movements bigint; obligations bigint;
begin
 select id into strict dept from departments where name='Marina';
 select id into strict other_dept from departments where id<>dept order by id limit 1;
 insert into auth.users(id) values(admin_id),(operator_id),(outsider);
 insert into memberships(user_id,role,department_id) values(admin_id,'admin',null),(operator_id,'operator',dept),(outsider,'manager',other_dept);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2')::text,true);
 insert into customers(name,department_id) values('Synthetic on-site guest',dept) returning id into cust;
 insert into services(department_id,code,name,kind,pricing_unit,minimum_minutes,buffer_after_minutes,active)
 values(dept,'TEST_ONSITE','Synthetic on-site Jet Ski','jetski','hour',60,15,true) returning id into svc;
 insert into booking_resources(department_id,name,kind) values(dept,'Synthetic Jet 01','jetski') returning id into res;
 insert into service_resources values(svc,res);
 insert into service_prices(service_id,amount_minor,valid_from) values(svc,75000,now()-interval '1 day') returning id into price;
 license_until:=(ts at time zone 'America/Fortaleza')::date+1;
 select count(*) into drafts from finance_drafts;
 select count(*) into movements from finance_cash_movements;
 select count(*) into obligations from finance_obligations;
 assert not has_function_privilege('anon','public.confirm_jet_ski_onsite(uuid,bigint,bigint,uuid,bigint,integer,text,text,date)','execute');
 assert not has_function_privilege('service_role','public.confirm_jet_ski_onsite(uuid,bigint,bigint,uuid,bigint,integer,text,text,date)','execute');
 assert not has_table_privilege('authenticated','proguard_private.booking_onsite_terms','insert');
 -- Previously approved positive deposit policies cannot be silently replaced.
 perform public.manage_mary_sales_policy(svc,true,2000,2,60,180,30,15,'Synthetic deposit policy');
 begin
  perform public.manage_jet_ski_onsite_policy(svc,0,true,2,180,30,'Synthetic venue policy');
  raise exception 'Enabled advance policy ignored';
 exception when check_violation then null; end;
 perform public.manage_mary_sales_policy(svc,false,2000,2,60,180,30,15,'Synthetic deposit policy');
 v:=public.manage_jet_ski_onsite_policy(svc,0,true,2,180,30,'Synthetic venue policy');
 assert v=1;
 begin
  perform public.manage_mary_sales_policy(svc,true,2000,2,60,180,30,15,'Synthetic deposit policy');
  raise exception 'Advance policy re-enabled';
 exception when check_violation then null; end;
 begin
  perform public.manage_jet_ski_onsite_policy(svc,0,true,2,180,30,'Stale policy');
  raise exception 'Stale policy accepted';
 exception when check_violation then null; end;
 bid:=(public.create_booking_hold(cust,svc,res,ts,ts+interval '1 hour','synthetic_onsite_01')->>'id')::uuid;
 begin
  perform public.create_booking_hold(cust,svc,res,ts+interval '30 minutes',ts+interval '90 minutes','synthetic_onsite_02');
  raise exception 'Double allocation accepted';
 exception when exclusion_violation then null; end;
 begin
  perform public.set_booking_terms(bid,1,75000,1,'Synthetic forbidden deposit');
  raise exception 'Nominal deposit accepted';
 exception when check_violation then null; end;
 assert (select count(*) from finance_drafts)=drafts;
 assert (select status from bookings where id=bid)='HELD';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',operator_id,'role','authenticated','aal','aal2')::text,true);
 begin
  perform public.confirm_jet_ski_onsite(bid,1,v,price,75000,1,'accept-01','review-01',license_until);
  raise exception 'Operator approved';
 exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',outsider,'role','authenticated','aal','aal2')::text,true);
 begin
  perform public.confirm_jet_ski_onsite(bid,1,v,price,75000,1,'accept-01','review-01',license_until);
  raise exception 'Cross-department approval accepted';
 exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal1')::text,true);
 begin
  perform public.confirm_jet_ski_onsite(bid,1,v,price,75000,1,'accept-01','review-01',license_until);
  raise exception 'No MFA approval accepted';
 exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,'role','authenticated','aal','aal2')::text,true);
 begin
  perform public.confirm_jet_ski_onsite(bid,1,v,price,75000,1,'accept-01','review-01',license_until-5);
  raise exception 'Expired license accepted';
 exception when check_violation then null; end;
 begin
  perform public.confirm_jet_ski_onsite(bid,1,v,price,75000,1,'accept-01',null,license_until);
  raise exception 'Missing license review accepted';
 exception when invalid_parameter_value then null; end;
 begin
  perform public.confirm_jet_ski_onsite(bid,1,v,price,1,1,'accept-01','review-01',license_until);
  raise exception 'Changed amount accepted';
 exception when check_violation then null; end;
 begin
  perform public.confirm_jet_ski_onsite(bid,1,v+1,price,75000,1,'accept-01','review-01',license_until);
  raise exception 'Stale policy accepted';
 exception when check_violation then null; end;
 update booking_resources set active=false where id=res;
 begin
  perform public.confirm_jet_ski_onsite(bid,1,v,price,75000,1,'accept-01','review-01',license_until);
  raise exception 'Inactive resource accepted';
 exception when check_violation then null; end;
 update booking_resources set active=true where id=res;
 update booking_allocations set blocks=false where booking_id=bid;
 begin
  perform public.confirm_jet_ski_onsite(bid,1,v,price,75000,1,'accept-01','review-01',license_until);
  raise exception 'Missing allocation accepted';
 exception when check_violation then null; end;
 update booking_allocations set blocks=true where booking_id=bid;
 update service_prices set amount_minor=76000 where id=price;
 begin
  perform public.confirm_jet_ski_onsite(bid,1,v,price,75000,1,'accept-01','review-01',license_until);
  raise exception 'Changed catalog price accepted';
 exception when check_violation then null; end;
 update service_prices set amount_minor=75000 where id=price;
 result:=public.confirm_jet_ski_onsite(bid,1,v,price,75000,1,'accept-01','review-01',license_until);
 assert result->>'status'='CONFIRMED' and result->>'advance_minor'='0' and result->>'payment_verified'='false';
 replay:=public.confirm_jet_ski_onsite(bid,1,v,price,75000,1,'accept-01','review-01',license_until);
 assert replay=result;
 begin
  perform public.confirm_jet_ski_onsite(bid,1,v,price,75000,1,'changed','review-01',license_until);
  raise exception 'Changed confirmation replay accepted';
 exception when unique_violation then null; end;
 assert (select count(*) from booking_onsite_terms where booking_id=bid and total_minor=75000 and advance_minor=0 and due_at=ts)=1;
 assert (select count(*) from booking_events where booking_id=bid and event_type='CONFIRM_ONSITE')=1;
 assert (select count(*) from outbox where aggregate_id=bid and event_type='booking.confirmed')=1;
 assert not exists(select 1 from booking_payment_terms where booking_id=bid);
 assert (select count(*) from finance_drafts)=drafts;
 assert (select count(*) from finance_obligations)=obligations;
 assert (select count(*) from finance_cash_movements)=movements;
 -- A valid non-overlapping hold may be created; its expiry is still enforced.
 b2:=(public.create_booking_hold(cust,svc,res,ts+interval '2 hours',ts+interval '3 hours','synthetic_onsite_03')->>'id')::uuid;
 update bookings set hold_expires_at=clock_timestamp()-interval '1 second' where id=b2;
 begin
  perform public.confirm_jet_ski_onsite(b2,1,v,price,75000,1,'accept-02','review-02',license_until);
  raise exception 'Expired hold confirmed';
 exception when check_violation then null; end;
 assert not exists(select 1 from booking_onsite_terms where booking_id=b2);
 stale:=(public.create_booking_hold(cust,svc,res,ts+interval '4 hours',ts+interval '5 hours 30 minutes','synthetic_onsite_04')->>'id')::uuid;
 begin
  perform public.confirm_jet_ski_onsite(stale,1,v,price,112500,1,'accept-03','review-03',license_until);
  raise exception 'Fractional-hour rental accepted';
 exception when check_violation then null; end;
 assert not exists(select 1 from booking_onsite_terms where booking_id=stale);
 -- Disabling the policy leaves confirmed historical terms untouched.
 assert public.manage_jet_ski_onsite_policy(svc,v,false,2,180,30,'Synthetic disabled policy')=2;
 assert (select total_minor from booking_onsite_terms where booking_id=bid)=75000;
end $$;
rollback;
