-- Synthetic conversation and plan fixtures, transaction rollback only; no provider calls.
do $test$
declare d uuid;acct text;rec text;sender text:='integration-context-'||gen_random_uuid()::text;other text:='integration-semantic-'||gen_random_uuid()::text;ib uuid;th uuid;reply text;reason text;case_row record;
begin
 if exists(select 1 from proguard_private.channel_inbox where status='queued') then raise exception 'Run integration regression only with empty inbound queue';end if;
 select department_id,provider_account_id,provider_recipient_id into d,acct,rec from proguard_private.meta_channel_accounts where channel='whatsapp' and provider_account_id='1172289471849809' and provider_recipient_id='1418409091364984' and active and outbound_enabled;
 if d is null then raise exception 'Test channel configuration unavailable';end if;
 perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 for case_row in select * from (values
  (1,sender,'Boa tarde, Valentina','jetski','contextual_turn','valentina','R$ 1.700','Boa tarde!'),
  (2,sender,'Valores?','jetski','contextual_turn','valentina','R$ 1.700',null),
  (3,sender,'Outro assunto','jetski','contextual_turn',null,'qual assunto',null),
  (4,other,'Boa noite, qual o endereço da marina?','localizacao','semantic_turn',null,'Bonfim','Boa noite!')
 ) as v(n,who,msg,fact,expected_reason,expected_subject,fragment,greeting) loop
  ib:=gen_random_uuid();
  insert into proguard_private.channel_inbox(id,channel,provider_event_id,body_sha256,provider_account_id,provider_recipient_id,department_id,sender_ref,message_kind,message_text,provider_event_at)
  values(ib,'whatsapp',ib::text,repeat('e',64),acct,rec,d,case_row.who,'text',case_row.msg,now()-interval '10 seconds'+make_interval(secs=>case_row.n));
  insert into proguard_private.mary_semantic_jobs(inbox_id,lease,state,goal,action,question,fact_topic,fact_hash,finished_at)
  select ib,gen_random_uuid(),'ready','information','answer','none',k.topic,encode(sha256(convert_to(k.answer,'UTF8')),'hex'),clock_timestamp() from proguard_private.mary_public_kb k where k.topic=case_row.fact and k.enabled;
  if not found then raise exception 'Required fact unavailable';end if;
  if proguard_private.process_mary_inbound(1)<>1 then raise exception 'Inbound fixture processing failed';end if;
  select x.thread_id,x.reason into th,reason from proguard_private.mary_inbound_drafts x where x.inbox_id=ib;
  if reason is distinct from case_row.expected_reason then raise exception 'Step % precedence failed: %',case_row.n,reason;end if;
  if (select c.service_subject from proguard_private.mary_contextual_turns c where c.inbox_id=ib) is distinct from case_row.expected_subject then raise exception 'Step % subject failed',case_row.n;end if;
  select c.answer into reply from proguard_private.mary_public_candidate(ib)c;
  if reply is null or position(lower(case_row.fragment) in lower(reply))=0 or (case_row.greeting is not null and left(reply,char_length(case_row.greeting))<>case_row.greeting) then raise exception 'Step % outbound rendering failed: %',case_row.n,reply;end if;
  if case_row.n in (1,2) and reply like '%R$ 750%' then raise exception 'Unrelated semantic price returned';end if;
  if case_row.n=4 then
   update proguard_private.mary_semantic_jobs set fact_hash=repeat('0',64) where inbox_id=ib;
   if exists(select 1 from proguard_private.mary_public_candidate(ib)) then raise exception 'Changed semantic evidence remained eligible';end if;
  end if;
 end loop;
end;$test$;
