
-- Synthetic fixtures only. Entire transaction must roll back; never run a provider worker here.
do $test$
declare d uuid;a uuid:=gen_random_uuid();b uuid:=gen_random_uuid();t1 uuid:=gen_random_uuid();t2 uuid:=gen_random_uuid();v uuid:=gen_random_uuid();cy uuid:=gen_random_uuid();e uuid:=gen_random_uuid();owner uuid:=gen_random_uuid();job uuid; inbound uuid:=gen_random_uuid(); wa_reply text; n integer; acct text:='1172289471849809'; rec text:='1418409091364984'; 
begin
 select department_id into d from proguard_private.meta_channel_accounts where channel='whatsapp' and provider_account_id=acct and provider_recipient_id=rec and active and outbound_enabled;
 if d is null then raise exception 'Test requires configured channel metadata';end if;
 insert into auth.users(id,email) values(a,a::text||'@example.invalid'),(b,b::text||'@example.invalid');
 insert into public.memberships(user_id,role,department_id) values(a,'admin',null),(b,'operator',d);
 insert into proguard_private.mary_threads(id,department_id,channel,account_ref,recipient_ref,sender_ref) values(t1,d,'whatsapp',acct,rec,'fixture-'||t1::text),(t2,d,'whatsapp',acct,rec,'fixture-'||t2::text);
 insert into proguard_private.channel_inbox(channel,provider_event_id,body_sha256,provider_account_id,provider_recipient_id,department_id,sender_ref,message_kind,message_text,provider_event_at,status)
 values('whatsapp',gen_random_uuid()::text,repeat('a',64),acct,rec,d,'fixture-'||t1::text,'text','fixture',now()-interval '1 second','review_required'),
 ('whatsapp',gen_random_uuid()::text,repeat('b',64),acct,rec,d,'fixture-'||t2::text,'text','fixture',now()-interval '1 second','review_required');
 perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated','aal','aal2')::text,true);
 if not proguard_private.mary_proactive_enroll_access(a,t1,null,'synthetic test',true,true) or not proguard_private.mary_proactive_enroll_access(b,t2,null,'synthetic test',true,false) then raise exception 'Enrollment failed';end if;
 begin perform proguard_private.mary_proactive_enroll_access(b,t2,null,'synthetic test',true,true);raise exception 'Operator obtained command access';exception when insufficient_privilege then null;end;
 begin perform proguard_private.mary_notification_route_set(b,d,'finance_overdue',true,'synthetic consent');raise exception 'Operator obtained finance notice';exception when insufficient_privilege then null;end;
 begin perform proguard_private.mary_notification_route_set(b,(select id from public.departments where id<>d limit 1),'nautical_launch_requested',true,'synthetic consent');raise exception 'Cross-department route';exception when insufficient_privilege then null;end;
 if not proguard_private.mary_notification_route_set(a,d,'nautical_launch_requested',true,'synthetic consent') or not proguard_private.mary_notification_route_set(b,d,'nautical_launch_requested',true,'synthetic consent') then raise exception 'Route setup failed';end if;
 update proguard_private.mary_notification_routes set updated_at=now()-interval '2 seconds' where staff_user in (a,b);
 insert into public.customers(id,department_id,name) values(owner,d,'Synthetic fixture');
 insert into proguard_private.nautical_vessels(id,department_id,owner_id,name,registration) values(v,d,owner,'Synthetic vessel','TEST-'||left(v::text,8));
 insert into proguard_private.nautical_cycles(id,vessel_id,stage) values(cy,v,'requested');
 insert into proguard_private.nautical_events(id,vessel_id,cycle_id,actor_id,source,operation,next_stage,created_at) values(e,v,cy,a,'erp','request','requested',now()-interval '1 second');
 perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 perform proguard_private.mary_proactive_tick();
 select id into job from proguard_private.mary_proactive_jobs where source_event_id=e;
 if job is null then raise exception 'Event not projected';end if;
 select count(*) into n from proguard_private.meta_outbound where auto_proactive_id=job and status='queued';
 if n<>2 then raise exception 'Expected two queued deliveries, found %, eligible target %',n,(select count(*) from proguard_private.mary_proactive_target(job,t1));end if;
 if exists(select 1 from proguard_private.meta_outbound where auto_proactive_id=job and not proguard_private.mary_proactive_eligible(id)) then raise exception 'Initial delivery eligibility failed';end if;
 perform proguard_private.mary_proactive_tick();
 if (select count(*) from proguard_private.meta_outbound where auto_proactive_id=job)<>2 then raise exception 'Duplicate fanout';end if;

 -- Advance fixture timestamps to simulate a delivered notice whose SLA elapsed.
 update proguard_private.mary_notification_routes set acknowledgement_minutes=5,updated_at=now()-interval '10 minutes' where staff_user=b and department_id=d and kind='nautical_launch_requested';
 update proguard_private.nautical_events set created_at=now()-interval '7 minutes' where id=e;
 update proguard_private.mary_proactive_jobs set created_at=now()-interval '7 minutes' where id=job;
 update proguard_private.meta_outbound set created_at=now()-interval '7 minutes',status='accepted',provider_id='sla-'||gen_random_uuid()::text,provider_status='delivered' where auto_proactive_id=job and thread_id=t2;
 -- A status alone must not create the SLA task.
 perform proguard_private.mary_proactive_tick();
 if exists(select 1 from proguard_private.mary_proactive_jobs where id=job and task_id is not null) then raise exception 'SLA escalated without receipt';end if;
 insert into proguard_private.meta_delivery_events(channel,account_ref,recipient_ref,provider_id,sender_ref,status,provider_at)
 select channel,account_ref,recipient_ref,provider_id,sender_ref,'delivered',now()-interval '6 minutes' from proguard_private.meta_outbound where auto_proactive_id=job and thread_id=t2;
 perform proguard_private.mary_proactive_tick();perform proguard_private.mary_proactive_tick();
 if (select count(*) from public.operational_tasks where mary_system_source=job)<>1 then raise exception 'SLA task missing or duplicated';end if;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated','aal','aal2')::text,true);
 perform proguard_private.mary_notification_acknowledge(job);perform proguard_private.mary_notification_acknowledge(job);
 if (select count(*) from proguard_private.mary_notification_ack where job_id=job)<>1 then raise exception 'Duplicate acknowledgement';end if;
 if not exists(select 1 from jsonb_array_elements(proguard_private.mary_proactive_read()->'jobs') j where j->>'id'=job::text and jsonb_array_length(j->'deliveries')=2 and (j->>'acknowledgement_count')::int=1) then raise exception 'ERP projection missing';end if;

 -- Test explicit staff-channel acknowledgement; no real provider call or persisted receipt.
 update proguard_private.meta_outbound set status='accepted',provider_id='synthetic-'||gen_random_uuid()::text where auto_proactive_id=job and thread_id=t2;
 insert into proguard_private.channel_inbox(id,channel,provider_event_id,body_sha256,provider_account_id,provider_recipient_id,department_id,sender_ref,message_kind,message_text,provider_event_at,status)
 values(inbound,'whatsapp',inbound::text,repeat('c',64),acct,rec,d,'fixture-'||t2::text,'text','/mary ciente | '||job::text,now()-interval '1 second','queued');
 perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 wa_reply:=proguard_private.mary_staff_whatsapp_action(inbound,t2);
 if wa_reply is not null then raise exception 'Operator accessed staff command dispatcher';end if;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',b,'role','authenticated','aal','aal1')::text,true);
 if not public.mary_notification_acknowledge(job) then raise exception 'Operator ERP acknowledgement failed';end if;
 if (select count(*) from proguard_private.mary_notification_ack where job_id=job)<>2 then raise exception 'Operator acknowledgement missing';end if;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated','aal','aal2')::text,true);
 perform proguard_private.mary_notification_route_set(b,d,'nautical_launch_requested',false,'synthetic revocation');
 if exists(select 1 from proguard_private.meta_outbound where auto_proactive_id=job and thread_id=t2 and proguard_private.mary_proactive_eligible(id)) then raise exception 'Revoked route still eligible';end if;
 update proguard_private.nautical_cycles set stage='preparing' where id=cy;
 if exists(select 1 from proguard_private.meta_outbound where auto_proactive_id=job and proguard_private.mary_proactive_eligible(id)) then raise exception 'Stale stage eligible';end if;
 if has_table_privilege('authenticated','proguard_private.mary_notification_routes','SELECT') or has_table_privilege('anon','proguard_private.mary_notification_ack','SELECT') then raise exception 'Private data exposed';end if;
end;$test$;