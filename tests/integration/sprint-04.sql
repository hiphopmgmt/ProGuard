begin;
do $$
declare
 d uuid; actor uuid:=gen_random_uuid(); op uuid:=gen_random_uuid(); c uuid:=gen_random_uuid();
 s uuid:=gen_random_uuid(); resource uuid:=gen_random_uuid(); start_at timestamptz:=date_trunc('hour',now())+interval '1 day';
 end_at timestamptz:=start_at+interval '1 hour'; quote uuid; other_quote uuid; booking uuid; result jsonb;
 args jsonb; key uuid:=gen_random_uuid(); moves int;
begin
 select id into d from public.departments where name='Marina';
 insert into auth.users(id) values(actor),(op);
 insert into public.memberships(user_id,role,department_id) values(actor,'manager',d),(op,'operator',d);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated','aal','aal2')::text,true);
 insert into public.customers(id,name,department_id) values(c,'Fixture reserva',d);
 insert into proguard_private.services(id,department_id,code,name,kind,pricing_unit,minimum_minutes,active)
 values(s,d,'TEST-S4','Fixture de jet','jetski','hour',60,true);
 insert into proguard_private.service_prices(service_id,amount_minor,valid_from) values(s,75000,now());
 insert into proguard_private.booking_resources(id,department_id,name,kind,active) values(resource,d,'Unidade sintética','jetski',true);
 insert into proguard_private.service_resources(service_id,resource_id) values(s,resource);
 assert public.mary_sales_availability(s,start_at,end_at,1)->>'status'='manual_review';
 perform public.mary_staff_operation('policy',jsonb_build_object('service_id',s,'version',0,'payment_method','pix_onsite',
  'deposit_bps',0,'max_party',1,'duration_step',60,'max_minutes',60,'horizon_days',4,'quote_minutes',15,
  'cancellation_minutes',30,'reschedule_minutes',30,'terms_reference','Fixture approved terms','confirmed',true),gen_random_uuid());
 assert public.mary_sales_availability(s,start_at,end_at,1)->>'reason'='staffed_resource_missing';
 perform public.mary_staff_operation('shift',jsonb_build_object('service_id',s,'version',1,'resource_id',resource,
  'starts_at',to_char(start_at at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS"Z"'),
  'ends_at',to_char((end_at+interval '5 hours') at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS"Z"'),
  'capacity',1,'staffing_ref','Fixture approved shift','confirmed',true),gen_random_uuid());
 result:=public.mary_sales_availability(s,start_at,end_at,1);
 assert result->>'status'='candidate' and result->>'required_minor'='0' and result->>'total_minor'='75000';
 quote:=public.create_mary_quote(c,s,resource,start_at,end_at,1,null,gen_random_uuid());
 other_quote:=public.create_mary_quote(c,s,resource,start_at,end_at,1,null,gen_random_uuid());
 result:=public.convert_mary_quote(quote,'Fixture accepted');
 assert result->>'status'='HELD';
 booking:=(result->>'id')::uuid;
 begin
  perform public.convert_mary_quote(other_quote,'Competing fixture accepted');
  raise exception 'Double allocation';
 exception when check_violation or exclusion_violation then null; end;
 args:=jsonb_build_object('id',booking,'version',1,'evidence','Fixture license verified','confirmed',true,
  'valid_through',(end_at at time zone 'America/Fortaleza')::date+1);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',op,'role','authenticated','aal','aal1')::text,true);
 begin
  perform public.mary_staff_operation('confirm_onsite',args,key);
  raise exception 'Unauthorized confirmation';
 exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated','aal','aal2')::text,true);
 select count(*) into moves from public.finance_cash_movements;
 result:=public.mary_staff_operation('confirm_onsite',args,key);
 assert result->>'status'='CONFIRMED';
 assert public.mary_staff_operation('confirm_onsite',args,key)=result;
 assert (select count(*) from proguard_private.outbox where aggregate_id=booking and event_type='booking.confirmed')=1;
 result:=public.mary_staff_operation('reschedule_onsite',jsonb_build_object('id',booking,'version',2,
  'start',start_at+interval '2 hours','reason','Client accepted fixture move','confirmed',true),gen_random_uuid());
 assert result->>'version'='3';
 assert (select service_start from proguard_private.bookings where id=booking)=start_at+interval '2 hours';
 result:=public.advance_booking(booking,3,'CHECK_IN','Fixture arrival');
 result:=public.advance_booking(booking,4,'COMPLETE','Fixture departure');
 result:=public.mary_staff_operation('onsite_collection',jsonb_build_object('id',booking,'version',5),gen_random_uuid());
 assert (select amount_minor from public.finance_drafts where id=(result->>'id')::uuid)=75000;
 assert (select count(*) from public.finance_cash_movements)=moves;
end; $$;
rollback;
