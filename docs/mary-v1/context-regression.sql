
-- Execute in an isolated rollback transaction. No provider messages.
do $test$
declare dep uuid; th uuid:=gen_random_uuid(); th2 uuid:=gen_random_uuid(); ib uuid; old uuid:=gen_random_uuid(); sender text:='memory-test-'||gen_random_uuid()::text; res text; rec record; actual_subject text;
begin
 perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 select department_id into dep from proguard_private.meta_channel_accounts where channel='whatsapp' and provider_account_id='1172289471849809' and provider_recipient_id='1418409091364984';
 insert into proguard_private.mary_threads(id,department_id,channel,account_ref,recipient_ref,sender_ref) values(th,dep,'whatsapp','1172289471849809','1418409091364984',sender),(th2,dep,'whatsapp','1172289471849809','1418409091364984',sender||'-2');
 insert into proguard_private.channel_inbox(id,channel,provider_event_id,body_sha256,provider_account_id,provider_recipient_id,department_id,sender_ref,message_kind,message_text,provider_event_at,status) values(old,'whatsapp',old::text,repeat('a',64),'1172289471849809','1418409091364984',dep,sender,'text','Vcs tem passeios',clock_timestamp()-interval '3 hours 34 minutes','review_required');
 insert into proguard_private.mary_inbound_drafts(inbox_id,thread_id,intent,reason,draft) values(old,th,'customer_support','public_kb','Histórico de teste sobre passeios');
 for rec in select * from (values
 (1,'Valores?','passeios','R$ 4.000'),(2,'Somos 10','passeios','10 pessoa'),(3,'amanhã','passeios','10 pessoa'),(4,'Pérola do Bonfim','perola','10 pessoa'),(5,'Quanto custa?','perola','R$ 4.000'),(6,'E jet ski?','jetski','R$ 750,00'),(7,'2 horas','jetski','R$ 750,00'),(8,'Pousada','hospedagem','apartamentos'),(9,'Preços?','hospedagem','R$ 440'),(10,'Garagem náutica','garagem','armazenamento'),(11,'Valores?','garagem','valor atualizado')
 ) as x(n,msg,expected,fragment) loop
  ib:=gen_random_uuid();
  insert into proguard_private.channel_inbox(id,channel,provider_event_id,body_sha256,provider_account_id,provider_recipient_id,department_id,sender_ref,message_kind,message_text,provider_event_at) values(ib,'whatsapp',ib::text,repeat('b',64),'1172289471849809','1418409091364984',dep,sender,'text',rec.msg,clock_timestamp());
  res:=proguard_private.mary_contextual_turn(ib,th);
  select ct.service_subject into actual_subject from proguard_private.mary_contextual_turns ct where ct.inbox_id=ib;
  if res is null or actual_subject is distinct from rec.expected or position(lower(rec.fragment) in lower(res))=0 then raise exception 'Step % failed, subject %, reply %',rec.n,actual_subject,res;end if;
  if rec.n=6 and exists(select 1 from proguard_private.mary_contextual_turns ct where ct.inbox_id=ib and (ct.party is not null or ct.service_date is not null)) then raise exception 'Prior service slots leaked';end if;
 end loop;
 ib:=gen_random_uuid();
 insert into proguard_private.channel_inbox(id,channel,provider_event_id,body_sha256,provider_account_id,provider_recipient_id,department_id,sender_ref,message_kind,message_text,provider_event_at) values(ib,'whatsapp',ib::text,repeat('c',64),'1172289471849809','1418409091364984',dep,sender||'-2','text','Valores?',clock_timestamp());
 if proguard_private.mary_contextual_turn(ib,th2) is not null then raise exception 'Cross-thread context leak';end if;
end;$test$;
