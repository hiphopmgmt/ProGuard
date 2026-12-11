
do $test$
declare dep uuid;th uuid:=gen_random_uuid();ib uuid;sender text:='reconcile-test-'||gen_random_uuid()::text;res text;rec record;st record;
begin
 perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 select department_id into dep from proguard_private.meta_channel_accounts where channel='whatsapp' and provider_account_id='1172289471849809' and provider_recipient_id='1418409091364984';
 insert into proguard_private.mary_threads(id,department_id,channel,account_ref,recipient_ref,sender_ref) values(th,dep,'whatsapp','1172289471849809','1418409091364984',sender);
 for rec in select * from (values
 (1,'Vocês abastecem minha lancha?','fuel','abastecer'),
 (2,'Amanhã','fuel','amanhã'),
 (3,'Valores?','fuel','valor do abastecimento'),
 (4,'Boa tarde','fuel','abastecimento'),
 (5,'Quanto custa?','fuel','valor do abastecimento'),
 (6,'Jet ski','jetski','R$ 750,00'),
 (7,'Outro assunto',null,'qual assunto')
 ) as v(n,msg,subject,fragment) loop
  ib:=gen_random_uuid();
  insert into proguard_private.channel_inbox(id,channel,provider_event_id,body_sha256,provider_account_id,provider_recipient_id,department_id,sender_ref,message_kind,message_text,provider_event_at) values(ib,'whatsapp',ib::text,repeat('b',64),'1172289471849809','1418409091364984',dep,sender,'text',rec.msg,clock_timestamp());
  res:=proguard_private.mary_contextual_turn(ib,th);
  select service_subject,service_date into st from proguard_private.mary_contextual_turns where inbox_id=ib;
  if res is null or st.service_subject is distinct from rec.subject or position(lower(rec.fragment) in lower(res))=0 then raise exception 'Reconcile step % failed: %, %',rec.n,res,st.service_subject;end if;
 end loop;
end;$test$;