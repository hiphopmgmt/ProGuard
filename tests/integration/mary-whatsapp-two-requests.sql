begin;
do $$
declare d uuid; a uuid:=gen_random_uuid(); th uuid:=gen_random_uuid(); ib uuid; ans text; msg text;
begin
 select id into d from public.departments where name='Marina';
 insert into auth.users(id) values(a);
 insert into public.memberships(user_id,role,department_id) values(a,'admin',null);
 insert into proguard_private.meta_channel_accounts(channel,provider_account_id,provider_recipient_id,department_id,active,outbound_enabled)
 values('whatsapp','1172289471849809','1418409091364984',d,true,true)
 on conflict(channel,provider_account_id,provider_recipient_id) do update set active=true,outbound_enabled=true,department_id=excluded.department_id;
 update proguard_private.mary_public_kb_control set enabled=true,enabled_at=now()-interval '1 day';
 insert into proguard_private.mary_public_kb(topic,pattern,answer,source_reference,priority,enabled)
 values('passeios','passeios','Passeios publicados de lancha e catamarã.','synthetic source',30,true),
 ('horarios','horario','Aberta de terça a domingo no horário regular publicado.','synthetic source',70,true)
 on conflict(topic) do update set enabled=true,answer=excluded.answer;
 insert into proguard_private.mary_threads(id,department_id,channel,account_ref,recipient_ref,sender_ref)
 values(th,d,'whatsapp','1172289471849809','1418409091364984','fixture-staff');
 insert into proguard_private.mary_proactive_contacts(staff_user,thread_id,consent_evidence,active,verified_by,expires_at,ops_access)
 values(a,th,'fixture only',true,a,now()+interval '1 hour',true);
 perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 foreach msg in array array['Mary gostaria de solicitar uma descida','Me fale sobre os passeios que vcs oferecerem e sobre o horário de funcionamento'] loop
  ib:=gen_random_uuid();
  insert into proguard_private.channel_inbox(id,channel,provider_event_id,body_sha256,provider_account_id,provider_recipient_id,department_id,sender_ref,message_kind,message_text,provider_event_at)
  values(ib,'whatsapp',ib::text,repeat('a',64),'1172289471849809','1418409091364984',d,'fixture-staff','text',msg,
   now()-case when msg like '%descida' then interval '2 seconds' else interval '1 second' end);
  perform public.process_mary_inbound(10);
  select answer into ans from proguard_private.mary_public_candidate(ib);
  if msg like '%descida' then
   assert coalesce(ans like '%Embarcações%Ainda não registrei a solicitação.%',false), coalesce(ans,'no staff response');
  else
   assert coalesce(ans like '%lancha e catamarã%terça a domingo%',false), coalesce(ans,'no combined response');
  end if;
 end loop;
 assert not exists(select from proguard_private.nautical_events where actor_id=a);
end; $$;
rollback;
