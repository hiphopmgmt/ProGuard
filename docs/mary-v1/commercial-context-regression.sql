
do $test$
declare dep uuid;th uuid:=gen_random_uuid();ib uuid;sender text:='commercial-context-test-'||gen_random_uuid()::text;res text;rec record;sub text;
begin
 perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 select department_id into dep from proguard_private.meta_channel_accounts where channel='whatsapp' and provider_account_id='1172289471849809' and provider_recipient_id='1418409091364984';
 insert into proguard_private.mary_threads(id,department_id,channel,account_ref,recipient_ref,sender_ref) values(th,dep,'whatsapp','1172289471849809','1418409091364984',sender);
 for rec in select * from (values
 (1,'Vocês têm passeios?','passeios','Valentina'),
 (2,'Valores?','passeios','R$ 2.400'),
 (3,'Valentina','valentina','12 pessoas'),
 (4,'Quanto custa?','valentina','R$ 1.700'),
 (5,'Viva a Vida','viva_vida','11 pessoas'),
 (6,'Preço?','viva_vida','R$ 2.400'),
 (7,'Jean Mermoz','jean_mermoz','75 pessoas'),
 (8,'Valores?','jean_mermoz','R$ 4.000'),
 (9,'Refúgio','refugio','Refúgio'),
 (10,'Quanto custa?','refugio','confirmar o valor'),
 (11,'Jet ski','jetski','R$ 750,00'),
 (12,'2 horas','jetski','R$ 750,00')
 ) as v(n,msg,subject,fragment) loop
  ib:=gen_random_uuid();
  insert into proguard_private.channel_inbox(id,channel,provider_event_id,body_sha256,provider_account_id,provider_recipient_id,department_id,sender_ref,message_kind,message_text,provider_event_at) values(ib,'whatsapp',ib::text,repeat('e',64),'1172289471849809','1418409091364984',dep,sender,'text',rec.msg,clock_timestamp());
  res:=proguard_private.mary_contextual_turn(ib,th);
  select service_subject into sub from proguard_private.mary_contextual_turns where inbox_id=ib;
  if res is null or sub is distinct from rec.subject or position(lower(rec.fragment) in lower(res))=0 then raise exception 'Commercial context step % failed: %, %',rec.n,res,sub;end if;
  if rec.n=4 and res like '%R$ 2.400%' then raise exception 'Wrong vessel price';end if;
  if rec.n=10 and res~'R\$ [0-9]' then raise exception 'Unverified price invented';end if;
 end loop;
end;$test$;
