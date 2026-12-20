-- /adm now confirms admin mode with the WhatsApp profile name.
-- The webhook stores that name on the inbound row. A missing name falls back to the sender number.

alter table proguard_private.channel_inbox
 add column if not exists profile_name text check(profile_name is null or (char_length(profile_name) between 1 and 80 and profile_name !~ '[[:cntrl:]]'));

create or replace function proguard_private.mary_profile_name(p_name text) returns text
language sql immutable set search_path='' as $$
  select nullif(left(btrim(regexp_replace(regexp_replace(regexp_replace(coalesce(p_name,''),'[[:cntrl:]]','','g'),'[*_~`]','','g'),'[[:space:]]+',' ','g')),80),'')
$$;
revoke all on function proguard_private.mary_profile_name(text) from public,anon,authenticated,service_role;

create or replace function proguard_private.mary_admin_welcome(p_name text) returns text
language sql immutable set search_path='' as $$
  select '🟢 Modo Administrador *ATIVADO*'||E'\n'||'Administrador: '||coalesce(proguard_private.mary_profile_name(p_name),'contato')||E'\n'||'Diga o que precisa consultar ou registrar.'||E'\n'||'Quando terminar, envie */sair* para usar a Mary como cliente'
$$;
revoke all on function proguard_private.mary_admin_welcome(text) from public,anon,authenticated,service_role;

create or replace function proguard_private.mary_admin_reply_allowed(p_reply text) returns boolean
language sql immutable set search_path='' as $$
  select p_reply in (
    'Não autorizei o modo admin. Esse número não está cadastrado no ERP.',
    'O modo admin só abre numa conversa particular.',
    'Bem-vindo. Eu sou a Mary, do suporte. Pode falar comigo como falaria com uma pessoa da equipe: eu consulto o ERP e registro o que você pedir, perguntando só o que faltar. Para encerrar, envie /sair.',
    'Atendimento encerrado. Quando quiser voltar, envie /adm.',
    'Não há atendimento de admin aberto neste número.'
  ) or (
    split_part(p_reply,E'\n',2) like 'Administrador: %'
    and proguard_private.mary_profile_name(substr(split_part(p_reply,E'\n',2),char_length('Administrador: ')+1)) is not null
    and p_reply=proguard_private.mary_admin_welcome(substr(split_part(p_reply,E'\n',2),char_length('Administrador: ')+1))
  )
$$;
revoke all on function proguard_private.mary_admin_reply_allowed(text) from public,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION proguard_private.receive_meta_events(p_channel text,p_account text,p_recipient text,p_body_hash text,p_events jsonb)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare d uuid; e jsonb; n integer:=0; inserted integer; g text; profile text;
begin
 if (select auth.jwt()->>'role') is distinct from 'service_role' then raise exception 'Ingress access denied' using errcode='42501';end if;
 if p_channel not in ('whatsapp','instagram') or p_body_hash is null or p_body_hash !~ '^[a-f0-9]{64}$' or jsonb_typeof(p_events) is distinct from 'array' or jsonb_array_length(p_events)>1000 then raise exception 'Invalid ingress batch' using errcode='22023';end if;
 select department_id into d from proguard_private.meta_channel_accounts where channel=p_channel and provider_account_id=p_account and provider_recipient_id=p_recipient and active;
 if not found then raise exception 'Channel not configured' using errcode='42501';end if;
 for e in select value from jsonb_array_elements(p_events) loop
  if jsonb_typeof(e) is distinct from 'object' or e->>'event_id' is null or e->>'sender_ref' is null or e->>'kind' is null then raise exception 'Invalid ingress event' using errcode='22023';end if;
  g:=nullif(e->>'group_ref','');
  if g is not null and g !~ '^[0-9]{5,32}(@g\.us)?$' then raise exception 'Invalid group' using errcode='22023';end if;
  profile:=case when p_channel='whatsapp' then proguard_private.mary_profile_name(e->>'profile_name') else null end;
  insert into proguard_private.channel_inbox(channel,provider_event_id,body_sha256,provider_account_id,provider_recipient_id,department_id,sender_ref,message_kind,message_text,media_ref,group_ref,profile_name)
  values(p_channel,e->>'event_id',p_body_hash,p_account,p_recipient,d,e->>'sender_ref',e->>'kind',e->>'text',e->>'media_ref',g,profile)
  on conflict(channel,provider_event_id) do nothing;
  get diagnostics inserted=row_count;n:=n+inserted;
 end loop;
 return n;
end; $function$;

CREATE OR REPLACE FUNCTION proguard_private.mary_admin_command(p_inbox uuid, p_thread uuid)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare i proguard_private.channel_inbox%rowtype; t proguard_private.mary_threads%rowtype; s text; digits text; n integer; admin_id uuid; registrar uuid; admin_name text; denial text:='Não autorizei o modo admin. Esse número não está cadastrado no ERP.'; welcome text;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Service required' using errcode='42501';end if;
 select * into i from proguard_private.channel_inbox where id=p_inbox and status='queued' and message_kind in ('text','audio');
 if not found then return null;end if;
 if i.message_kind='audio' then i.message_text:=proguard_private.mary_audio_text(i.id);end if;
 s:=trim(coalesce(i.message_text,''));
 if s !~ '^/(adm|sair)[[:space:]]*$' then return null;end if;
 select * into t from proguard_private.mary_threads where id=p_thread and (channel,account_ref,recipient_ref,sender_ref,department_id)=(i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref,i.department_id);
 if not found then return null;end if;
 if i.group_ref is not null then return proguard_private.mary_admin_notice(i.id,'O modo admin só abre numa conversa particular.');end if;
 digits:=regexp_replace(t.sender_ref,'[^0-9]','','g');
 if s ~ '^/sair[[:space:]]*$' then
  if exists(select 1 from proguard_private.mary_admin_sessions sess join proguard_private.mary_admin_whatsapp w on w.user_id=sess.staff_user and w.active and proguard_private.mary_phone_key(w.phone_digits)=proguard_private.mary_phone_key(digits) join public.memberships m on m.user_id=sess.staff_user and m.active and m.role='admin' where sess.thread_id=t.id and sess.active) then
   update proguard_private.mary_admin_sessions set active=false,updated_at=clock_timestamp() where thread_id=t.id;
   return proguard_private.mary_admin_notice(i.id,'Atendimento encerrado. Quando quiser voltar, envie /adm.');
  end if;
  return proguard_private.mary_admin_notice(i.id,'Não há atendimento de admin aberto neste número.');
 end if;
 select count(*),min(w.user_id::text)::uuid,min(w.registered_by::text)::uuid into n,admin_id,registrar
 from proguard_private.mary_admin_whatsapp w join public.memberships m on m.user_id=w.user_id and m.active and m.role='admin'
 where w.active and proguard_private.mary_phone_key(w.phone_digits)=proguard_private.mary_phone_key(digits);
 if n<>1 or t.channel<>'whatsapp' or t.account_ref<>'1172289471849809' or t.recipient_ref<>'1418409091364984' or t.state<>'review_only'
  or exists(select 1 from proguard_private.mary_customer_links l where l.thread_id=t.id and l.state in ('verified','pending','shared'))
  or exists(select 1 from proguard_private.meta_contact_blocks b where (b.channel,b.account_ref,b.recipient_ref,b.sender_ref)=(t.channel,t.account_ref,t.recipient_ref,t.sender_ref))
  or exists(select 1 from proguard_private.mary_proactive_contacts c where c.thread_id=t.id and c.staff_user<>admin_id) then
  return proguard_private.mary_admin_notice(i.id,denial);
 end if;
 begin
  insert into proguard_private.mary_proactive_contacts(staff_user,thread_id,consent_evidence,template_id,active,verified_by,expires_at,ops_access)
  values(admin_id,t.id,'Ativado por /adm com o número cadastrado no ERP.',null,true,registrar,clock_timestamp()+interval '180 days',true)
  on conflict(staff_user) do update set thread_id=excluded.thread_id,active=true,ops_access=true,expires_at=greatest(proguard_private.mary_proactive_contacts.expires_at,excluded.expires_at),verified_by=excluded.verified_by,updated_at=clock_timestamp();
 exception when unique_violation then
  return proguard_private.mary_admin_notice(i.id,denial);
 end;
 insert into proguard_private.mary_admin_sessions(thread_id,staff_user,active,updated_at) values(t.id,admin_id,true,clock_timestamp())
 on conflict(thread_id) do update set staff_user=excluded.staff_user,active=true,updated_at=clock_timestamp();
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(registrar,admin_id,'mary_admin_whatsapp','admin_mode_started');
 admin_name:=coalesce(
  proguard_private.mary_profile_name(i.profile_name),
  (select proguard_private.mary_profile_name(q.profile_name) from proguard_private.channel_inbox q where q.channel=i.channel and q.provider_account_id=i.provider_account_id and q.provider_recipient_id=i.provider_recipient_id and q.sender_ref=i.sender_ref and proguard_private.mary_profile_name(q.profile_name) is not null order by q.received_at desc,q.id desc limit 1),
  nullif(digits,'')
 );
 welcome:=proguard_private.mary_admin_welcome(admin_name);
 return proguard_private.mary_admin_notice(i.id,welcome);
end; $function$;

CREATE OR REPLACE FUNCTION proguard_private.mary_public_candidate(p_inbox uuid)
 RETURNS TABLE(topic text, answer text)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select case when d.reason='admin_mode' then 'admin_mode' when d.reason='group_notice' then 'group_notice' when d.reason='semantic_turn' then 'semantic_turn' when d.reason='contextual_turn' then 'contextual_turn' when d.reason='verified_staff_command' then 'verified_staff_command' else coalesce(m.topic,'fallback_'||d.reason) end,
 case when d.reason='admin_mode' then note.reply when d.reason='group_notice' then d.draft when d.reason='semantic_turn' then proguard_private.mary_semantic_render(i.id,t.id) when d.reason='contextual_turn' then ct.reply when d.reason='verified_staff_command' then sr.reply else coalesce(m.answer,proguard_private.mary_bounded_conversation_reply(case when i.message_kind='audio' and au.transcript is not null then 'text' else i.message_kind end,coalesce(au.transcript,i.message_text),t.state,d.intent,d.reason,d.draft,exists(select 1 from proguard_private.mary_handoff_cases h where h.inbox_id=d.inbox_id and h.thread_id=t.id and h.department_id=t.department_id and h.state in ('pending','owned')))) end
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
 and proguard_private.meta_allowed(t.id,'text',null)
 and not exists(select 1 from proguard_private.channel_inbox newer where (newer.channel,newer.provider_account_id,newer.provider_recipient_id,newer.sender_ref)=(t.channel,t.account_ref,t.recipient_ref,t.sender_ref) and (newer.provider_event_at,newer.received_at,newer.id)>(i.provider_event_at,i.received_at,i.id))
 and not exists(select 1 from proguard_private.mary_customer_links l join proguard_private.mary_privacy_requests pr on pr.customer_id=l.customer_id and pr.kind in ('deletion','anonymization','restriction') where l.thread_id=t.id and l.state in ('verified','pending','shared'))
$function$;
