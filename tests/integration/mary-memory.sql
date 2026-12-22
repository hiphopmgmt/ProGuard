-- All data stays inside this disposable transaction. No channel worker runs.
begin;
set local search_path=proguard_private,public;
set local request.jwt.claims='{}';
create function pg_temp.staff(actor uuid) returns void language plpgsql as $$
begin
 perform set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated','aal','aal2')::text,true);
end $$;
create function pg_temp.greet(tid uuid,msg text,age interval) returns uuid language plpgsql as $$
declare mid uuid;
begin
 perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 insert into channel_inbox(channel,provider_event_id,body_sha256,provider_account_id,provider_recipient_id,
  sender_ref,department_id,message_kind,message_text,provider_event_at,received_at)
 select channel,gen_random_uuid()::text,repeat('0',64),account_ref,recipient_ref,sender_ref,department_id,
   'text',msg,now()-age,now()-age from mary_threads where id=tid returning id into strict mid;
 assert public.process_mary_inbound(1)=1;
 return mid;
end $$;
do $$
declare
 dept uuid; other_dept uuid; manager uuid:=gen_random_uuid(); operator_id uuid:=gen_random_uuid();
 customer uuid; neighbor uuid; outsider uuid; tid uuid; second_thread uuid; unrelated uuid; mid uuid; outbound uuid;
 reply text; profile jsonb;
begin
 select id into strict dept from departments where name='Marina';
 select id into strict other_dept from departments where name='Eventos';
 insert into auth.users(id) values(manager),(operator_id);
 insert into memberships(user_id,role,department_id) values(manager,'manager',dept),(operator_id,'operator',dept);
 insert into customers(name,department_id) values('Synthetic guest',dept) returning id into customer;
 insert into customers(name,department_id) values('Other marina guest',dept) returning id into neighbor;
 insert into customers(name,department_id) values('Unrelated guest',other_dept) returning id into outsider;
 insert into meta_channel_accounts(channel,provider_account_id,provider_recipient_id,department_id,active,outbound_enabled)
 values('whatsapp','1172289471849809','1418409091364984',dept,true,true);
 update mary_public_kb_control set enabled_at=now()-interval '1 day';
 insert into mary_threads(department_id,channel,account_ref,recipient_ref,sender_ref)
 select dept,'whatsapp','1172289471849809','1418409091364984',sender
 from unnest(array['synthetic-one','synthetic-two','synthetic-other']) sender;
 select id into strict tid from mary_threads where sender_ref='synthetic-one';
 select id into strict second_thread from mary_threads where sender_ref='synthetic-two';
 select id into strict unrelated from mary_threads where sender_ref='synthetic-other';

 perform pg_temp.staff(operator_id);
 perform public.mary_link_customer(unrelated,neighbor,'propose','fixture');
 perform public.mary_link_customer(tid,customer,'propose','fixture');
 perform public.mary_link_customer(second_thread,customer,'propose','fixture');
 perform public.mary_memory_write(customer,'treatment','formal','fixture',90);
 perform public.mary_memory_write(customer,'format','text','fixture',90);
 perform public.mary_memory_write(customer,'language','pt-BR','fixture',90);
 perform public.mary_memory_write(customer,'interest','PRIVATE-FIXTURE','fixture',90);
 begin
  perform public.mary_consent_write(customer,'whatsapp','personalization','granted','fixture','v1','signed_record',30);
  raise exception 'operator granted consent';
 exception when insufficient_privilege then null;end;
 perform pg_temp.staff(manager);
 begin
  perform public.mary_memory_write(outsider,'treatment','formal','fixture',90);
  raise exception 'cross-department write';
 exception when insufficient_privilege then null;end;
 begin
  perform public.mary_customer_360(outsider);
  raise exception 'cross-department read';
 exception when insufficient_privilege then null;end;
 perform public.mary_link_customer(unrelated,neighbor,'verify','review');
 perform public.mary_link_customer(tid,customer,'verify','review');
 perform public.mary_link_customer(second_thread,customer,'verify','review');
 -- Move fixtures back in time, leaving all real approval checks in place.
 update mary_customer_links set verified_at=now()-interval '40 days';
 update mary_customer_preferences set confirmed_at=now()-interval '40 days';
 perform public.mary_consent_write(customer,'instagram','personalization','granted','fixture','v1','signed_record',90);
 assert mary_personalization(tid) is null;
 perform public.mary_consent_write(customer,'whatsapp','personalization','granted','fixture','v1','signed_record',90);
 update mary_customer_consents set recorded_at=now()-interval '35 days' where customer_id=customer;
 assert mary_personalization(tid)='{"language":"pt-BR","format":"text","treatment":"formal"}'::jsonb;
 assert mary_personalization(second_thread)=mary_personalization(tid);
 assert mary_personalization(unrelated) is null;
 perform public.mary_consent_write(neighbor,'whatsapp','personalization','granted','fixture','v1','signed_record',30);
 perform public.mary_memory_write(neighbor,'treatment','neutral','fixture',30);
 assert mary_personalization(unrelated)='{"treatment":"neutral"}'::jsonb;
 assert mary_personalization(tid)->>'treatment'='formal';
 assert mary_whatsapp_treatment(tid,now()-interval '36 days') is null;
 profile:=public.mary_customer_360(customer);
 assert profile#>>'{channels,0,mary_treatment}'='formal';
 mid:=pg_temp.greet(tid,'Oi',interval '5 minutes');
 select answer into strict reply from mary_public_candidate(mid);
 assert reply like 'Olá. Sou a Mary%' and reply not like '%PRIVATE-FIXTURE%',reply;
 assert mary_plan_input((select i from channel_inbox i where id=mid))::text not like '%PRIVATE-FIXTURE%';
 assert public.queue_mary_auto_faq(1)=1;
 select id into strict outbound from meta_outbound where inbox_id=mid;
 assert mary_public_outbound_eligible(outbound);
 perform pg_temp.staff(manager);
 perform public.mary_consent_write(customer,'whatsapp','personalization','revoked','fixture','v1','customer_request',null);
 assert not mary_public_outbound_eligible(outbound);
 perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 assert public.claim_meta_outbound('whatsapp','1172289471849809','1418409091364984') is null;
 assert exists(select 1 from meta_outbound where id=outbound and status='cancelled' and error_code='eligibility_changed');
 assert exists(select 1 from meta_send_audit where outbound_id=outbound and operation='eligibility_changed');
 perform pg_temp.staff(manager);
 assert mary_personalization(tid) is null and mary_personalization(second_thread) is null;
 perform public.mary_consent_write(customer,'whatsapp','personalization','granted','fixture','v1','customer_request',90);
 assert not mary_public_outbound_eligible(outbound);
 perform public.mary_memory_write(customer,'treatment','informal','correction',30);
 update mary_customer_consents set recorded_at=now()-interval '4 minutes' where customer_id=customer;
 update mary_customer_preferences set confirmed_at=now()-interval '4 minutes' where customer_id=customer and field='treatment';
 mid:=pg_temp.greet(second_thread,'Obrigado',interval '3 minutes');
 select answer into strict reply from mary_public_candidate(mid);
 assert reply='Imagina! Até a próxima.',reply;
 assert mary_greeting(second_thread,now(),'Começar de novo','reset')='reset';
 assert mary_greeting(second_thread,now(),'Pode abastecer','order')='order';
 update mary_customer_consents set expires_at=now()-interval '1 minute' where customer_id=customer and channel='whatsapp';
 assert mary_personalization(second_thread) is null;
 update mary_customer_consents set expires_at=now()+interval '1 day' where customer_id=customer and channel='whatsapp';
 update mary_customer_preferences set expires_at=now()-interval '1 minute' where customer_id=customer and field='treatment';
 assert mary_whatsapp_treatment(tid,now()) is null;
 perform pg_temp.staff(manager);
 perform public.mary_memory_write(customer,'treatment',null,'removal',null);
 assert not exists(select 1 from mary_customer_preferences where customer_id=customer and field='treatment');
 assert exists(select 1 from mary_memory_events where customer_id=customer and operation='preference_removed');
 perform public.mary_link_customer(second_thread,null,'shared','shared fixture');
 assert mary_personalization(second_thread) is null;
 assert mary_personalization(tid)->>'format'='text';
 select answer into strict reply from mary_public_candidate(mid);
 assert reply not like 'Imagina!%',reply;
 mid:=pg_temp.greet(tid,'Olá',interval '1 minute');
 assert exists(select 1 from mary_public_candidate(mid));
 perform pg_temp.staff(manager);
 perform public.mary_privacy_request(customer,'deletion','fixture');
 assert mary_personalization(tid) is null;
 assert not exists(select 1 from mary_public_candidate(mid));
 assert mary_personalization(unrelated)='{"treatment":"neutral"}'::jsonb;
 update mary_customer_links set expires_at=now()-interval '1 day' where thread_id=unrelated;
 assert mary_personalization(unrelated) is null;
 begin
  perform public.mary_memory_write(customer,'treatment','formal','fixture',30);
  raise exception 'memory accepted under privacy hold';
 exception when insufficient_privilege then null;end;
end $$;
rollback;
