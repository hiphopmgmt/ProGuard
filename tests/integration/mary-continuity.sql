-- Disposable fixtures for public inquiry resume, reset and semantic claim/finish.
begin;
set local search_path=proguard_private,public;
set local request.jwt.claims='{"role":"service_role"}';

create temporary sequence inbound_order;
create function pg_temp.inbound(msg text, age interval default interval '0',
 who text default 'fixture', account text default '1172289471849809',
 dept_name text default 'Marina', grp text default null) returns uuid language plpgsql as $$
declare mid uuid; stamp timestamptz:=now()-age+nextval('pg_temp.inbound_order')*interval '1 millisecond';
begin
 insert into channel_inbox(channel,provider_event_id,body_sha256,provider_account_id,provider_recipient_id,
  sender_ref,department_id,message_kind,message_text,provider_event_at,received_at,status,group_ref)
 select 'whatsapp',gen_random_uuid()::text,repeat('0',64),account,'1418409091364984',who,id,
  'text',msg,stamp,stamp,
  case when age=interval '0' then 'queued' else 'processed' end,grp
 from departments where name=dept_name returning id into strict mid;
 return mid;
end $$;

do $$
declare dept uuid; tid uuid; mid uuid; answer_text text; job record; today date:=(now() at time zone 'America/Fortaleza')::date;
 plan jsonb:='{"action":"answer","goal":"information","fact":"jetski","question":"none"}';
begin
 select id into strict dept from departments where name='Marina';
 insert into meta_channel_accounts(channel,provider_account_id,provider_recipient_id,department_id,active,outbound_enabled)
 values('whatsapp','1172289471849809','1418409091364984',dept,true,true);
 insert into mary_threads(department_id,channel,account_ref,recipient_ref,sender_ref)
 values(dept,'whatsapp','1172289471849809','1418409091364984','fixture') returning id into tid;

 mid:=pg_temp.inbound('Quanto custa alugar um jet ski amanhã?');
 answer_text:=mary_contextual_turn(mid,tid);
 assert exists(select 1 from mary_contextual_turns where inbox_id=mid and service_subject='jetski'
   and service_date=today+1),coalesce(answer_text,'no rental turn');
 update mary_contextual_turns set event_at=now()-interval '3 hours' where inbox_id=mid;
 mid:=pg_temp.inbound('Por duas horas');
 answer_text:=mary_contextual_turn(mid,tid);
 assert exists(select 1 from mary_contextual_turns where inbox_id=mid and service_subject='jetski'
   and duration_minutes=120 and service_date=today+1 and needs_review),coalesce(answer_text,'lost rental');
 update mary_contextual_turns set event_at=now()-interval '2 days',service_date=today-1 where thread_id=tid;
 update mary_public_kb set answer='Tarifa sintética R$ 123' where topic='jetski';
 mid:=pg_temp.inbound('E o valor?');
 answer_text:=mary_contextual_turn(mid,tid);
 assert answer_text='Tarifa sintética R$ 123',coalesce(answer_text,'missing updated price');
 assert exists(select 1 from mary_contextual_turns where inbox_id=mid and service_date is null);
 update mary_contextual_turns set event_at=now()-interval '30 days' where thread_id=tid;
 answer_text:=mary_contextual_turn(pg_temp.inbound('E o valor?'),tid);
 assert answer_text like 'De qual serviço%',coalesce(answer_text,'expired context');
 perform mary_contextual_turn(pg_temp.inbound('Quanto custa a hospedagem?'),tid);
 answer_text:=mary_contextual_turn(pg_temp.inbound('Mary, começar de novo!'),tid);
 assert answer_text like 'Vamos começar%',coalesce(answer_text,'reset failed');
 answer_text:=mary_contextual_turn(pg_temp.inbound('E o valor?'),tid);
 assert answer_text like 'De qual serviço%',coalesce(answer_text,'reset leaked');
 update channel_inbox set status='processed';

 -- A generic plan must not overwrite a known service in the inbound dispatcher.
 mid:=pg_temp.inbound('Quanto custa a hospedagem?');
 assert public.process_mary_inbound(1)=1;
 assert exists(select 1 from mary_contextual_turns where inbox_id=mid and service_subject='hospedagem_valor');
 update mary_contextual_turns set event_at=now()-interval '2 days' where thread_id=tid;
 update channel_inbox set provider_event_at=now()-interval '2 days' where sender_ref='fixture';
 mid:=pg_temp.inbound('Para amanhã');
 select * into strict job from public.mary_semantic_claim(1);
 assert jsonb_array_length(job.input->'history')=0;
 assert public.mary_semantic_finish(mid,job.lease,'{"action":"clarify","goal":"information","fact":"none","question":"service"}');
 assert public.process_mary_inbound(1)=1;
 assert exists(select 1 from mary_inbound_drafts where inbox_id=mid and reason='contextual_turn'
    and draft like '%hospedagem%amanhã%quantas pessoas%'),'lost lodging context in dispatcher';
 mid:=pg_temp.inbound('Somos quatro pessoas');
 assert public.process_mary_inbound(1)=1;
 assert exists(select 1 from mary_contextual_turns where inbox_id=mid and party=4
   and service_date=today+1 and needs_review and service_subject='hospedagem_valor');
 mid:=pg_temp.inbound('Qual o valor do jet ski?');
 select * into strict job from public.mary_semantic_claim(1);
 perform pg_temp.inbound('Recomeçar');
 assert not public.mary_semantic_finish(mid,job.lease,plan);
 assert exists(select 1 from mary_semantic_jobs where inbox_id=mid and error_code='blocked');
 assert not exists(select 1 from public.mary_semantic_claim(1));
 update channel_inbox set status='processed';
 -- A reset is a hard history boundary. Other senders, accounts, groups and departments stay isolated.
 perform pg_temp.inbound('Novo assunto',interval '0','planner');
 perform pg_temp.inbound('Anterior',interval '1 hour','planner');
 update channel_inbox set status='processed' where sender_ref='planner';
 perform pg_temp.inbound('Jet ski',interval '0','planner');
 update channel_inbox set status='processed' where sender_ref='planner';
 perform pg_temp.inbound('Outro cliente',interval '0','other');
 perform pg_temp.inbound('Outra conta',interval '0','planner','other-account');
 perform pg_temp.inbound('Outro departamento',interval '0','planner','1172289471849809','Eventos');
 perform pg_temp.inbound('Grupo',interval '0','planner','1172289471849809','Marina','123456');
 update channel_inbox set status='processed';
 mid:=pg_temp.inbound('Quanto custa?',interval '0','planner');
 select * into strict job from public.mary_semantic_claim(2);
 assert job.inbox_id=mid and jsonb_array_length(job.input->'history')=1 and job.input#>>'{history,0,message}'='Jet ski',job.input->>'history';
 assert not public.mary_semantic_finish(mid,gen_random_uuid(),plan);
 update mary_public_kb set answer='Tarifa sintética R$ 456' where topic='jetski';
 assert not public.mary_semantic_finish(mid,job.lease,plan);
 assert exists(select 1 from mary_semantic_jobs where inbox_id=mid and state='failed' and fact_hash is null);
 update channel_inbox set status='processed';
 mid:=pg_temp.inbound('Quanto custa o jet ski?');
 select * into strict job from public.mary_semantic_claim(1);
 update channel_inbox set sender_ref='other' where id=mid;
 assert not public.mary_semantic_finish(mid,job.lease,plan);
 assert exists(select 1 from mary_semantic_jobs where inbox_id=mid and state='failed');
 update channel_inbox set status='processed';
 mid:=pg_temp.inbound('Quanto custa o jet ski?');
 select * into strict job from public.mary_semantic_claim(1);
 update mary_semantic_jobs set started_at=now()-interval '26 seconds' where inbox_id=mid;
 assert not public.mary_semantic_finish(mid,job.lease,plan);
 perform public.mary_semantic_claim(1);
 assert exists(select 1 from mary_semantic_jobs where inbox_id=mid and error_code='timeout');
 update channel_inbox set status='processed';
 mid:=pg_temp.inbound('Quanto custa o jet ski?');
 select * into strict job from public.mary_semantic_claim(1);
 assert public.mary_semantic_finish(mid,job.lease,plan);
 assert not public.mary_semantic_finish(mid,job.lease,plan);
 assert mary_semantic_render(mid,tid)='Tarifa sintética R$ 456';
 update mary_public_kb set enabled=false where topic='jetski';
 assert mary_semantic_render(mid,tid) is null;
end $$;
rollback;
