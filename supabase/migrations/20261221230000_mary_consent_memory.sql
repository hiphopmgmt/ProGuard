-- Sprint 03. Share only controlled, currently approved fields across verified sessions.
-- Do not copy CRM data into prompts, contextual turns or draft records.
create or replace function proguard_private.mary_personalization(p_thread uuid) returns jsonb language sql stable security invoker set search_path='' as $$
 select jsonb_object_agg(p.field,p.value)
 from proguard_private.mary_customer_links l join proguard_private.mary_threads t on t.id=l.thread_id
 join public.customers c on c.id=l.customer_id and c.department_id=t.department_id and c.archived_at is null
 join proguard_private.mary_customer_consents a on a.customer_id=c.id and a.channel=t.channel and a.purpose='personalization' and a.status='granted' and a.expires_at>statement_timestamp()
 join proguard_private.mary_customer_preferences p on p.customer_id=c.id and (
   (p.field='language' and p.value in ('pt-BR','en','es')) or
   (p.field='format' and p.value in ('text','audio')) or
   (p.field='treatment' and p.value in ('formal','informal','neutral'))
 ) and p.expires_at>statement_timestamp()
 where l.thread_id=p_thread and l.state='verified' and l.closed_at is null and l.verified_at<=statement_timestamp() and l.expires_at>statement_timestamp() and t.state='review_only'
 and not exists(select 1 from proguard_private.mary_privacy_requests r where r.customer_id=c.id and r.status in ('pending','reviewed') and r.kind in ('restriction','deletion','anonymization'));
$$;

-- A grant or a new identity must not personalize earlier traffic. Corrections
-- replace the old value for future messages. A queued personalized body must
-- still match the live candidate when checked by mary_public_outbound_eligible.
create function proguard_private.mary_whatsapp_treatment(p_thread uuid, p_at timestamptz)
returns text language sql stable security invoker set search_path='' as $$
 select proguard_private.mary_personalization(t.id)->>'treatment'
 from proguard_private.mary_threads t
 join proguard_private.mary_customer_links l on l.thread_id=t.id
   and l.state='verified' and l.closed_at is null and l.verified_at<=p_at
 join proguard_private.mary_customer_consents a on a.customer_id=l.customer_id
   and a.channel=t.channel and a.purpose='personalization' and a.recorded_at<=p_at
 join proguard_private.mary_customer_preferences p on p.customer_id=l.customer_id
   and p.field='treatment' and p.confirmed_at<=p_at
 join proguard_private.meta_channel_accounts acc on
   (acc.channel,acc.provider_account_id,acc.provider_recipient_id,acc.department_id)
   =(t.channel,t.account_ref,t.recipient_ref,t.department_id) and acc.active and acc.outbound_enabled
 where t.id=p_thread and t.channel='whatsapp' and t.account_ref='1172289471849809'
   and t.recipient_ref='1418409091364984' and t.state='review_only'
   and not exists(select 1 from proguard_private.meta_contact_blocks b
     where (b.channel,b.account_ref,b.recipient_ref,b.sender_ref)
         =(t.channel,t.account_ref,t.recipient_ref,t.sender_ref))
$$;
revoke all on function proguard_private.mary_whatsapp_treatment(uuid,timestamptz)
 from public,anon,authenticated,service_role;

-- Use complete, approved phrases. Never interpolate customer data or change
-- operational replies, price information, commitments, or conversation resets.
create function proguard_private.mary_greeting(p_thread uuid,p_at timestamptz,p_text text,p_default text)
returns text language plpgsql stable security invoker set search_path='' as $$
declare
 msg text:=proguard_private.mary_public_question_normalize(p_text);
 tone text;
 thanks boolean:=msg in ('obrigado','obrigada','valeu','muito obrigado','muito obrigada');
begin
 if p_default is null or p_text is null or (not thanks and msg!~'^(oi|ola|bom dia|boa tarde|boa noite)( mary)?$')
 then return p_default; end if;
 tone:=proguard_private.mary_whatsapp_treatment(p_thread,p_at);
 if tone='formal' then
  if thanks then return 'Por nada. Permaneço à disposição.';end if;
  return 'Olá. Sou a Mary, da Marina ProGuard. Como posso ajudar?';
 elsif tone='informal' then
  if thanks then return 'Imagina! Até a próxima.';end if;
  return 'Oi! Aqui é a Mary, da Marina ProGuard. Como posso te ajudar?';
 end if;
 return p_default;
end;
$$;
revoke all on function proguard_private.mary_greeting(uuid,timestamptz,text,text)
 from public,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION proguard_private.mary_public_candidate(p_inbox uuid)
 RETURNS TABLE(topic text, answer text)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select case when d.reason='admin_descent' then 'admin_descent' when d.reason='admin_mode' then 'admin_mode' when d.reason='group_notice' then 'group_notice' when d.reason='semantic_turn' then 'semantic_turn' when d.reason='contextual_turn' then 'contextual_turn' when d.reason='verified_staff_command' then 'verified_staff_command' else coalesce(m.topic,'fallback_'||d.reason) end,
 case when d.reason='admin_descent' then d.draft when d.reason='admin_mode' then note.reply when d.reason='group_notice' then d.draft when d.reason='semantic_turn' then proguard_private.mary_semantic_render(i.id,t.id) when d.reason='contextual_turn' then
  case when ct.topic='greeting' and i.group_ref is null
   and (i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref,i.department_id)
       =(t.channel,t.account_ref,t.recipient_ref,t.sender_ref,t.department_id)
   then proguard_private.mary_greeting(t.id,least(i.provider_event_at,i.received_at),coalesce(au.transcript,i.message_text),ct.reply)
   else ct.reply end when d.reason='verified_staff_command' then sr.reply else coalesce(m.answer,proguard_private.mary_bounded_conversation_reply(case when i.message_kind='audio' and au.transcript is not null then 'text' else i.message_kind end,coalesce(au.transcript,i.message_text),t.state,d.intent,d.reason,d.draft,exists(select 1 from proguard_private.mary_handoff_cases h where h.inbox_id=d.inbox_id and h.thread_id=t.id and h.department_id=t.department_id and h.state in ('pending','owned')))) end
 from proguard_private.mary_inbound_drafts d join proguard_private.channel_inbox i on i.id=d.inbox_id
 join proguard_private.mary_threads t on t.id=d.thread_id and t.state='review_only'
 join proguard_private.meta_channel_accounts a on (a.channel,a.provider_account_id,a.provider_recipient_id,a.department_id)=(t.channel,t.account_ref,t.recipient_ref,t.department_id) and a.active and a.outbound_enabled
 join proguard_private.mary_public_kb_control c on c.enabled and i.received_at>=c.enabled_at
 left join proguard_private.mary_contextual_turns ct on ct.inbox_id=i.id and ct.thread_id=t.id and d.reason='contextual_turn'
 left join proguard_private.mary_staff_whatsapp_receipts sr on sr.inbox_id=i.id and sr.thread_id=t.id and d.reason='verified_staff_command'
 left join proguard_private.mary_admin_notices note on note.inbox_id=i.id and d.reason='admin_mode'
 left join lateral (select proguard_private.mary_audio_text(i.id) transcript where i.message_kind='audio') au on true
 left join lateral proguard_private.mary_public_match(coalesce(au.transcript,i.message_text)) m on (i.message_kind='text' or au.transcript is not null) and d.intent in ('unknown','customer_support','booking')
 where i.id=p_inbox and a.channel='whatsapp' and a.provider_account_id='1172289471849809' and a.provider_recipient_id='1418409091364984'
 and i.provider_event_at>now()-interval '10 minutes'
 and d.reason is distinct from 'group_silent'
 and (i.group_ref is null or d.reason in ('group_notice','admin_mode') or (d.reason='verified_staff_command' and exists(select 1 from proguard_private.mary_whatsapp_groups g where g.channel=i.channel and g.account_ref=i.provider_account_id and g.recipient_ref=i.provider_recipient_id and g.group_ref=i.group_ref and g.active and g.kind='operations')) or exists(select 1 from proguard_private.mary_whatsapp_groups g where g.channel=i.channel and g.account_ref=i.provider_account_id and g.recipient_ref=i.provider_recipient_id and g.group_ref=i.group_ref and g.active and g.kind='customers'))
 and (d.reason is distinct from 'semantic_turn' or (d.draft=proguard_private.mary_semantic_render(i.id,t.id) and (not exists(select 1 from proguard_private.mary_semantic_jobs j where j.inbox_id=i.id and j.action='handoff') or exists(select 1 from proguard_private.mary_handoff_cases h where h.thread_id=t.id and h.state in ('pending','owned')))))
 and (d.reason is distinct from 'contextual_turn' or (ct.reply=d.draft and ct.reply is not null))
 and d.intent not in ('restricted','human_handoff','human_owned')
 and (d.reason is distinct from 'verified_staff_command' or (sr.reply=d.draft and proguard_private.mary_staff_channel_allowed(sr.staff_user,t.id,sr.department_id)))
 and (d.reason is distinct from 'group_notice' or d.draft is not null)
 and (d.reason is distinct from 'admin_mode' or (note.reply=d.draft and proguard_private.mary_admin_reply_allowed(note.reply)))
 and (d.reason is distinct from 'admin_descent' or d.draft is not null)
 and proguard_private.meta_allowed(t.id,'text',null)
 and not exists(select 1 from proguard_private.channel_inbox newer where (newer.channel,newer.provider_account_id,newer.provider_recipient_id,newer.sender_ref)=(t.channel,t.account_ref,t.recipient_ref,t.sender_ref) and (newer.provider_event_at,newer.received_at,newer.id)>(i.provider_event_at,i.received_at,i.id))
 and not exists(select 1 from proguard_private.mary_customer_links l join proguard_private.mary_privacy_requests pr on pr.customer_id=l.customer_id and pr.kind in ('deletion','anonymization','restriction') where l.thread_id=t.id and l.state in ('verified','pending','shared'))
$function$;

create or replace function proguard_private.mary_customer_360(p_customer uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare d uuid:=proguard_private.mary_memory_customer(p_customer);c public.customers%rowtype;out jsonb;finance jsonb:=null;
begin
 select * into c from public.customers where id=p_customer and archived_at is null;
 if public.can_access_finance(d) then
 select jsonb_build_object('verified_receipts_minor',coalesce(sum(m.amount_minor),0)::text,'currency','BRL','basis','verified_booking_receipts_only') into finance
 from proguard_private.bookings b join proguard_private.booking_payment_terms t on t.booking_id=b.id join public.finance_obligations o on o.draft_id=t.draft_id and o.department_id=d and o.direction='receivable' join public.finance_cash_movements m on m.obligation_id=o.id and m.department_id=d and m.direction='receivable'
 where b.customer_id=c.id and b.department_id=d;
 end if;
 select jsonb_build_object('customer',jsonb_build_object('id',c.id,'name',c.name,'email',c.email,'phone',c.phone,'department_id',d,'created_at',c.created_at),
 'bookings',coalesce((select jsonb_agg(to_jsonb(x) order by x.service_start desc) from (select b.id,b.kind,b.status,b.service_start,b.service_end from proguard_private.bookings b where b.customer_id=c.id and b.department_id=d order by b.service_start desc limit 50)x),'[]'::jsonb),
 'booking_count',(select count(*) from proguard_private.bookings b where b.customer_id=c.id and b.department_id=d),
 'completed_count',(select count(*) from proguard_private.bookings b where b.customer_id=c.id and b.department_id=d and b.status='COMPLETED'),
 'notes',coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select n.id,n.body,n.created_at from public.crm_notes n where n.customer_id=c.id order by n.created_at desc limit 20)x),'[]'::jsonb),
 'preferences',coalesce((select jsonb_agg(jsonb_build_object('field',p.field,'value',p.value,'confirmed_at',p.confirmed_at,'expires_at',p.expires_at) order by p.field) from proguard_private.mary_customer_preferences p where p.customer_id=c.id and p.expires_at>now() and (p.field<>'accessibility' or exists(select 1 from proguard_private.mary_customer_consents a where a.customer_id=c.id and a.channel='erp' and a.purpose='accessibility' and a.status='granted' and a.expires_at>now()))),'[]'::jsonb),
 'consents',coalesce((select jsonb_agg(jsonb_build_object('channel',a.channel,'purpose',a.purpose,'status',case when a.status='granted' and a.expires_at<=now() then 'expired' else a.status end,'notice_version',a.notice_version,'source',a.source,'recorded_at',a.recorded_at,'expires_at',a.expires_at) order by a.channel,a.purpose) from proguard_private.mary_customer_consents a where a.customer_id=c.id),'[]'::jsonb),
 'channels',coalesce((select jsonb_agg(jsonb_build_object('thread_id',t.id,'channel',t.channel,'verified_at',l.verified_at,'expires_at',l.expires_at,
    'mary_treatment',proguard_private.mary_whatsapp_treatment(t.id,statement_timestamp()))) from proguard_private.mary_customer_links l join proguard_private.mary_threads t on t.id=l.thread_id where l.customer_id=c.id and l.state='verified' and l.closed_at is null and l.expires_at>statement_timestamp() and t.department_id=d),'[]'::jsonb),
 'interactions',coalesce((select jsonb_agg(to_jsonb(x) order by x.received_at desc) from (select i.id,i.channel,i.message_kind,i.received_at,i.status,m.intent from proguard_private.mary_customer_links l join proguard_private.mary_threads t on t.id=l.thread_id join proguard_private.mary_inbound_drafts m on m.thread_id=t.id join proguard_private.channel_inbox i on i.id=m.inbox_id where l.customer_id=c.id and l.state='verified' and l.closed_at is null and l.expires_at>statement_timestamp() and t.department_id=d and i.department_id=d and i.received_at>=l.verified_at order by i.received_at desc limit 30)x),'[]'::jsonb),
 'privacy_requests',coalesce((select jsonb_agg(jsonb_build_object('id',r.id,'kind',r.kind,'status',r.status,'created_at',r.created_at) order by r.created_at desc) from proguard_private.mary_privacy_requests r where r.customer_id=c.id),'[]'::jsonb),
 'finance',finance,'can_manage',proguard_private.mary_memory_manager(d)) into out;
 return out;
end; $$;
