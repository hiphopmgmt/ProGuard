-- Bounded public-channel responses, with active authorized FAQ policy as kill switch.
-- Preserve opt-out, session, content hash, current thread ownership and privacy checks.
CREATE OR REPLACE FUNCTION proguard_private.mary_bounded_conversation_reply(p_kind text, p_text text, p_state text, p_intent text, p_reason text, p_draft text, p_handoff boolean)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
select case
 when p_state is distinct from 'review_only' then null
 when p_kind='text' and p_intent='greeting' and p_reason='recognized_greeting_pt' and lower(trim(coalesce(p_text,''))) ~ '^(oi|ol[aá]|bom dia|boa tarde|boa noite)[!.? ]*$' then 'Olá! Sou a Mary, assistente virtual da Marina ProGuard. Como posso ajudar? Posso falar sobre nossas experiências e serviços.'
 when p_kind='text' and p_intent='greeting' and p_reason='recognized_greeting_en' and lower(trim(coalesce(p_text,''))) ~ '^(hi|hello|good morning|good afternoon|good evening)[!.? ]*$' then 'Hello! I’m Mary, Marina ProGuard’s virtual assistant. How can I help you with our experiences and services?'
 when p_handoff and p_draft is null and p_kind='text' and p_intent='booking' and p_reason='availability_and_terms_require_verification' then 'Recebi sua solicitação de reserva e registrei para análise da equipe. A disponibilidade, os valores e a reserva ainda precisam ser confirmados.'
 when p_handoff and p_draft is null and p_intent='media' and p_reason='media_requires_review' then 'Recebi seu arquivo ou mídia. O atendimento foi registrado para revisão da equipe.'
 when p_handoff and p_draft is null and p_intent='customer_support' and p_reason='service_requires_qualified_review' then 'Recebi sua mensagem e registrei para análise da equipe. Se desejar, envie mais detalhes sobre o serviço que procura.'
 else null end
$function$;
revoke all on function proguard_private.mary_bounded_conversation_reply(text,text,text,text,text,text,boolean) from public, anon, authenticated;
grant execute on function proguard_private.mary_bounded_conversation_reply(text,text,text,text,text,text,boolean) to service_role;

CREATE OR REPLACE FUNCTION proguard_private.queue_mary_auto_faq(p_limit integer)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ 
declare r record;i uuid;n integer:=0;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Service required' using errcode='42501';end if;
 if p_limit is null or p_limit not between 1 and 20 then raise exception 'Invalid batch' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended('mary-auto-faq',0));
 for r in select d.inbox_id,d.thread_id,k.id knowledge_id,case when d.reason='approved_external_faq' then k.answer else proguard_private.mary_bounded_conversation_reply(q.message_kind,q.message_text,t.state,d.intent,d.reason,d.draft,exists(select 1 from proguard_private.mary_handoff_cases h where h.inbox_id=d.inbox_id and h.thread_id=t.id and h.department_id=t.department_id and h.state in ('pending','owned'))) end answer,k.created_by,p.approved_by,t.department_id,t.channel,t.account_ref,t.recipient_ref,t.sender_ref
 from proguard_private.mary_inbound_drafts d join proguard_private.mary_threads t on t.id=d.thread_id and t.state='review_only'
 join proguard_private.channel_inbox q on q.id=d.inbox_id and q.provider_event_at>now()-interval '10 minutes'
 join proguard_private.meta_channel_accounts a on a.channel=t.channel and a.provider_account_id=t.account_ref and a.provider_recipient_id=t.recipient_ref and a.department_id=t.department_id and a.active and a.outbound_enabled
 join proguard_private.mary_auto_faq_policy p on p.account_id=a.setup_id and (p.knowledge_id=d.knowledge_id or (d.knowledge_id is null and d.reason in ('recognized_greeting_pt','recognized_greeting_en','availability_and_terms_require_verification','media_requires_review','service_requires_qualified_review') and a.channel='whatsapp' and a.provider_recipient_id='1418409091364984')) and p.enabled and p.expires_at>now()
 join public.mary_knowledge k on k.id=p.knowledge_id and k.status='published' and k.audience='external_review' and char_length(trim(k.answer)) between 1 and 1000 and p.answer_hash=encode(sha256(convert_to(k.answer,'UTF8')),'hex')
 where ((d.reason='approved_external_faq' and k.answer=d.draft) or (a.channel='whatsapp' and a.provider_account_id='1172289471849809' and a.provider_recipient_id='1418409091364984' and k.title='O que tem na Marina ProGuard?' and p.answer_hash='197d4469412a48f1ccad3888cfeaea269e6c6126d89d488cf74fcb08827c122a' and d.knowledge_id is null and proguard_private.mary_bounded_conversation_reply(q.message_kind,q.message_text,t.state,d.intent,d.reason,d.draft,exists(select 1 from proguard_private.mary_handoff_cases h where h.inbox_id=d.inbox_id and h.thread_id=t.id and h.department_id=t.department_id and h.state in ('pending','owned'))) is not null and not exists(select 1 from proguard_private.meta_outbound prev where prev.thread_id=t.id and prev.auto_knowledge_id=k.id and prev.approved_at>now()-interval '5 minutes' and prev.status in ('queued','sending','accepted','uncertain')))) and not exists(select 1 from proguard_private.meta_outbound o where o.inbox_id=d.inbox_id)
 order by q.provider_event_at,d.inbox_id limit p_limit
 loop
 if not proguard_private.meta_allowed(r.thread_id,'text',null) then continue;end if;
 insert into proguard_private.meta_outbound(thread_id,inbox_id,department_id,channel,account_ref,recipient_ref,sender_ref,kind,body,status,request_key,created_by,approved_by,approved_at,auto_knowledge_id,expires_at)
 values(r.thread_id,r.inbox_id,r.department_id,r.channel,r.account_ref,r.recipient_ref,r.sender_ref,'text',r.answer,'queued',gen_random_uuid(),r.created_by,r.approved_by,clock_timestamp(),r.knowledge_id,clock_timestamp()+interval '5 minutes') on conflict do nothing returning id into i;
 if i is null then continue;end if;
 if not proguard_private.mary_auto_eligible(i) then update proguard_private.meta_outbound set status='cancelled',error_code='auto_ineligible' where id=i;
 else n:=n+1;end if;
 insert into proguard_private.meta_send_audit(outbound_id,operation) values(i,'auto_reply_evaluated');
 end loop;return n;
end; $function$;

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
 join public.mary_knowledge k on k.id=p.knowledge_id and k.department_id=o.department_id and k.status='published' and k.audience='external_review' and p.answer_hash=encode(sha256(convert_to(k.answer,'UTF8')),'hex') and k.created_by=o.created_by and k.reviewed_by is not null and (k.created_by<>k.reviewed_by or (a.channel='whatsapp' and a.provider_account_id='1172289471849809' and a.provider_recipient_id='1418409091364984' and k.reviewed_by=k.created_by and p.approved_by=k.created_by and ((k.title='O que tem na Marina ProGuard?' and encode(sha256(convert_to(k.answer,'UTF8')),'hex')='197d4469412a48f1ccad3888cfeaea269e6c6126d89d488cf74fcb08827c122a') or (k.title='Qual é o contato da Marina ProGuard?' and encode(sha256(convert_to(k.answer,'UTF8')),'hex')='6c4a7faa1dbeaf21489a0061335378b849d23b76306c8dd33b2a589d8bf7c08a')) and exists(select 1 from public.memberships am where am.user_id=p.approved_by and am.active and am.role='admin')))
 join proguard_private.channel_inbox i on i.id=o.inbox_id and i.provider_event_at>now()-interval '10 minutes'
 join proguard_private.mary_inbound_drafts d on d.inbox_id=i.id and d.thread_id=t.id 
 where o.id=p_id and proguard_private.meta_allowed(t.id,'text',null) and ((d.knowledge_id=k.id and d.reason='approved_external_faq' and d.draft=k.answer and o.body=k.answer and exists(select 1 from proguard_private.mary_external_faq(o.department_id,i.message_text) f where f.id=k.id and f.answer=k.answer)) or (a.channel='whatsapp' and a.provider_account_id='1172289471849809' and a.provider_recipient_id='1418409091364984' and k.title='O que tem na Marina ProGuard?' and p.answer_hash='197d4469412a48f1ccad3888cfeaea269e6c6126d89d488cf74fcb08827c122a' and d.knowledge_id is null and o.body=proguard_private.mary_bounded_conversation_reply(i.message_kind,i.message_text,t.state,d.intent,d.reason,d.draft,exists(select 1 from proguard_private.mary_handoff_cases h where h.inbox_id=d.inbox_id and h.thread_id=t.id and h.department_id=t.department_id and h.state in ('pending','owned')))))
 and not exists(select 1 from proguard_private.channel_inbox newer where newer.channel=t.channel and newer.provider_account_id=t.account_ref and newer.provider_recipient_id=t.recipient_ref and newer.sender_ref=t.sender_ref and newer.provider_event_at>i.provider_event_at)
 and not exists(select 1 from proguard_private.mary_customer_links l join proguard_private.mary_privacy_requests pr on pr.customer_id=l.customer_id and pr.kind in ('deletion','anonymization','restriction') where l.thread_id=t.id and l.state in ('verified','pending','shared'))
 and exists(select 1 from public.memberships m where m.user_id=k.reviewed_by and m.active and (m.role='admin' or (m.role='manager' and m.department_id=o.department_id)))
 );
$function$;
