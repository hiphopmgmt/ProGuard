begin;
do $$
declare d uuid; staff uuid:=gen_random_uuid(); reviewer uuid:=gen_random_uuid(); owner uuid:=gen_random_uuid(); outsider uuid:=gen_random_uuid();
 identity_link uuid;
 vessel uuid:=gen_random_uuid(); other_vessel uuid:=gen_random_uuid(); t uuid:=gen_random_uuid(); i uuid:=gen_random_uuid();
 now_at timestamptz:=now()-interval '1 second'; key uuid:=gen_random_uuid();
 departure text:=to_char((now()+interval '2 hours') at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS"Z"');
 arrival text:=to_char((now()+interval '4 hours') at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS"Z"');
 args jsonb; ticket jsonb; cycle uuid; task uuid; step text;
begin
 select id into d from public.departments where name='Marina';
 insert into auth.users(id) values(staff),(reviewer);
 insert into public.memberships(user_id,role,department_id) values(staff,'admin',d);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',staff,'role','authenticated','aal','aal2')::text,true);
 insert into public.customers(id,name,department_id) values(owner,'Synthetic boat owner',d),(outsider,'Unrelated boat owner',d);
 insert into proguard_private.nautical_vessels(id,department_id,owner_id,name,registration,capacity)
 values(vessel,d,owner,'Synthetic boat','TEST-S4-A',6),(other_vessel,d,outsider,'Private boat','TEST-S4-B',4);
 insert into proguard_private.meta_channel_accounts(channel,provider_account_id,provider_recipient_id,department_id,active,outbound_enabled)
 values('whatsapp','fixture-s4','fixture-s4-recipient',d,true,true);
 insert into proguard_private.mary_threads(id,department_id,channel,account_ref,recipient_ref,sender_ref)
 values(t,d,'whatsapp','fixture-s4','fixture-s4-recipient','fixture-sender');
 insert into proguard_private.mary_customer_links(thread_id,customer_id,state,evidence_ref,proposed_by,reviewed_by,verified_at,expires_at)
 values(t,owner,'verified','Synthetic verified owner',staff,reviewer,now()-interval '1 day',now()+interval '1 day') returning id into identity_link;
 insert into proguard_private.mary_customer_consents(customer_id,channel,purpose,status,evidence_ref,notice_version,source,recorded_by,expires_at)
 values(owner,'whatsapp','service_updates','granted','Fixture consent','1','signed_record',staff,now()+interval '1 day');
 insert into proguard_private.mary_delivery_policies(channel,account_ref,recipient_ref,department_id,active,timezone,open_minute,close_minute,daily_max,contact_max,gap_seconds,approved_by,evidence_ref,expires_at)
 values('whatsapp','fixture-s4','fixture-s4-recipient',d,true,'America/Fortaleza',0,1440,10,2,60,staff,'Fixture only',now()+interval '1 day');
 insert into proguard_private.mary_delivery_subscriptions(thread_id,link_id,categories,open_minute,close_minute,evidence_ref,actor_id,expires_at)
 values(t,identity_link,array['operations'],0,1440,'Fixture only',staff,now()+interval '1 day');
 assert jsonb_array_length(proguard_private.mary_owned_fleet(t))=1;
 insert into proguard_private.channel_inbox(id,channel,provider_event_id,body_sha256,provider_account_id,provider_recipient_id,
  department_id,sender_ref,message_kind,message_text,provider_event_at)
 values(i,'whatsapp',i::text,repeat('a',64),'fixture-s4','fixture-s4-recipient',d,'fixture-sender','text','Solicitar descida',now_at);
 insert into proguard_private.mary_contextual_turns(inbox_id,thread_id,topic,reply,needs_review,event_at,launch_vessel,launch_fingerprint)
 values(i,t,'launch','Pedido sintético',true,now_at,vessel,md5(proguard_private.mary_owned_fleet(t)::text));
 assert jsonb_array_length(public.mary_launch_reviews(t)->'pending')=1;
 args:=jsonb_build_object('thread_id',t,'inbox_id',i,'reviewed_inbox',i,'vessel_id',vessel,'version',1,
  'planned_departure',departure,'planned_return',arrival,'occupancy',2,'responsible','Synthetic lead','destination','Synthetic route',
  'fuel','full','confirmed',true);
 begin
   perform public.mary_staff_operation('launch',args||jsonb_build_object('vessel_id',other_vessel),gen_random_uuid());
   raise exception 'Other customer vessel accepted';
 exception when insufficient_privilege or check_violation then null; end;
 ticket:=public.mary_staff_operation('launch',args,key);
 assert public.mary_staff_operation('launch',args,key)=ticket;
 cycle:=(ticket->>'cycle_id')::uuid; task:=(ticket->>'task_id')::uuid;
 assert (select count(*) from proguard_private.nautical_cycles where vessel_id=vessel)=1;
 ticket:=public.mary_staff_operation('advance',jsonb_build_object('vessel_id',vessel,'version',ticket->'version',
  'event','prepare','evidence','Synthetic preparation','confirmed',true),gen_random_uuid());
 begin
  perform public.mary_staff_operation('advance',jsonb_build_object('vessel_id',vessel,'version',ticket->'version',
   'event','ready','evidence','Synthetic readiness','confirmed',true),gen_random_uuid());
  raise exception 'Fuel request ignored';
 exception when check_violation then null; end;
 ticket:=public.mary_staff_operation('fuel',jsonb_build_object('vessel_id',vessel,'version',ticket->'version','cycle_id',cycle,
  'evidence','Synthetic meter check','confirmed',true),gen_random_uuid());
 foreach step in array array['ready','depart','ascend','return'] loop
  ticket:=public.mary_staff_operation('advance',jsonb_build_object('vessel_id',vessel,'version',ticket->'version',
   'event',step,'evidence','Synthetic physical operation','confirmed',true),gen_random_uuid());
 end loop;
 assert ticket->>'stage'='returned';
 assert (select status from public.operational_tasks where id=task)='done';
 assert (select count(*) from proguard_private.outbox where aggregate_id=cycle and event_type='nautical.fuel_completed')=1;
 assert (select count(*) from proguard_private.outbox where aggregate_id=cycle and event_type='nautical.returned')=1;
 assert (select count(*) from proguard_private.mary_delivery_jobs j where j.thread_id=t and j.topic='nautical.returned'
 and proguard_private.mary_update_text(j.event_id,t) like '%recolhimento%')=1,
 format('returned %s, jobs %s', (select proguard_private.mary_update_text(e.id,t) from proguard_private.outbox e where e.aggregate_id=cycle and e.event_type='nautical.returned'),
 (select string_agg(j.topic||':'||j.state,',') from proguard_private.mary_delivery_jobs j where j.thread_id=t));
 assert not exists(select 1 from proguard_private.mary_delivery_jobs j where j.thread_id=t and j.topic='nautical.ready'
 and proguard_private.mary_update_text(j.event_id,t) is not null);
 assert jsonb_array_length(public.mary_launch_reviews(t)->'pending')=0;
end; $$;
rollback;
