-- One failed inbound message used to abort the whole worker cycle.
-- The worker then waited longer after each failure, so later WhatsApp messages sat for many minutes.
-- A verified owner's balance question was also classified as restricted before Mary could answer it.

CREATE OR REPLACE FUNCTION proguard_private.process_mary_inbound(p_limit integer DEFAULT 20)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $mary$
declare i proguard_private.channel_inbox%rowtype; t proguard_private.mary_threads%rowtype; p record; faq record; k uuid; pub record; staff_reply text; conversation_reply text; effective_kind text; effective_text text; semantic_reply text; n integer:=0; mentioned boolean; skip_rest boolean;
begin
 if (select auth.jwt()->>'role') is distinct from 'service_role' then raise exception 'Worker access denied' using errcode='42501';end if;
 if p_limit is null or p_limit not between 1 and 50 then raise exception 'Invalid batch size' using errcode='22023';end if;
 for i in select q.* from proguard_private.channel_inbox q join proguard_private.meta_channel_accounts a on a.channel=q.channel and a.provider_account_id=q.provider_account_id and a.provider_recipient_id=q.provider_recipient_id and a.department_id=q.department_id and a.active
 where q.status='queued' and q.sender_ref is not null and q.message_kind is not null
 and not proguard_private.mary_audio_waiting(q.id)
 and not exists(select 1 from proguard_private.mary_semantic_jobs j where j.inbox_id=q.id and j.state='leased' and j.started_at>now()-interval '25 seconds')
 and not exists(select 1 from proguard_private.channel_inbox older where (older.channel,older.provider_account_id,older.provider_recipient_id,older.sender_ref)=(q.channel,q.provider_account_id,q.provider_recipient_id,q.sender_ref) and older.status='queued' and (older.received_at,older.id)<(q.received_at,q.id) and proguard_private.mary_audio_waiting(older.id))
 order by q.received_at,q.id limit p_limit for update of q skip locked loop
 begin
  skip_rest:=false;
  insert into proguard_private.mary_threads(department_id,channel,account_ref,recipient_ref,sender_ref)
  values(i.department_id,i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref)
  on conflict(department_id,channel,account_ref,recipient_ref,sender_ref) do update set updated_at=now()
  returning * into t;
  effective_text:=case when i.message_kind='audio' then proguard_private.mary_audio_text(i.id) else i.message_text end;
  effective_kind:=case when i.message_kind='audio' and effective_text is not null then 'text' else i.message_kind end;
  mentioned:=proguard_private.mary_public_question_normalize(effective_text) ~ '(^|[^a-z0-9])mary([^a-z0-9]|$)';
  if i.group_ref is not null and trim(coalesce(effective_text,'')) ~ '^/(adm|sair)[[:space:]]*$' then
   perform proguard_private.mary_admin_notice(i.id,'O modo admin só abre numa conversa particular.');
   insert into proguard_private.mary_inbound_drafts(inbox_id,thread_id,intent,reason,draft,knowledge_id) values(i.id,t.id,'customer_support','admin_mode','O modo admin só abre numa conversa particular.',null) on conflict(inbox_id) do nothing;
   update proguard_private.channel_inbox set status='review_required' where id=i.id; n:=n+1; skip_rest:=true;
  end if;
  if not skip_rest and i.group_ref is not null and not exists(select 1 from proguard_private.mary_whatsapp_groups g where g.channel=i.channel and g.account_ref=i.provider_account_id and g.recipient_ref=i.provider_recipient_id and g.group_ref=i.group_ref and g.active) then
   if mentioned then
    insert into proguard_private.mary_inbound_drafts(inbox_id,thread_id,intent,reason,draft,knowledge_id) values(i.id,t.id,'customer_support','group_notice','Nesse grupo eu ainda não estou autorizada. Peça para a gestão registrar o grupo no ERP, ou fale comigo no particular.',null) on conflict(inbox_id) do nothing;
   else
    insert into proguard_private.mary_inbound_drafts(inbox_id,thread_id,intent,reason,draft,knowledge_id) values(i.id,t.id,'unknown','group_silent',null,null) on conflict(inbox_id) do nothing;
   end if;
   update proguard_private.channel_inbox set status='review_required' where id=i.id; n:=n+1; skip_rest:=true;
  end if;
  if not skip_rest and i.group_ref is not null and exists(select 1 from proguard_private.mary_whatsapp_groups g where g.channel=i.channel and g.account_ref=i.provider_account_id and g.recipient_ref=i.provider_recipient_id and g.group_ref=i.group_ref and g.active and g.kind='customers') and not mentioned and not exists(select 1 from proguard_private.mary_contextual_turns ct join proguard_private.channel_inbox src on src.id=ct.inbox_id where ct.thread_id=t.id and src.group_ref=i.group_ref and ct.event_at>i.provider_event_at-interval '2 hours' and ct.event_at<=i.provider_event_at) then
   insert into proguard_private.mary_inbound_drafts(inbox_id,thread_id,intent,reason,draft,knowledge_id) values(i.id,t.id,'unknown','group_silent',null,null) on conflict(inbox_id) do nothing;
   update proguard_private.channel_inbox set status='review_required' where id=i.id; n:=n+1; skip_rest:=true;
  end if;
  if not skip_rest then
  select * into p from proguard_private.mary_triage(effective_kind,effective_text,t.state);
  k:=null;
  staff_reply:=proguard_private.mary_staff_whatsapp_action(i.id,t.id);
  if staff_reply is not null and exists(select 1 from proguard_private.mary_admin_notices note where note.inbox_id=i.id and note.reply=staff_reply) then p.intent:='customer_support';p.reason:='admin_mode';p.draft:=staff_reply;
  elsif staff_reply is not null then p.intent:='customer_support';p.reason:='verified_staff_command';p.draft:=staff_reply;end if;
  if staff_reply is null and i.group_ref is not null and exists(select 1 from proguard_private.mary_whatsapp_groups g where g.channel=i.channel and g.account_ref=i.provider_account_id and g.recipient_ref=i.provider_recipient_id and g.group_ref=i.group_ref and g.active and g.kind='operations') then
   if mentioned then
    insert into proguard_private.mary_inbound_drafts(inbox_id,thread_id,intent,reason,draft,knowledge_id) values(i.id,t.id,'customer_support','group_notice','Por aqui eu só executo tarefa do ERP quando o número é de alguém da equipe já verificado.',null) on conflict(inbox_id) do nothing;
   else
    insert into proguard_private.mary_inbound_drafts(inbox_id,thread_id,intent,reason,draft,knowledge_id) values(i.id,t.id,'unknown','group_silent',null,null) on conflict(inbox_id) do nothing;
   end if;
   update proguard_private.channel_inbox set status='review_required' where id=i.id; n:=n+1; skip_rest:=true;
  end if;
  end if;
  if not skip_rest then
  conversation_reply:=null; semantic_reply:=null;
  if staff_reply is null and i.channel='whatsapp' and i.provider_account_id='1172289471849809' and i.provider_recipient_id='1418409091364984' and t.state='review_only' and effective_kind='text' and (p.intent in ('unknown','customer_support','booking','greeting') or (p.intent='restricted' and proguard_private.mary_money_question(proguard_private.mary_public_question_normalize(effective_text)) and proguard_private.mary_owned_fleet(t.id) is not null)) then
   conversation_reply:=proguard_private.mary_contextual_turn(i.id,t.id);
   if conversation_reply is null or not exists(select 1 from proguard_private.mary_contextual_turns c where c.inbox_id=i.id and c.topic in ('hours','greeting','jetski','fuel','maintenance','launch','ascent','licensing','owner_support')) then
    semantic_reply:=proguard_private.mary_semantic_render(i.id,t.id);
   end if;
   if semantic_reply is not null then p.intent:='customer_support';p.reason:='semantic_turn';p.draft:=semantic_reply;
   elsif conversation_reply is not null then p.intent:='customer_support';p.reason:='contextual_turn';p.draft:=conversation_reply;end if;
  end if;
  if semantic_reply is null and conversation_reply is null and staff_reply is null and i.channel='whatsapp' and i.provider_account_id='1172289471849809' and i.provider_recipient_id='1418409091364984' and t.state='review_only' and effective_kind='text' and p.intent in ('unknown','customer_support','booking') then
   select * into pub from proguard_private.mary_public_match(effective_text);
   if found then p.intent:='customer_support';p.reason:='public_kb';p.draft:=pub.answer;end if;
  end if;
  if p.reason not in ('public_kb','verified_staff_command','contextual_turn','semantic_turn','admin_mode') and i.channel='whatsapp' and i.provider_account_id='1172289471849809' and i.provider_recipient_id='1418409091364984' and p.intent in ('unknown','customer_support','booking') and effective_kind='text' and t.state='review_only' then
   select f.* into faq from proguard_private.meta_channel_accounts a cross join lateral proguard_private.mary_channel_faq(a.setup_id,effective_text) f where a.channel=i.channel and a.provider_account_id=i.provider_account_id and a.provider_recipient_id=i.provider_recipient_id and a.department_id=i.department_id;
   if found then k:=faq.id;p.intent:='customer_support';p.reason:='approved_external_faq';p.draft:=faq.answer;end if;
  end if;
  if k is null and p.reason not in ('public_kb','verified_staff_command','contextual_turn','semantic_turn','admin_mode') and p.intent in ('unknown','customer_support') and effective_kind='text' and t.state='review_only'
    and lower(coalesce(effective_text,'')) !~ '(receita|dinheiro|banc|contabil|sal[aá]rio|conta|cart[aã]o|credito|cr[eé]dito|transfer|comiss|custo|margem|document|dados|telefone|email|e-mail|pre[cç]o|valor|tarifa|dispon|confirm|payment|account|balance|price|cost|salary|data|credit|card|rate|availab)' then
   select * into faq from proguard_private.mary_external_faq(i.department_id,effective_text);
   if found then k:=faq.id;p.intent:='customer_support';p.reason:='approved_external_faq';p.draft:=faq.answer;end if;
  end if;
  insert into proguard_private.mary_inbound_drafts(inbox_id,thread_id,intent,reason,draft,knowledge_id)
  values(i.id,t.id,p.intent,p.reason,p.draft,k) on conflict(inbox_id) do nothing;
  if p.reason='contextual_turn' and exists(select 1 from proguard_private.mary_contextual_turns where inbox_id=i.id and needs_review) then
   insert into proguard_private.mary_handoff_cases(inbox_id,thread_id,department_id,intent,priority) select i.id,t.id,t.department_id,case when ct.topic in ('fuel','maintenance','launch','ascent','licensing','owner_support') then 'customer_support' else 'booking' end,'attention' from proguard_private.mary_contextual_turns ct where ct.inbox_id=i.id and not exists(select 1 from proguard_private.mary_handoff_cases h left join proguard_private.mary_contextual_turns prior on prior.inbox_id=h.inbox_id where h.thread_id=t.id and h.state in ('pending','owned') and h.intent=case when ct.topic in ('fuel','maintenance','launch','ascent','licensing','owner_support') then 'customer_support' else 'booking' end and (prior.topic=ct.topic or (prior.topic is null and h.intent='booking'))) on conflict(inbox_id) do nothing;
  end if;
  if p.reason='semantic_turn' and exists(select 1 from proguard_private.mary_semantic_jobs j where j.inbox_id=i.id and j.action='handoff') then
   insert into proguard_private.mary_handoff_cases(inbox_id,thread_id,department_id,intent,priority)
   select i.id,t.id,t.department_id,'customer_support','attention' where not exists(select 1 from proguard_private.mary_handoff_cases h join proguard_private.mary_semantic_jobs j on j.inbox_id=h.inbox_id join proguard_private.mary_semantic_jobs curr on curr.inbox_id=i.id where h.thread_id=t.id and h.state in ('pending','owned') and j.goal=curr.goal) on conflict(inbox_id) do nothing;
  end if;
  update proguard_private.channel_inbox set status='review_required' where id=i.id;
  n:=n+1;
  end if;
 exception when others then
  if t.id is not null then
   insert into proguard_private.mary_inbound_drafts(inbox_id,thread_id,intent,reason,draft,knowledge_id)
   values(i.id,t.id,'customer_support','processing_error',null,null) on conflict(inbox_id) do nothing;
  end if;
  update proguard_private.channel_inbox set status='review_required' where id=i.id and status='queued';
  n:=n+1;
 end;
 end loop;
 return n;
end;
$mary$;
