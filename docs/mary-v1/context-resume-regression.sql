
do $test$
declare dep uuid;th uuid:=gen_random_uuid();ib uuid;sender text:='resume-test-'||gen_random_uuid()::text;res text;rec record;st record;
begin
 perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 select department_id into dep from proguard_private.meta_channel_accounts where channel='whatsapp' and provider_account_id='1172289471849809' and provider_recipient_id='1418409091364984';
 insert into proguard_private.mary_threads(id,department_id,channel,account_ref,recipient_ref,sender_ref) values(th,dep,'whatsapp','1172289471849809','1418409091364984',sender);
 for rec in select * from (values
 (1,'Passeios','passeios',null::int,null::int,'Jean Mermoz'),
 (2,'Somos 10','passeios',10,null,'10 pessoa'),
 (3,'Na verdade, somos 12','passeios',12,null,'12 pessoa'),
 (4,'Bom dia','passeios',12,null,'Estávamos conversando'),
 (5,'Amanhã','passeios',12,null,'12 pessoa'),
 (6,'Quais os horários?','passeios',12,null,'horários disponíveis'),
 (7,'Jet ski','jetski',null,null,'R$ 750,00'),
 (8,'2 horas','jetski',null,120,'R$ 750,00'),
 (9,'Corrigindo, 3 horas','jetski',null,180,'R$ 750,00'),
 (10,'Outro assunto',null,null,null,'qual assunto')
 ) as v(n,msg,subject,party,duration,fragment) loop
  ib:=gen_random_uuid();
  insert into proguard_private.channel_inbox(id,channel,provider_event_id,body_sha256,provider_account_id,provider_recipient_id,department_id,sender_ref,message_kind,message_text,provider_event_at) values(ib,'whatsapp',ib::text,repeat('b',64),'1172289471849809','1418409091364984',dep,sender,'text',rec.msg,clock_timestamp());
  res:=proguard_private.mary_contextual_turn(ib,th);
  select service_subject,party,duration_minutes into st from proguard_private.mary_contextual_turns where inbox_id=ib;
  if res is null or st.service_subject is distinct from rec.subject or st.party is distinct from rec.party or st.duration_minutes is distinct from rec.duration or position(lower(rec.fragment) in lower(res))=0 then raise exception 'Resume step % failed: %, %, %, %',rec.n,res,st.service_subject,st.party,st.duration_minutes;end if;
 end loop;
 ib:=gen_random_uuid();
 insert into proguard_private.channel_inbox(id,channel,provider_event_id,body_sha256,provider_account_id,provider_recipient_id,department_id,sender_ref,message_kind,message_text,provider_event_at) values(ib,'whatsapp',ib::text,repeat('c',64),'1172289471849809','1418409091364984',dep,sender,'text','Valores?',clock_timestamp());
 if proguard_private.mary_contextual_turn(ib,th) is not null then raise exception 'Reset leaked old subject';end if;
end;$test$;