-- Per-inbox fixture only; no real queue processing or provider calls.
do $test$
declare d uuid;acct text;rec text;th uuid:=gen_random_uuid();ib uuid:=gen_random_uuid();sender text:='fact-binding-'||gen_random_uuid()::text;r text;
begin
 select department_id,provider_account_id,provider_recipient_id into d,acct,rec from proguard_private.meta_channel_accounts where channel='whatsapp' and provider_account_id='1172289471849809' and provider_recipient_id='1418409091364984' and active and outbound_enabled;
 if d is null then raise exception 'Configured channel required';end if;
 perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 insert into proguard_private.mary_threads(id,department_id,channel,account_ref,recipient_ref,sender_ref) values(th,d,'whatsapp',acct,rec,sender);
 insert into proguard_private.channel_inbox(id,channel,provider_event_id,body_sha256,provider_account_id,provider_recipient_id,department_id,sender_ref,message_kind,message_text,provider_event_at) values(ib,'whatsapp',ib::text,repeat('a',64),acct,rec,d,sender,'text','Boa tarde, qual o valor da Valentina?',now()-interval '1 second');
 r:=proguard_private.mary_contextual_turn(ib,th);
 if r is null or position('R$ 1.700' in r)=0 then raise exception 'Confirmed price not found: %',r;end if;
 if not exists(select 1 from proguard_private.mary_contextual_turns where inbox_id=ib and fact_topic='valentina' and fact_hash is not null and not needs_review) then raise exception 'Fact binding or unnecessary handoff';end if;
 insert into proguard_private.mary_inbound_drafts(inbox_id,thread_id,intent,reason,draft) values(ib,th,'customer_support','contextual_turn',r);
 update proguard_private.channel_inbox set status='review_required' where id=ib;
 if not exists(select 1 from proguard_private.mary_public_candidate(ib)c where c.answer like 'Boa tarde!%' and c.answer like '%R$ 1.700%') then raise exception 'Valid candidate rejected';end if;
 update proguard_private.mary_contextual_turns set fact_hash=repeat('0',64) where inbox_id=ib;
 if exists(select 1 from proguard_private.mary_public_candidate(ib)) then raise exception 'Stale contextual fact eligible';end if;
end;$test$;
