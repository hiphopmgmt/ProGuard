-- Disposable test of the actual inbox, candidate, queue and dispatch guards.
begin;
set local search_path=proguard_private,public;
set local request.jwt.claims='{"role":"service_role"}';
create temporary sequence crm_order;
create function pg_temp.crm_message(tid uuid, msg text) returns uuid language plpgsql as $$
declare mid uuid; stamp timestamptz:=now()-interval '2 minutes'+nextval('pg_temp.crm_order')*interval '1 second';
begin
 insert into channel_inbox(channel,provider_event_id,body_sha256,provider_account_id,provider_recipient_id,
  sender_ref,department_id,message_kind,message_text,provider_event_at,received_at)
 select channel,gen_random_uuid()::text,repeat('0',64),account_ref,recipient_ref,sender_ref,department_id,
   'text',msg,stamp,stamp from mary_threads where id=tid returning id into strict mid;
 return mid;
end $$;
create function pg_temp.crm_ask(tid uuid,msg text) returns text language plpgsql as $$
declare mid uuid:=pg_temp.crm_message(tid,msg); body text;
begin
 assert not exists(select 1 from public.mary_semantic_claim(1)),msg;
 assert public.process_mary_inbound(1)=1,msg;
 select answer into strict body from mary_public_candidate(mid);
 assert body is not null and body not like '%PRIVATE%',msg;
 return body;
end $$;
do $$
declare dept uuid; other_dept uuid; alice uuid; beth uuid; tid uuid; alt uuid;
 actor uuid:=gen_random_uuid(); boat uuid; offer uuid; resource uuid; price uuid; service uuid;
 mid uuid; oid uuid; reply text; original uuid;
begin
 select id into strict dept from departments where name='Marina';
 select id into strict other_dept from departments where name='Eventos';
 insert into auth.users(id) values(actor);
 insert into customers(name,department_id) values('Same Name',dept) returning id into alice;
 insert into customers(name,department_id) values('Same Name',dept) returning id into beth;
 insert into meta_channel_accounts(channel,provider_account_id,provider_recipient_id,department_id,active,outbound_enabled)
 values('whatsapp','1172289471849809','1418409091364984',dept,true,true);
 update mary_public_kb_control set enabled_at=now()-interval '1 day';
 insert into mary_threads(department_id,channel,account_ref,recipient_ref,sender_ref)
 values(dept,'whatsapp','1172289471849809','1418409091364984','fixture-a') returning id into tid;
 insert into mary_threads(department_id,channel,account_ref,recipient_ref,sender_ref)
 values(dept,'whatsapp','1172289471849809','1418409091364984','fixture-b') returning id into alt;
 insert into mary_customer_links(thread_id,customer_id,state,evidence_ref,proposed_by,reviewed_by,verified_at,expires_at)
 values(tid,alice,'verified','fixture',gen_random_uuid(),actor,now()-interval '3 days',now()+interval '30 days') returning id into original;
 insert into nautical_vessels(department_id,department_ids,owner_id,name,registration,fuel_percent)
 values(dept,array[dept],alice,'Aurora','TEST1234',10) returning id into boat;
 insert into nautical_vessels(department_id,department_ids,owner_id,name,registration)
 values(dept,array[dept],beth,'PRIVATE','OTHER4321');
 insert into crm_activities(customer_id,department_id,kind,channel,occurred_at,note,created_by,request_key)
 values(alice,dept,'visit','in_person',now()-interval '5 days','PRIVATE',actor,gen_random_uuid()),
       (beth,dept,'contact','phone',now()-interval '1 day','PRIVATE',actor,gen_random_uuid()),
       (alice,other_dept,'contact','phone',now()-interval '1 day','PRIVATE',actor,gen_random_uuid());
 insert into bookings(customer_id,department_id,kind,status,service_start,service_end)
 values(alice,dept,'pousada','CONFIRMED',now()+interval '2 days',now()+interval '3 days'),
       (alice,dept,'evento','CANCELLED',now()+interval '2 days',now()+interval '3 days'),
       (beth,dept,'jetski','CONFIRMED',now()+interval '2 days',now()+interval '3 days'),
       (alice,dept,'restaurante','COMPLETED',now()-interval '2 days',now()-interval '1 day');
 insert into services(department_id,code,name,kind,pricing_unit) values(dept,'CRM_TEST','Synthetic','pousada','night') returning id into service;
 insert into service_prices(service_id,amount_minor,valid_from) values(service,1000,now()-interval '1 day') returning id into price;
 insert into booking_resources(department_id,name,kind) values(dept,'Fixture','pousada') returning id into resource;
 insert into mary_sales_quotes(department_id,customer_id,service_id,resource_id,thread_id,price_id,policy_version,
  service_start,service_end,party_size,total_minor,required_minor,terms_reference,created_by,request_key,expires_at)
 values(dept,alice,service,resource,tid,price,1,now()+interval '2 days',now()+interval '3 days',1,1000,500,'PRIVATE',actor,gen_random_uuid(),now()+interval '2 hours')
 returning id into offer;
 insert into garage_care_jobs(batch_id,vessel_id,department_id,kind,title,note,scheduled_for,created_by)
 values(gen_random_uuid(),boat,dept,'washing','PRIVATE','PRIVATE',now(),actor);
 reply:=pg_temp.crm_ask(tid,'Mary, quais são minhas embarcações?');
 assert reply like '%Aurora%' and reply like '%1234%',reply;
 reply:=pg_temp.crm_ask(tid,'Meu histórico de atendimentos');
 assert reply like '%Visita%' and reply like '%Reserva concluída%' and reply not like '%Atendimento%',reply;
 reply:=pg_temp.crm_ask(tid,'Meu histórico de reservas');
 assert reply like '%Reserva concluída%' and reply not like '%Visita%',reply;
 reply:=pg_temp.crm_ask(tid,'Minhas próximas reservas');
 assert reply like '%Pousada%' and reply not like '%Evento%' and reply not like '%Jet ski%',reply;
 mid:=pg_temp.crm_message(tid,'Solicitação anterior');
 update channel_inbox set status='processed' where id=mid;
 insert into mary_handoff_cases(inbox_id,thread_id,department_id,intent,priority) values(mid,tid,dept,'customer_support','attention');
 reply:=pg_temp.crm_ask(tid,'Tenho algum pedido pendente?');
 assert reply like '%Atendimento aguardando a equipe%',reply;
 reply:=pg_temp.crm_ask(tid,'Meus pedidos pendentes');
 assert reply like '%Lavagem%',reply;
 reply:=pg_temp.crm_ask(tid,'Como estão minhas negociações?');
 assert reply like '%válida até%' and reply not like '%1000%',reply;
 assert public.queue_mary_auto_faq(1)=1;
 select id into strict oid from meta_outbound where body=reply;
 assert mary_public_outbound_eligible(oid);
 update mary_sales_quotes set status='withdrawn' where id=offer;
 assert not mary_public_outbound_eligible(oid);
 reply:=pg_temp.crm_ask(tid,'Minhas propostas');
 assert reply like 'Não encontrei%',reply;
 reply:=pg_temp.crm_ask(alt,'Minhas embarcações');
 assert reply like 'Não consegui confirmar%',reply;
 insert into mary_customer_links(thread_id,state,evidence_ref,proposed_by) values(alt,'shared','fixture',actor);
 reply:=pg_temp.crm_ask(alt,'Tenho alguma reserva?');
 assert reply like 'Não consegui confirmar%',reply;
 mid:=pg_temp.crm_message(tid,'Minhas embarcações');
 assert mary_crm_link(mid,alt) is null;
 update channel_inbox set group_ref='123456' where id=mid;
 assert mary_contextual_turn(mid,tid) is null and mary_crm_link(mid,tid) is null;
 update channel_inbox set group_ref=null,provider_event_at=now()-interval '4 days' where id=mid;
 assert mary_crm_link(mid,tid) is null;
 update channel_inbox set status='processed' where id=mid;
 reply:=pg_temp.crm_ask(tid,'Me mostre minhas embarcações');
 perform public.queue_mary_auto_faq(10);
 select id into strict oid from meta_outbound where body=reply and thread_id=tid;
 assert mary_public_outbound_eligible(oid);
 update mary_customer_links set state='revoked',closed_at=now() where id=original;
 assert not mary_public_outbound_eligible(oid);
 insert into mary_customer_links(thread_id,customer_id,state,evidence_ref,proposed_by,reviewed_by,verified_at,expires_at)
 values(tid,beth,'verified','fixture',gen_random_uuid(),actor,now()-interval '10 minutes',now()+interval '1 day');
 assert not mary_public_outbound_eligible(oid);
 perform public.claim_meta_outbound('whatsapp','1172289471849809','1418409091364984');
 perform public.claim_meta_outbound('whatsapp','1172289471849809','1418409091364984');
 assert exists(select 1 from meta_outbound where id=oid and status='cancelled');
 update nautical_vessels set fuel_percent=10 where owner_id=beth;
 mid:=pg_temp.crm_message(tid,'Precisa abastecer?');
 reply:=mary_contextual_turn(mid,tid);
 assert reply like '%Quer que eu peça%',reply;
 update channel_inbox set status='processed' where id=mid;
 update mary_customer_links set state='revoked',closed_at=now() where thread_id=tid and state='verified';
 insert into mary_customer_links(thread_id,customer_id,state,evidence_ref,proposed_by,reviewed_by,verified_at,expires_at)
 values(tid,alice,'verified','fixture',gen_random_uuid(),actor,now()-interval '5 minutes',now()+interval '1 day');
 mid:=pg_temp.crm_message(tid,'Sim');
 reply:=mary_contextual_turn(mid,tid);
 assert reply like '%vínculo mudou%',reply;
 assert not exists(select 1 from garage_care_jobs where kind='fuel');
 assert mary_plan_input((select i from channel_inbox i where id=mid))->'history'='[]'::jsonb;
 update mary_customer_links set expires_at=now()-interval '1 minute' where thread_id=tid and state='verified';
 assert mary_crm_link(mid,tid) is null;
 perform set_config('request.jwt.claims','{"role":"authenticated"}',true);
 begin
  perform mary_contextual_turn(mid,tid);
  raise exception 'non-worker accepted';
 exception when insufficient_privilege then null;end;
 assert not has_function_privilege('authenticated','proguard_private.mary_crm_summary(uuid,uuid,text)','execute');
 assert not has_function_privilege('service_role','proguard_private.mary_service_turn_v3(uuid,uuid)','execute');
end $$;
rollback;
