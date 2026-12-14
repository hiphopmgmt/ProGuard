-- M08/M19. Run on the isolated db-run.mjs harness, no provider calls or real identities.
begin;
insert into auth.users(id,email,email_confirmed_at) select ('b0000000-2000-4000-8000-00000000000'||n)::uuid,
  'center-'||n||'@example.invalid',now() from generate_series(1,6) n;
insert into public.memberships(user_id,role,department_id)
 select ('b0000000-2000-4000-8000-00000000000'||n)::uuid,
  case n when 1 then 'admin' when 4 then 'operator' when 6 then 'finance' else 'manager' end,
  case when n=1 then null else (select id from public.departments where name=case n when 5 then 'Eventos' else 'Marina' end) end
 from generate_series(1,6) n;
insert into public.customers(id,name,email,department_id)
 select 'ca000000-2000-4000-8000-000000000001','Cliente de teste','hidden@example.invalid',id from public.departments where name='Marina';
insert into proguard_private.mary_threads(id,department_id,channel,account_ref,recipient_ref,sender_ref)
 select ('aa000000-2000-4000-8000-00000000000'||n)::uuid,
  (select id from public.departments where name=case n when 3 then 'Eventos' else 'Marina' end),
  'whatsapp','test-center','recipient-value','sender-value-'||n from generate_series(1,6) n;
insert into proguard_private.mary_customer_links(thread_id,customer_id,state,evidence_ref,proposed_by,reviewed_by,verified_at,expires_at)
 values('aa000000-2000-4000-8000-000000000001','ca000000-2000-4000-8000-000000000001','verified','test-verification',
  'b0000000-2000-4000-8000-000000000002','b0000000-2000-4000-8000-000000000003',now()-interval '1 day',now()+interval '2 days');
insert into proguard_private.mary_customer_consents(customer_id,channel,purpose,status,evidence_ref,notice_version,source,recorded_by,expires_at)
 select 'ca000000-2000-4000-8000-000000000001',c,'personalization','granted','evidence','1','staff_record',
  'b0000000-2000-4000-8000-000000000002',now()+interval '70 days' from unnest(array['erp','whatsapp']) c;
insert into proguard_private.channel_inbox(id,channel,provider_event_id,body_sha256,received_at,
 provider_account_id,provider_recipient_id,department_id,sender_ref,message_kind,message_text,status)
 select ('ab000000-2000-4000-8000-00000000000'||n)::uuid, channel,'synthetic-center-'||n,repeat('b',64),now(),
   account_ref,recipient_ref,department_id,sender_ref,'text',
   (array['Preciso de uma pessoa, socorro','Olá','Outra área','Estou insatisfeito','Quero um atendente','Não entendi','Não entendi de novo'])[n],
   'review_required'
 from generate_series(1,7) n join proguard_private.mary_threads t on t.id=('aa000000-2000-4000-8000-00000000000'||least(n,6))::uuid;
insert into proguard_private.mary_inbound_drafts(inbox_id,thread_id,intent,reason,draft)
 select ('ab000000-2000-4000-8000-00000000000'||n)::uuid,('aa000000-2000-4000-8000-00000000000'||least(n,6))::uuid,
 'greeting','test','A draft that must be suppressed' from generate_series(1,7)n order by n;

do $$
begin
 assert (select count(*)=4 from proguard_private.mary_handoff_cases where thread_id::text like 'aa000000-2000-4000-8000%' and state='pending' and priority='priority');
 assert (select count(*)=4 from proguard_private.mary_inbound_drafts where thread_id::text like 'aa000000-2000-4000-8000%' and draft is null and reason in ('center_safety','center_human','center_complaint','center_confusion'));
 assert not has_table_privilege('authenticated','proguard_private.mary_center_control','select');
 assert not has_function_privilege('anon','public.mary_center_read(uuid,integer)','execute');
end $$;
set local role authenticated;
set local request.jwt.claims='{"role":"authenticated","aal":"aal1","sub":"b0000000-2000-4000-8000-000000000002"}';
do $$
begin
 perform public.mary_center_read();
 raise exception 'Manager accessed a private conversation without MFA';
exception when insufficient_privilege then null;
end $$;
set local request.jwt.claims='{"role":"authenticated","aal":"aal2","sub":"b0000000-2000-4000-8000-000000000006"}';
do $$
begin
 perform public.mary_center_read();
 raise exception 'Finance accessed a private conversation';
exception when insufficient_privilege then null;
end $$;
set local request.jwt.claims='{"role":"authenticated","aal":"aal1","sub":"b0000000-2000-4000-8000-000000000004"}';
do $$
declare chat uuid:='aa000000-2000-4000-8000-000000000001';
 plain uuid:='aa000000-2000-4000-8000-000000000002';
 foreign_chat uuid:='aa000000-2000-4000-8000-000000000003';
 state jsonb:=public.mary_center_read(chat);
begin
 assert state->>'role'='operator' and state->'health'='null'::jsonb;
 assert state#>>'{detail,id}'=chat::text and state#>>'{queue,0,urgent}'='true';
 assert state#>>'{metrics,threads}'='5' and state#>>'{metrics,urgent}'='4';
 assert state::text!~'(hidden@example|sender-value|recipient-value|Outra área|finance|A draft that)';
 assert state#>'{detail,team}'='[]'::jsonb;
 begin
   perform public.mary_center_decide('take',chat,state#>>'{detail,version}',gen_random_uuid(),'{}');
   raise exception 'Operator took manager case';
 exception when insufficient_privilege then null; end;
 begin
   perform public.mary_center_decide('take',foreign_chat,state#>>'{detail,version}',gen_random_uuid(),'{}');
   raise exception 'Cross-department transfer';
 exception when insufficient_privilege then null; end;
 begin
   perform public.mary_center_decide('pause',null,state#>>'{settings,version}',gen_random_uuid(),'{}');
   raise exception 'Operator paused global automation';
 exception when insufficient_privilege then null; end;
 state:=public.mary_center_read(plain);
 assert public.mary_center_decide('take',plain,state#>>'{detail,version}',gen_random_uuid(),'{}');
 state:=public.mary_center_read(plain);
 assert state#>>'{metrics,mine}'='1';
 assert public.mary_center_decide('resume',plain,state#>>'{detail,version}',gen_random_uuid(),'{}');
end $$;

set local request.jwt.claims='{"role":"authenticated","aal":"aal2","sub":"b0000000-2000-4000-8000-000000000002"}';
do $$
declare chat uuid:='aa000000-2000-4000-8000-000000000001';
 state jsonb:=public.mary_center_read(chat);
 rev text:=state#>>'{detail,version}';
 k uuid:=gen_random_uuid();
begin
 assert public.mary_center_decide('take',chat,rev,k,'{}');
 assert public.mary_center_decide('take',chat,rev,k,'{}');
 begin
   perform public.mary_center_decide('resume',chat,rev,k,'{}');
   raise exception 'Conflicting replay';
 exception when unique_violation then null; end;
 begin
   perform public.mary_center_decide('take',chat,rev,gen_random_uuid(),'{}');
   raise exception 'Stale transition';
 exception when serialization_failure then null; end;
 begin
   perform public.change_mary_thread(chat,'resume');
   raise exception 'Legacy bypass of pending case';
 exception when check_violation then null; end;
 state:=public.mary_center_read(chat);
 assert state#>>'{detail,actions,0,mine}'='true';
 begin
   perform public.mary_center_decide('transfer',chat,state#>>'{detail,version}',gen_random_uuid(),'{"target":"b0000000-2000-4000-8000-000000000005"}');
   raise exception 'Transfer outside department';
 exception when insufficient_privilege then null; end;
 assert public.mary_center_decide('transfer',chat,state#>>'{detail,version}',gen_random_uuid(),'{"target":"b0000000-2000-4000-8000-000000000003"}');
 state:=public.mary_center_read(chat);
 assert state#>>'{detail,actions,0,mine}'='false';
 assert state#>>'{queue,0,owner}'='b0000000-2000-4000-8000-000000000003';
end $$;

set local request.jwt.claims='{"role":"authenticated","aal":"aal2","sub":"b0000000-2000-4000-8000-000000000003"}';
do $$
declare chat uuid:='aa000000-2000-4000-8000-000000000001';
 state jsonb:=public.mary_center_read(chat);
 payload jsonb:='{"customer":"ca000000-2000-4000-8000-000000000001","field":"language","value":"pt-BR","days":30,"evidence":"customer test"}';
begin
 assert state#>>'{detail,actions,0,mine}'='true';
 assert public.mary_center_decide('resolve',chat,state#>>'{detail,version}',gen_random_uuid(),
   jsonb_build_object('case',state#>>'{detail,actions,0,id}','confirmed',true,'note','Verified by staff'));
 state:=public.mary_center_read(chat);
 assert state#>>'{metrics,mine}'='1' and state#>'{detail,actions}'='[]'::jsonb;
 assert public.mary_center_decide('resume',chat,state#>>'{detail,version}',gen_random_uuid(),'{}');
 state:=public.mary_center_read(chat);
 assert state#>>'{metrics,mine}'='0';
 assert public.mary_center_decide('memory',chat,state#>>'{detail,version}',gen_random_uuid(),payload);
 state:=public.mary_center_read(chat);
 assert state#>>'{detail,preferences,0,value}'='pt-BR';
 begin
   perform public.mary_center_decide('memory',chat,state#>>'{detail,version}',gen_random_uuid(),payload);
   raise exception 'Memory overwrite without revision';
 exception when serialization_failure then null; end;
 assert public.mary_center_decide('memory',chat,state#>>'{detail,version}',gen_random_uuid(),payload||
   jsonb_build_object('value','en','previous',state#>>'{detail,preferences,0,confirmed_at}'));
 state:=public.mary_center_read(chat);
 assert state#>>'{detail,preferences,0,value}'='en';
 assert state::text!~'(customer test|Verified by staff|sender-value|hidden@example)';
end $$;

set local request.jwt.claims='{"role":"authenticated","aal":"aal2","sub":"b0000000-2000-4000-8000-000000000001"}';
do $$
declare state jsonb:=public.mary_center_read();
begin
 assert public.mary_center_decide('pause',null,state#>>'{settings,version}',gen_random_uuid(),'{}');
 state:=public.mary_center_read();
 assert state#>>'{settings,paused}'='true';
 assert public.mary_center_decide('reminders_off',null,state#>>'{settings,version}',gen_random_uuid(),'{}');
 state:=public.mary_center_read();
 assert public.mary_center_decide('tone',null,state#>>'{settings,version}',gen_random_uuid(),'{"tone":"formal"}');
 state:=public.mary_center_read();
 assert public.mary_center_decide('unpause',null,state#>>'{settings,version}',gen_random_uuid(),'{}');
 state:=public.mary_center_read();
 assert state#>>'{settings,paused}'='false' and state#>>'{settings,tone}'='formal' and state#>>'{settings,reminders}'='false';
end $$;
reset role;
do $$
begin
 assert proguard_private.mary_global_enabled() and not proguard_private.mary_reminders_enabled();
 assert (select count(*)=1 from proguard_private.mary_center_actions where thread_id='aa000000-2000-4000-8000-000000000001' and verb='take');
 assert (select count(*)=12 from proguard_private.audit_events where actor_id::text like 'b0000000-2000-4000-8000%' and entity_type='mary_center');
end $$;
rollback;
