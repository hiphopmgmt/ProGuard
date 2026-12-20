-- Synthetic fixtures only. Run with ON_ERROR_STOP against an isolated migrated database.
begin;
set local request.jwt.claims='{"role":"service_role"}';
insert into auth.users(id,email,email_confirmed_at) values
 ('00000000-0022-4000-8000-000000000001','mary-admin@example.invalid',now()),
 ('00000000-0022-4000-8000-000000000002','mary-verifier@example.invalid',now());
insert into public.memberships(user_id,role) values
 ('00000000-0022-4000-8000-000000000001','admin'),
 ('00000000-0022-4000-8000-000000000002','admin');
insert into proguard_private.mary_admin_whatsapp(user_id,phone_digits,evidence,registered_by)
 values ('00000000-0022-4000-8000-000000000001','5584999990000','Test only','00000000-0022-4000-8000-000000000002');
insert into proguard_private.meta_channel_accounts(channel,provider_account_id,provider_recipient_id,department_id,active,outbound_enabled)
 select 'whatsapp','1172289471849809','1418409091364984',id,true,true from public.departments where name='Marina'
 on conflict(channel,provider_account_id,provider_recipient_id) do update set active=true,outbound_enabled=true;
insert into proguard_private.mary_threads(id,channel,account_ref,recipient_ref,sender_ref,department_id)
 select '00000000-0022-4000-8000-000000000003',channel,provider_account_id,provider_recipient_id,'558499990000',department_id
 from proguard_private.meta_channel_accounts where provider_recipient_id='1418409091364984';
insert into public.customers(id,department_id,name)
 select '00000000-0022-4000-8000-000000000004',id,'Test owner' from public.departments where name='Garagem Náutica';
insert into proguard_private.nautical_vessels(department_id,department_ids,owner_id,name,registration)
 select department_id,array[department_id],id,v.name,v.reg from public.customers
 cross join (values ('Mar Azul','QA-901'),('Brisa','QA-902'),('Brisa','QA-903')) v(name,reg)
 where id='00000000-0022-4000-8000-000000000004';

create function pg_temp.say(msg text, expected text, key uuid default gen_random_uuid()) returns void
language plpgsql as $$
declare tid uuid:='00000000-0022-4000-8000-000000000003'; answer text;
begin
 insert into proguard_private.channel_inbox(id,channel,provider_event_id,body_sha256,provider_account_id,provider_recipient_id,
 department_id,sender_ref,message_kind,message_text,provider_event_at)
 select key,channel,key::text,repeat('a',64),account_ref,recipient_ref,department_id,sender_ref,'text',msg,now()
 from proguard_private.mary_threads where id=tid on conflict(id) do nothing;
 answer:=proguard_private.mary_staff_whatsapp_action(key,tid);
 if (expected is null)<>(answer is null) or answer not ilike expected then
   raise exception 'For %, expected %, got %',msg,expected,answer;
 end if;
end $$;
select pg_temp.say('Solicitar descida',null);
select pg_temp.say('/adm','%Modo Administrador %ATIVADO%');
select pg_temp.say('Solicitar descida','%nome%registro%');
select pg_temp.say('Solicitar descida','%nome%registro%');
select pg_temp.say('Brisa','%mais de uma%');
select pg_temp.say('QA-999','%Não encontrei%');
select pg_temp.say('QA-902','%Brisa (QA-902)%sim%');
select pg_temp.say('cancela','%Nada foi alterado%');
select pg_temp.say('Mary, pode solicitar a descida da embarcação Mar Azul?','%Mar Azul (QA-901)%sim%');
do $$begin
 if exists(select from proguard_private.nautical_cycles) then raise exception 'premature write';end if;
end $$;
select pg_temp.say('sim','Solicitação de descida registrada%','00000000-0022-4000-8000-000000000009');
select pg_temp.say('sim','Solicitação de descida registrada%','00000000-0022-4000-8000-000000000009');
select pg_temp.say('Quero descer o Mar Azul','%operação aberta%Solicitada%');
select pg_temp.say('status da embarcação Mar Azul','%Solicitada%');
select pg_temp.say('embarcações','%Solicitações: 1%');
select pg_temp.say('iniciar subida','%nome%registro%');
select pg_temp.say('Mar Azul','%não permite%');
select pg_temp.say('iniciar descida do Mar Azul','%descreva%');
select pg_temp.say('sim','%descreva%');
select pg_temp.say('Equipe iniciou a preparação','%Evidência%');
select pg_temp.say('confirmo','Evento registrado%');
do $$begin
 if (select count(*) from proguard_private.nautical_cycles)<>1
 or (select stage from proguard_private.nautical_cycles) is distinct from 'preparing'
 or (select count(*) from proguard_private.nautical_events where source='whatsapp'
 and actor_id='00000000-0022-4000-8000-000000000001' and operation in ('request','advance'))<>2
 then raise exception 'wrong cycle or audit';end if;
end $$;
-- Reset the test rate window between scenarios.
update proguard_private.mary_staff_whatsapp_receipts set created_at=now()-interval '2 hours';
select pg_temp.say('Nova solicitação náutica | QA-903','%sim%');
update proguard_private.nautical_vessels set version=version+1 where registration='QA-903';
select pg_temp.say('sim','%mudaram%');
select pg_temp.say('descida QA902','%sim%');
select pg_temp.say('/sair','%encerrado%');
select pg_temp.say('sim',null);
select pg_temp.say('/adm','%Modo Administrador %ATIVADO%');
select pg_temp.say('sim','%ajuda%');
select pg_temp.say('solicitar descida QA-902','%sim%');
select pg_temp.say('pagamento via pix','%não faço%');
select pg_temp.say('sim','%ajuda%');
select pg_temp.say('criar tarefa | Marina | revisar o cais','%revisar o cais%');
select pg_temp.say('sim','%Registrei a tarefa%');
select pg_temp.say('pendências da Marina','%1 tarefa%');
select pg_temp.say('status da Marina','%1 tarefa%');
select pg_temp.say('solicitar subida','%subida já começou%');
select pg_temp.say('ajuda','%giro do motor%');
select pg_temp.say('solicitar descida QA-902','%sim%');
update proguard_private.mary_staff_dialogs set updated_at=now()-interval '31 minutes';
select pg_temp.say('sim','%ajuda%');
select pg_temp.say('solicitar descida QA-902','%sim%');
select pg_temp.say('cancela','%Nada foi alterado%');
-- Run the real worker and its approved reply selection, without enqueueing any send.
update proguard_private.channel_inbox set status='review_required' where sender_ref='558499990000';
update proguard_private.mary_staff_whatsapp_receipts set created_at=now()-interval '2 hours';
create function pg_temp.turn(msg text, expected text) returns void language plpgsql as $$
declare key uuid:=gen_random_uuid(); answer_text text;
begin
 insert into proguard_private.channel_inbox(id,channel,provider_event_id,body_sha256,provider_account_id,provider_recipient_id,
 department_id,sender_ref,message_kind,message_text,provider_event_at,received_at)
 select key,channel,key::text,repeat('a',64),account_ref,recipient_ref,department_id,sender_ref,'text',msg,now(),clock_timestamp()
 from proguard_private.mary_threads where id='00000000-0022-4000-8000-000000000003';
 perform proguard_private.process_mary_inbound(1);
 select answer into answer_text from proguard_private.mary_public_candidate(key) where topic='verified_staff_command';
 if answer_text is null or answer_text not ilike expected then
  raise exception 'Worker: for %, expected %, got %',msg,expected,answer_text;
 end if;
end $$;
select pg_temp.turn('Solicitar descida','%nome%registro%');
select pg_temp.turn('Embarcação QA-903','%Brisa%sim%');
select pg_temp.turn('sim','Solicitação de descida registrada%');
select pg_temp.turn('iniciar preparação QA-903','%descreva%');
select pg_temp.turn('Equipe iniciou o preparo','%Evidência%');
select pg_temp.turn('sim','Evento registrado%');
select pg_temp.turn('marcar pronta QA-903','%descreva%');
select pg_temp.turn('Inspeção concluída','%Evidência%');
select pg_temp.turn('sim','Evento registrado%');
select pg_temp.turn('marcar navegando QA-903','%responsável%');
select pg_temp.turn('Teste Piloto','%pessoas%');
select pg_temp.turn('999','%lotação%');
select pg_temp.turn('3','%destino%');
select pg_temp.turn('Cais de teste','%descreva%');
select pg_temp.turn('Saída observada','%Evidência%Teste Piloto%3%Cais de teste%');
update proguard_private.mary_staff_whatsapp_receipts set created_at=now()-interval '2 hours';
select pg_temp.turn('sim','Evento registrado%');
select pg_temp.turn('iniciar subida QA-903','%descreva%');
select pg_temp.turn('Equipe iniciou subida','%Evidência%');
select pg_temp.turn('sim','Evento registrado%');
select pg_temp.turn('marcar retornada QA-903','%descreva%');
select pg_temp.turn('Embarcação guardada','%Evidência%');
select pg_temp.turn('sim','Evento registrado%');
select pg_temp.say('solicitar descida QA-902','%sim%');
select pg_temp.say('cancela','%Nada foi alterado%');
update proguard_private.channel_inbox set status='review_required' where sender_ref='558499990000';
select pg_temp.turn('Registrar giro do motor QA-903','%descreva%');
select pg_temp.turn('Motor testado no cais','%Evidência%');
select pg_temp.turn('sim','Evento registrado%');
select pg_temp.turn('embarcação | QA-903','%Sem operação aberta%');
select pg_temp.turn('solicitar descida QA-902','%sim%');
update proguard_private.mary_admin_whatsapp set active=false;
select pg_temp.say('sim',null);
do $$begin
 if not exists(select from proguard_private.nautical_cycles c join proguard_private.nautical_vessels v on v.id=c.vessel_id
    where v.registration='QA-903' and c.stage='returned' and c.occupancy=3 and c.responsible='Teste Piloto'
    and c.destination='Cais de teste' and v.last_engine_turn is not null) then raise exception 'trip or engine event missing';end if;
 if (select count(*) from proguard_private.nautical_cycles)<>2 then raise exception 'unexpected extra cycle';end if;
end $$;
rollback;
