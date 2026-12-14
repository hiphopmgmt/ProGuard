-- Existing applied migration: scoped administrator approval for two immutable low-risk FAQs.
-- Retains MFA, approval audit, content hashes, and outbound eligibility checks.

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
 select * into k from public.mary_knowledge where id=p_knowledge and department_id=a.department_id;
 if not found or p_enabled is null or p_evidence is null or char_length(trim(p_evidence)) not between 3 and 400 or p_days is null or p_days not between 1 and 30 then raise exception 'Invalid policy' using errcode='22023';end if;
 if p_enabled and (k.status<>'published' or k.audience<>'external_review' or k.reviewed_by is null or ((k.reviewed_by=k.created_by or auth.uid()=k.created_by) and not (a.channel='whatsapp' and a.provider_account_id='1172289471849809' and a.provider_recipient_id='1418409091364984' and k.reviewed_by=k.created_by and auth.uid()=k.created_by and ((k.title='O que tem na Marina ProGuard?' and encode(sha256(convert_to(k.answer,'UTF8')),'hex')='197d4469412a48f1ccad3888cfeaea269e6c6126d89d488cf74fcb08827c122a') or (k.title='Qual é o contato da Marina ProGuard?' and encode(sha256(convert_to(k.answer,'UTF8')),'hex')='6c4a7faa1dbeaf21489a0061335378b849d23b76306c8dd33b2a589d8bf7c08a')))) or char_length(trim(k.answer)) not between 1 and 1000) then raise exception 'Independent approved FAQ required' using errcode='23514';end if;
 insert into proguard_private.mary_auto_faq_policy(account_id,knowledge_id,answer_hash,enabled,approved_by,evidence,expires_at) values(a.setup_id,k.id,encode(sha256(convert_to(k.answer,'UTF8')),'hex'),p_enabled,auth.uid(),trim(p_evidence),now()+make_interval(days=>p_days))
 on conflict(account_id,knowledge_id) do update set answer_hash=excluded.answer_hash,enabled=excluded.enabled,approved_by=excluded.approved_by,evidence=excluded.evidence,expires_at=excluded.expires_at,updated_at=clock_timestamp();
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),k.id,'mary_auto_faq',case when p_enabled and (a.channel='whatsapp' and a.provider_account_id='1172289471849809' and a.provider_recipient_id='1418409091364984' and k.reviewed_by=k.created_by and auth.uid()=k.created_by and ((k.title='O que tem na Marina ProGuard?' and encode(sha256(convert_to(k.answer,'UTF8')),'hex')='197d4469412a48f1ccad3888cfeaea269e6c6126d89d488cf74fcb08827c122a') or (k.title='Qual é o contato da Marina ProGuard?' and encode(sha256(convert_to(k.answer,'UTF8')),'hex')='6c4a7faa1dbeaf21489a0061335378b849d23b76306c8dd33b2a589d8bf7c08a'))) then 'enabled_admin_low_risk' when p_enabled then 'enabled' else 'disabled' end);return true;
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
 join public.mary_knowledge k on k.id=p.knowledge_id and k.department_id=o.department_id and k.status='published' and k.audience='external_review' and k.answer=o.body and p.answer_hash=encode(sha256(convert_to(k.answer,'UTF8')),'hex') and k.created_by=o.created_by and k.reviewed_by is not null and (k.created_by<>k.reviewed_by or (a.channel='whatsapp' and a.provider_account_id='1172289471849809' and a.provider_recipient_id='1418409091364984' and k.reviewed_by=k.created_by and p.approved_by=k.created_by and ((k.title='O que tem na Marina ProGuard?' and encode(sha256(convert_to(k.answer,'UTF8')),'hex')='197d4469412a48f1ccad3888cfeaea269e6c6126d89d488cf74fcb08827c122a') or (k.title='Qual é o contato da Marina ProGuard?' and encode(sha256(convert_to(k.answer,'UTF8')),'hex')='6c4a7faa1dbeaf21489a0061335378b849d23b76306c8dd33b2a589d8bf7c08a')) and exists(select 1 from public.memberships am where am.user_id=p.approved_by and am.active and am.role='admin')))
 join proguard_private.channel_inbox i on i.id=o.inbox_id and i.provider_event_at>now()-interval '10 minutes'
 join proguard_private.mary_inbound_drafts d on d.inbox_id=i.id and d.thread_id=t.id and d.knowledge_id=k.id and d.reason='approved_external_faq' and d.draft=k.answer
 where o.id=p_id and proguard_private.meta_allowed(t.id,'text',null) and exists(select 1 from proguard_private.mary_external_faq(o.department_id,i.message_text) f where f.id=k.id and f.answer=k.answer)
 and not exists(select 1 from proguard_private.channel_inbox newer where newer.channel=t.channel and newer.provider_account_id=t.account_ref and newer.provider_recipient_id=t.recipient_ref and newer.sender_ref=t.sender_ref and newer.provider_event_at>i.provider_event_at)
 and not exists(select 1 from proguard_private.mary_customer_links l join proguard_private.mary_privacy_requests pr on pr.customer_id=l.customer_id and pr.kind in ('deletion','anonymization','restriction') where l.thread_id=t.id and l.state in ('verified','pending','shared'))
 and exists(select 1 from public.memberships m where m.user_id=k.reviewed_by and m.active and (m.role='admin' or (m.role='manager' and m.department_id=o.department_id)))
 );
$function$;
