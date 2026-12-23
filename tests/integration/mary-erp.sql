-- Isolated, migrated PostgreSQL only. Synthetic identities and no external I/O.
begin;
set local search_path=proguard_private,public;
set local request.jwt.claims='{"role":"service_role"}';
create function pg_temp.turn(msg text) returns text language plpgsql as $$
declare t mary_threads%rowtype; mid uuid;
begin
 select * into strict t from mary_threads where sender_ref='synthetic-owner';
 insert into channel_inbox(channel,provider_event_id,body_sha256,provider_account_id,provider_recipient_id,sender_ref,department_id,message_kind,message_text,provider_event_at)
 values(t.channel,gen_random_uuid()::text,repeat('0',64),t.account_ref,t.recipient_ref,t.sender_ref,t.department_id,'text',msg,clock_timestamp()) returning id into mid;
 return mary_contextual_turn(mid,t.id);
end $$;
do $$
declare claimed record; dept uuid; customer uuid; thread uuid; vessel uuid; actor uuid:=gen_random_uuid(); r text;
begin
 select id into strict dept from departments where name='Marina';
 insert into meta_channel_accounts(channel,provider_account_id,provider_recipient_id,department_id,active,outbound_enabled)
 values('whatsapp','1172289471849809','1418409091364984',dept,true,true);
 insert into customers(name,department_id) values('Synthetic Owner',dept) returning id into customer;
 insert into mary_threads(department_id,channel,account_ref,recipient_ref,sender_ref)
 values(dept,'whatsapp','1172289471849809','1418409091364984','synthetic-owner') returning id into thread;
 insert into mary_customer_links(thread_id,customer_id,state,evidence_ref,proposed_by,reviewed_by,verified_at,expires_at)
 values(thread,customer,'verified','fixture',gen_random_uuid(),actor,now(),now()+interval '1 day');
 insert into nautical_vessels(department_id,department_ids,owner_id,name,registration,fuel_percent)
 values(dept,array[dept],customer,'Aurora','SYN1001',10) returning id into vessel;
 r:=pg_temp.turn('Mary, como está minha lancha?');
 assert r like '%10%' and r not like '%Sem combustível%',coalesce(r,'null');
 r:=pg_temp.turn('Precisa abastecer?');
 assert r like '%Quer que eu peça%',r;
 update nautical_vessels set fuel_percent=95 where id=vessel;
 r:=pg_temp.turn('Pode sim');
 assert r like '%expirou%',coalesce(r,'null');
 update nautical_vessels set fuel_percent=10 where id=vessel;
 r:=pg_temp.turn('Precisa abastecer?');
 r:=pg_temp.turn('Pode sim');
 assert r like '%Não consegui registrar%',coalesce(r,'null');
 insert into auth.users(id) values(actor);
 insert into memberships(user_id,role) values(actor,'admin');
 insert into channel_inbox(channel,provider_event_id,body_sha256,provider_account_id,provider_recipient_id,sender_ref,department_id,message_kind,message_text,provider_event_at)
 select channel,gen_random_uuid()::text,repeat('1',64),account_ref,recipient_ref,sender_ref,department_id,'text','Pode abastecer',now() from mary_threads where id=thread;
 r:=mary_contextual_turn((select id from channel_inbox where provider_event_at=now()),thread);
 assert r like '%Não registrei%',coalesce(r,'null');
 r:=pg_temp.turn('Pode abastecer até metade do tanque');
 assert r like '%Não registrei%',coalesce(r,'null');
 r:=pg_temp.turn('Cancele a lavagem');
 assert r like '%Não registrei%',coalesce(r,'null');
 r:=pg_temp.turn('Quero tirar arrais');
 assert r like '%Nenhuma inscrição%' and exists(select 1 from mary_contextual_turns where topic='licensing' and needs_review),coalesce(r,'null');
 assert not exists(select from garage_care_jobs);
 r:=pg_temp.turn('Precisa abastecer?');
 r:=pg_temp.turn('Sim');
 assert r like '%ABASTECIMENTO SOLICITADO%',coalesce(r,'null');
 assert (select count(*) from garage_care_jobs where vessel_id=vessel and kind='fuel')=1;
 r:=pg_temp.turn('Pode abastecer');
 assert (select count(*) from garage_care_jobs where vessel_id=vessel)=1;
 assert (select count(*) from operational_tasks)=1;
 r:=pg_temp.turn('Quanto custa a lavagem?');
 assert r like '%equipe%',r;
 r:=pg_temp.turn('Não quero lavar minha lancha');
 assert r like '%Não abri%',r;
 r:=pg_temp.turn('Quero lavar e abastecer');
 assert r like '%Nenhum serviço%',r;
 r:=pg_temp.turn('Qual o endereço da marina?');
 assert r is null;
 r:=pg_temp.turn('Obrigado');
 assert r like 'Por nada%',r;
 r:=pg_temp.turn('Pode descer minha lancha amanhã?');
 assert r like '%horário%',coalesce(r,'null');
 r:=pg_temp.turn('às 14h');
 assert (select count(*) from nautical_cycles where vessel_id=vessel and (planned_departure at time zone 'America/Fortaleza')::time='14:00')=1,coalesce(r,'null');
 assert (select count(*) from garage_care_jobs where vessel_id=vessel)=1;
 insert into nautical_vessels(department_id,department_ids,owner_id,name,registration,fuel_percent)
 values(dept,array[dept],customer,'Brisa','SYN1002',50);
 r:=pg_temp.turn('Quero solicitar lavagem');
 assert r like '%Qual embarcação%',coalesce(r,'null');
 r:=pg_temp.turn('1');
 assert (select count(*) from garage_care_jobs where vessel_id=vessel and kind='washing')=1,coalesce(r,'null');
 r:=pg_temp.turn('sim');
 assert (select count(*) from garage_care_jobs)=2;
 update mary_public_kb set answer='Tarifa sintética atualizada R$ 123' where topic='hospedagem_valor';
 r:=pg_temp.turn('Quanto custa a hospedagem?');
 assert r like '%Tarifa sintética atualizada%',coalesce(r,'null');
 update channel_inbox set status='processed';
 r:=pg_temp.turn('Qual o endereço da marina?');
 select * into strict claimed from public.mary_semantic_claim(2);
 assert public.mary_semantic_finish(claimed.inbox_id,claimed.lease,'{"action":"clarify","goal":"information","fact":"none","question":"details"}'::jsonb);
 assert public.process_mary_inbound(1)=1;
 assert exists(select 1 from mary_inbound_drafts where inbox_id=claimed.inbox_id and reason='semantic_turn');
 insert into channel_inbox(channel,provider_event_id,body_sha256,provider_account_id,provider_recipient_id,sender_ref,department_id,message_kind,message_text,provider_event_at)
 select channel,gen_random_uuid()::text,repeat('1',64),account_ref,recipient_ref,sender_ref,department_id,'text','Pode polir a Brisa?',clock_timestamp() from mary_threads where id=thread;
 assert public.process_mary_inbound(1)=1;
 assert exists(select 1 from garage_care_jobs j join nautical_vessels v on v.id=j.vessel_id where v.name='Brisa' and j.kind='polishing');
 assert public.process_mary_inbound(1)=0;
 r:=pg_temp.turn('Mary, pode descer a Brisa amanhã às 15h?');
 assert exists(select 1 from nautical_cycles c join nautical_vessels v on v.id=c.vessel_id
    where v.name='Brisa' and (c.planned_departure at time zone 'America/Fortaleza')::time='15:00'),coalesce(r,'null');
 r:=pg_temp.turn('Quero saber como lavar a Brisa');
 assert not exists(select 1 from garage_care_jobs where vessel_id<>vessel and kind='washing');
 update mary_customer_links set expires_at=now()-interval '1 minute',verified_at=now()-interval '1 day' where thread_id=thread;
 r:=pg_temp.turn('Pode abastecer a Brisa');
 assert r like '%verificar%' and r not like '%Aurora%',coalesce(r,'null');
 assert (select count(*) from garage_care_jobs where kind='fuel')=1;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated','aal','aal1')::text,true);
 begin
  perform create_work_order(dept,customer,null,'Revisão','Verificar motor','normal',null,vessel);
  raise exception 'Missing MFA accepted';
 exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated','aal','aal2')::text,true);
 perform create_work_order(dept,customer,null,'Revisão','Verificar motor','normal',null,vessel);
 perform create_work_order(dept,customer,null,'Revisão','Verificar motor','normal',null,vessel);
 assert (select count(*) from service_work_events where actor_id=actor and event='created')=1;
 begin
  perform create_work_order(dept,customer,null,'Outro pedido','Verificar motor','normal',null,vessel);
  raise exception 'Changed replay accepted';
 exception when unique_violation then null; end;
end $$;
rollback;
