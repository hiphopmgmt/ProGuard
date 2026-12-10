create or replace function proguard_private.mary_public_question_normalize(p_text text) returns text language sql immutable set search_path to '' as $norm$ select regexp_replace(regexp_replace(regexp_replace(translate(lower(trim(coalesce(p_text,''))), 'áàâãäéèêëíìîïóòôõöúùûüç','aaaaaeeeeiiiiooooouuuuc'),'[[:space:]]+',' ','g'),'[?.! ]+$',''),'^(oi|ola|bom dia|boa tarde|boa noite)[,!. ]+','') $norm$;

create or replace function proguard_private.mary_public_pilot_match(p_title text,p_answer text,p_question text) returns boolean language sql immutable set search_path to '' as $match$
select exists(select 1 from (values ('O que tem na Marina ProGuard?','197d4469412a48f1ccad3888cfeaea269e6c6126d89d488cf74fcb08827c122a',array['o que tem na marina','quais os servicos da marina','me fale sobre a marina','quero conhecer a marina']::text[]),
('Qual é o contato da Marina ProGuard?','6c4a7faa1dbeaf21489a0061335378b849d23b76306c8dd33b2a589d8bf7c08a',array['qual o contato da marina','qual o telefone da marina','qual o whatsapp da marina','como falar com a marina']::text[]),
('Onde fica a Marina ProGuard?','f8ffb88c20001508507e548b43fcdb2cb3c0e193552bd3d16f4cfe3952961775',array['onde fica a marina','qual o endereco da marina','qual a localizacao da marina','como chegar na marina','localizacao','endereco']::text[]),
('Qual é o horário da Marina ProGuard?','d289c638b48929663607661ff366c17bcd0f55a176533aa3ca1599a5a8a1f6cb',array['qual o horario da marina','qual o horario de funcionamento da marina','horario de funcionamento','que horas abre a marina','que horas fecha a marina','quais os horarios da marina']::text[]),
('Quais são as opções de passeio de barco?','72294a6d7ae8eb06c5a47ace4da9ac65c44dbf0d75d7edaa04516982e910034f',array['quais os passeios de barco','quais lanchas voces tem','quais embarcacoes voces tem','quais barcos voces tem','opcoes de passeio de barco']::text[]),
('A Marina ProGuard vende lanchas e jet skis?','6ee2b86beb1beae94b0172a52b6b9c2dccfd7af78ec7c68888e7566c418859d1',array['voces vendem lanchas','voces vendem jet skis','voces vendem jetski','venda de embarcacoes']::text[]),
('A Marina ProGuard recebe eventos e confraternizações?','751b0dd042da63cb767caaeda5323beac063f41ec2ef6e339b8895757fd95d98',array['voces fazem eventos','voces fazem confraternizacoes','a marina recebe eventos','a marina faz eventos']::text[]),
('A Marina oferece guarderia náutica?','a7a6570120b114d9508f899d71fb19318719d6c72aa98b2c2319ab824cfeabd7',array['voces tem guarderia nautica','voces tem garagem nautica','a marina tem garagem nautica','guarderia nautica']::text[]),
('Como é a hospedagem da Marina ProGuard?','b6aab4fd3168b152ed9fecd6363668cdb1844df960cdb58321d36f8d7c9ede5f',array['como e a hospedagem da marina','como e a pousada','voces tem pousada','voces tem hospedagem']::text[]),
('Como entro em contato com o restaurante Laté 28?','fa7aa52b6df1e153953eee7cf83cf41a1cda3031cd4f31e902b5059ff0ad514d',array['qual o contato do restaurante','qual o whatsapp do late 28','qual o telefone do late 28','como falar com o restaurante']::text[])) v(title,hash,aliases) where v.title=p_title and v.hash=encode(sha256(convert_to(p_answer,'UTF8')),'hex') and (p_question is null or (char_length(trim(p_question)) between 3 and 160 and (proguard_private.mary_public_question_normalize(p_question)=proguard_private.mary_public_question_normalize(v.title) or proguard_private.mary_public_question_normalize(p_question)=any(v.aliases))))) $match$;

create or replace function proguard_private.mary_channel_faq(p_account uuid,p_question text) returns table(id uuid,answer text) language sql stable set search_path to '' as $match$
with matches as (
select k.id,k.answer from proguard_private.meta_channel_accounts a join proguard_private.mary_auto_faq_policy p on p.account_id=a.setup_id and p.enabled and p.expires_at>now() join public.mary_knowledge k on k.id=p.knowledge_id and k.status='published' and k.audience='external_review' and char_length(trim(k.answer)) between 1 and 1000 and p.answer_hash=encode(sha256(convert_to(k.answer,'UTF8')),'hex')
where a.setup_id=p_account and a.active and p_question is not null and ((k.department_id=a.department_id and exists(select 1 from proguard_private.mary_external_faq(a.department_id,p_question) f where f.id=k.id and f.answer=k.answer)) or (a.channel='whatsapp' and a.provider_account_id='1172289471849809' and a.provider_recipient_id='1418409091364984' and proguard_private.mary_public_pilot_match(k.title,k.answer,p_question))))
select m.id,m.answer from matches m where (select count(*) from matches)=1 $match$;

revoke all on function proguard_private.mary_public_question_normalize(text) from public,anon,authenticated; grant execute on function proguard_private.mary_public_question_normalize(text) to service_role;
revoke all on function proguard_private.mary_public_pilot_match(text,text,text) from public,anon,authenticated; grant execute on function proguard_private.mary_public_pilot_match(text,text,text) to service_role;
revoke all on function proguard_private.mary_channel_faq(uuid,text) from public,anon,authenticated; grant execute on function proguard_private.mary_channel_faq(uuid,text) to service_role;

CREATE OR REPLACE FUNCTION proguard_private.admin_set_mary_auto_faq(p_account uuid, p_knowledge uuid, p_enabled boolean, p_evidence text, p_days integer)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ 
declare a proguard_private.meta_channel_accounts%rowtype;k public.mary_knowledge%rowtype;
begin
 if not proguard_private.ops_is_admin() then raise exception 'Admin MFA required' using errcode='42501';end if;
 select * into a from proguard_private.meta_channel_accounts where setup_id=p_account;
 if not found then raise exception 'Unknown account' using errcode='22023';end if;
 select * into k from public.mary_knowledge k where k.id=p_knowledge and (k.department_id=a.department_id or (a.channel='whatsapp' and a.provider_account_id='1172289471849809' and a.provider_recipient_id='1418409091364984' and proguard_private.mary_public_pilot_match(k.title,k.answer,null)) or (p_enabled=false and exists(select 1 from proguard_private.mary_auto_faq_policy p where p.account_id=a.setup_id and p.knowledge_id=k.id)));
 if not found or p_enabled is null or p_evidence is null or char_length(trim(p_evidence)) not between 3 and 400 or p_days is null or p_days not between 1 and 30 then raise exception 'Invalid policy' using errcode='22023';end if;
 if p_enabled and (k.status<>'published' or k.audience<>'external_review' or k.reviewed_by is null or ((k.reviewed_by=k.created_by or auth.uid()=k.created_by) and not (a.channel='whatsapp' and a.provider_account_id='1172289471849809' and a.provider_recipient_id='1418409091364984' and k.reviewed_by=k.created_by and auth.uid()=k.created_by and proguard_private.mary_public_pilot_match(k.title,k.answer,null))) or char_length(trim(k.answer)) not between 1 and 1000) then raise exception 'Independent approved FAQ required' using errcode='23514';end if;
 insert into proguard_private.mary_auto_faq_policy(account_id,knowledge_id,answer_hash,enabled,approved_by,evidence,expires_at) values(a.setup_id,k.id,encode(sha256(convert_to(k.answer,'UTF8')),'hex'),p_enabled,auth.uid(),trim(p_evidence),now()+make_interval(days=>p_days))
 on conflict(account_id,knowledge_id) do update set answer_hash=excluded.answer_hash,enabled=excluded.enabled,approved_by=excluded.approved_by,evidence=excluded.evidence,expires_at=excluded.expires_at,updated_at=clock_timestamp();
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),k.id,'mary_auto_faq',case when p_enabled and (a.channel='whatsapp' and a.provider_account_id='1172289471849809' and a.provider_recipient_id='1418409091364984' and k.reviewed_by=k.created_by and auth.uid()=k.created_by and proguard_private.mary_public_pilot_match(k.title,k.answer,null)) then 'enabled_admin_low_risk' when p_enabled then 'enabled' else 'disabled' end);return true;
end; $function$
;

CREATE OR REPLACE FUNCTION proguard_private.mary_auto_eligible(p_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select exists(select 1 from proguard_private.meta_outbound o
 join proguard_private.mary_threads t on t.id=o.thread_id and t.state='review_only'
 join proguard_private.meta_channel_accounts a on a.channel=o.channel and a.provider_account_id=o.account_ref and a.provider_recipient_id=o.recipient_ref and a.department_id=o.department_id and a.active and a.outbound_enabled
 join proguard_private.mary_auto_faq_policy p on p.account_id=a.setup_id and p.knowledge_id=o.auto_knowledge_id and p.enabled and p.expires_at>now() and p.approved_by=o.approved_by
 join public.mary_knowledge k on k.id=p.knowledge_id and (k.department_id=o.department_id or (a.channel='whatsapp' and a.provider_account_id='1172289471849809' and a.provider_recipient_id='1418409091364984' and proguard_private.mary_public_pilot_match(k.title,k.answer,null))) and k.status='published' and k.audience='external_review' and p.answer_hash=encode(sha256(convert_to(k.answer,'UTF8')),'hex') and k.created_by=o.created_by and k.reviewed_by is not null and (k.created_by<>k.reviewed_by or (a.channel='whatsapp' and a.provider_account_id='1172289471849809' and a.provider_recipient_id='1418409091364984' and k.reviewed_by=k.created_by and p.approved_by=k.created_by and proguard_private.mary_public_pilot_match(k.title,k.answer,null) and exists(select 1 from public.memberships am where am.user_id=p.approved_by and am.active and am.role='admin')))
 join proguard_private.channel_inbox i on i.id=o.inbox_id and i.provider_event_at>now()-interval '10 minutes'
 join proguard_private.mary_inbound_drafts d on d.inbox_id=i.id and d.thread_id=t.id 
 where o.id=p_id and proguard_private.meta_allowed(t.id,'text',null) and ((d.knowledge_id=k.id and d.reason='approved_external_faq' and d.draft=k.answer and o.body=k.answer and exists(select 1 from proguard_private.mary_channel_faq(a.setup_id,i.message_text) f where f.id=k.id and f.answer=k.answer)) or (a.channel='whatsapp' and a.provider_account_id='1172289471849809' and a.provider_recipient_id='1418409091364984' and k.title='O que tem na Marina ProGuard?' and p.answer_hash='197d4469412a48f1ccad3888cfeaea269e6c6126d89d488cf74fcb08827c122a' and d.knowledge_id is null and o.body=proguard_private.mary_bounded_conversation_reply(i.message_kind,i.message_text,t.state,d.intent,d.reason,d.draft,exists(select 1 from proguard_private.mary_handoff_cases h where h.inbox_id=d.inbox_id and h.thread_id=t.id and h.department_id=t.department_id and h.state in ('pending','owned')))))
 and not exists(select 1 from proguard_private.channel_inbox newer where newer.channel=t.channel and newer.provider_account_id=t.account_ref and newer.provider_recipient_id=t.recipient_ref and newer.sender_ref=t.sender_ref and newer.provider_event_at>i.provider_event_at)
 and not exists(select 1 from proguard_private.mary_customer_links l join proguard_private.mary_privacy_requests pr on pr.customer_id=l.customer_id and pr.kind in ('deletion','anonymization','restriction') where l.thread_id=t.id and l.state in ('verified','pending','shared'))
 and exists(select 1 from public.memberships m where m.user_id=k.reviewed_by and m.active and (m.role='admin' or (m.role='manager' and m.department_id=k.department_id)))
 );
$function$
;

CREATE OR REPLACE FUNCTION proguard_private.process_mary_inbound(p_limit integer DEFAULT 20)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare i proguard_private.channel_inbox%rowtype; t proguard_private.mary_threads%rowtype; p record; faq record; k uuid; n integer:=0;
begin
 if (select auth.jwt()->>'role') is distinct from 'service_role' then raise exception 'Worker access denied' using errcode='42501';end if;
 if p_limit is null or p_limit not between 1 and 50 then raise exception 'Invalid batch size' using errcode='22023';end if;
 for i in select q.* from proguard_private.channel_inbox q join proguard_private.meta_channel_accounts a on a.channel=q.channel and a.provider_account_id=q.provider_account_id and a.provider_recipient_id=q.provider_recipient_id and a.department_id=q.department_id and a.active
 where q.status='queued' and q.sender_ref is not null and q.message_kind is not null
 order by q.received_at,q.id limit p_limit for update of q skip locked loop
  insert into proguard_private.mary_threads(department_id,channel,account_ref,recipient_ref,sender_ref)
  values(i.department_id,i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref)
  on conflict(department_id,channel,account_ref,recipient_ref,sender_ref) do update set updated_at=now()
  returning * into t;
  select * into p from proguard_private.mary_triage(i.message_kind,i.message_text,t.state);
  k:=null;
  if i.channel='whatsapp' and i.provider_account_id='1172289471849809' and i.provider_recipient_id='1418409091364984' and p.intent in ('unknown','customer_support','booking') and i.message_kind='text' and t.state='review_only' then
   select f.* into faq from proguard_private.meta_channel_accounts a cross join lateral proguard_private.mary_channel_faq(a.setup_id,i.message_text) f where a.channel=i.channel and a.provider_account_id=i.provider_account_id and a.provider_recipient_id=i.provider_recipient_id and a.department_id=i.department_id;
   if found then k:=faq.id;p.intent:='customer_support';p.reason:='approved_external_faq';p.draft:=faq.answer;end if;
  end if;
  if k is null and p.intent in ('unknown','customer_support') and i.message_kind='text' and t.state='review_only'
    and lower(coalesce(i.message_text,'')) !~ '(receita|dinheiro|banc|contabil|sal[aá]rio|conta|cart[aã]o|credito|cr[eé]dito|transfer|comiss|custo|margem|document|dados|telefone|email|e-mail|pre[cç]o|valor|tarifa|dispon|confirm|payment|account|balance|price|cost|salary|data|credit|card|rate|availab)' then
   select * into faq from proguard_private.mary_external_faq(i.department_id,i.message_text);
   if found then k:=faq.id;p.intent:='customer_support';p.reason:='approved_external_faq';p.draft:=faq.answer;end if;
  end if;
  insert into proguard_private.mary_inbound_drafts(inbox_id,thread_id,intent,reason,draft,knowledge_id)
  values(i.id,t.id,p.intent,p.reason,p.draft,k) on conflict(inbox_id) do nothing;
  update proguard_private.channel_inbox set status='review_required' where id=i.id;
  n:=n+1;
 end loop;
 return n;
end; $function$
;

CREATE OR REPLACE FUNCTION proguard_private.admin_meta_setup_read()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$ 
begin
 if not proguard_private.ops_is_admin() then raise exception 'Admin MFA required' using errcode='42501';end if;
 return jsonb_build_object('accounts',(select coalesce(jsonb_agg(jsonb_build_object('id',setup_id,'channel',channel,'account',provider_account_id,'recipient',provider_recipient_id,'department_id',department_id,'active',active,'outbound_enabled',outbound_enabled,'evidence',setup_evidence)),'[]'::jsonb) from proguard_private.meta_channel_accounts),
 'assets',(select coalesce(jsonb_agg(to_jsonb(x)),'[]'::jsonb) from (select s.id,a.setup_id account_id,s.kind,s.provider_ref,s.language,s.label,s.active,s.expires_at from proguard_private.meta_send_assets s join proguard_private.meta_channel_accounts a on a.channel=s.channel and a.provider_account_id=s.account_ref and a.provider_recipient_id=s.recipient_ref order by s.expires_at desc limit 200)x),
 'faqs',(select coalesce(jsonb_agg(to_jsonb(x)),'[]'::jsonb) from (select id,department_id,title,answer,proguard_private.mary_public_pilot_match(title,answer,null) as public_pilot_allowed from public.mary_knowledge where audience='external_review' and status='published' and char_length(trim(answer)) between 1 and 1000 order by title limit 200)x),
 'policies',(select coalesce(jsonb_agg(to_jsonb(x)),'[]'::jsonb) from (select account_id,knowledge_id,enabled,expires_at from proguard_private.mary_auto_faq_policy order by updated_at desc limit 200)x));
end; $function$
;
