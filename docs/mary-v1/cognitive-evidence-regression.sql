-- Isolated synthetic rows, no global claim/worker/provider calls.
do $test$
declare d uuid;acct text;rec text; th uuid:=gen_random_uuid(); th2 uuid:=gen_random_uuid(); sender text:='semantic-memory-'||gen_random_uuid()::text; sender2 text:='semantic-other-'||gen_random_uuid()::text; old uuid:=gen_random_uuid(); ib uuid; lease uuid:=gen_random_uuid(); h text; answer text; r text; ok boolean; n integer;
begin
 select department_id,provider_account_id,provider_recipient_id into d,acct,rec from proguard_private.meta_channel_accounts where channel='whatsapp' and provider_account_id='1172289471849809' and provider_recipient_id='1418409091364984' and active and outbound_enabled;
 if d is null then raise exception 'Configured test channel required';end if;
 select k.answer,encode(sha256(convert_to(k.answer,'UTF8')),'hex') into answer,h from proguard_private.mary_public_kb k where k.topic='valentina' and k.enabled;
 if h is null then raise exception 'Valentina fact required';end if;
 perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 insert into proguard_private.mary_threads(id,department_id,channel,account_ref,recipient_ref,sender_ref) values(th,d,'whatsapp',acct,rec,sender),(th2,d,'whatsapp',acct,rec,sender2);
 insert into proguard_private.channel_inbox(id,channel,provider_event_id,body_sha256,provider_account_id,provider_recipient_id,department_id,sender_ref,message_kind,message_text,provider_event_at,status)
 values(old,'whatsapp',old::text,repeat('a',64),acct,rec,d,sender,'text','Queria conhecer aquela opção menor',now()-interval '3 hours','review_required');
 insert into proguard_private.mary_semantic_jobs(inbox_id,lease,state,goal,action,fact_topic,fact_hash,question,finished_at) values(old,gen_random_uuid(),'ready','information','answer','valentina',h,'none',now()-interval '3 hours');
 insert into proguard_private.mary_inbound_drafts(inbox_id,thread_id,intent,reason,draft) values(old,th,'customer_support','semantic_turn',answer);
 ib:=gen_random_uuid();
 insert into proguard_private.channel_inbox(id,channel,provider_event_id,body_sha256,provider_account_id,provider_recipient_id,department_id,sender_ref,message_kind,message_text,provider_event_at) values(ib,'whatsapp',ib::text,repeat('b',64),acct,rec,d,sender,'text','Valores?',now()-interval '3 seconds');
 r:=proguard_private.mary_contextual_turn(ib,th);
 if r is null or position('R$ 1.700' in r)=0 or (select service_subject from proguard_private.mary_contextual_turns where inbox_id=ib)<>'valentina' then raise exception 'Semantic history not recovered: %',r;end if;
 ib:=gen_random_uuid();
 insert into proguard_private.channel_inbox(id,channel,provider_event_id,body_sha256,provider_account_id,provider_recipient_id,department_id,sender_ref,message_kind,message_text,provider_event_at) values(ib,'whatsapp',ib::text,repeat('c',64),acct,rec,d,sender2,'text','Valores?',now()-interval '3 seconds');
 if proguard_private.mary_contextual_turn(ib,th2) is not null then raise exception 'Cross-thread recovery';end if;
 -- Finalization uses only the snapshot associated with the lease.
 insert into proguard_private.mary_semantic_jobs(inbox_id,lease,state,claimed_fact_hashes) values(ib,lease,'leased',jsonb_build_object('valentina',repeat('0',64)));
 begin perform public.mary_semantic_finish(ib,lease,'{"goal":"information","action":"answer","fact":"valentina","question":"none"}'::jsonb);raise exception 'Changed fact accepted';exception when invalid_parameter_value then null;end;
 update proguard_private.mary_semantic_jobs set claimed_fact_hashes=jsonb_build_object('valentina',h) where inbox_id=ib;
 begin perform public.mary_semantic_finish(ib,lease,'{"goal":"booking","action":"answer","fact":"valentina","question":"none"}'::jsonb);raise exception 'Booking plan answered without review';exception when invalid_parameter_value then null;end;
 if public.mary_semantic_finish(ib,gen_random_uuid(),'{"goal":"information","action":"answer","fact":"valentina","question":"none"}'::jsonb) then raise exception 'Wrong lease accepted';end if;
 if not public.mary_semantic_finish(ib,lease,'{"goal":"information","action":"answer","fact":"valentina","question":"none"}'::jsonb) then raise exception 'Valid lease rejected';end if;
 if not exists(select 1 from proguard_private.mary_semantic_jobs j where j.inbox_id=ib and j.state='ready' and j.fact_hash=h and j.claimed_fact_hashes is null) then raise exception 'Evidence finalization mismatch';end if;
 if public.mary_semantic_finish(ib,lease,'{"goal":"information","action":"answer","fact":"valentina","question":"none"}'::jsonb) then raise exception 'Replay accepted';end if;
end;$test$;
