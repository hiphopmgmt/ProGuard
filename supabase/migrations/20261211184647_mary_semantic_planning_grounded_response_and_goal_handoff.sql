
create table proguard_private.mary_semantic_jobs(
 inbox_id uuid primary key references proguard_private.channel_inbox(id),
 lease uuid not null, state text not null check(state in ('leased','ready','failed')),
 started_at timestamptz not null default clock_timestamp(),finished_at timestamptz,
 goal text check(goal in ('information','booking','owner_service','fuel','maintenance','licensing','sales','other')),
 action text check(action in ('answer','clarify','handoff')),
 fact_topic text references proguard_private.mary_public_kb(topic), fact_hash text,
 question text check(question in ('none','service','date','duration','party','vessel','details','time','dates_party')),
 error_code text check(error_code in ('provider','invalid','timeout','privacy','blocked','budget')),
 check(state<>'ready' or (goal is not null and action is not null and question is not null and finished_at is not null))
);
alter table proguard_private.mary_semantic_jobs enable row level security;
revoke all on proguard_private.mary_semantic_jobs from public,anon,authenticated;
create index mary_semantic_recent on proguard_private.mary_semantic_jobs(started_at desc);
create function proguard_private.mary_semantic_safe_text(p_text text) returns boolean language sql immutable set search_path='' as $$
 select p_text is not null and char_length(trim(p_text)) between 1 and 500
 and p_text !~* '(@|https?://|[0-9]{5,}|([0-9][ .()+-]*){8,}|cpf|cnpj|senha|password|token|secret|prompt|ignore|system|sql|faturamento|lucro|saldo|extrato|reembolso|estorno|cart[aã]o|dados pessoais|me chamo|meu nome|meu endere[cç]o|documento pessoal|/mary|^mary[,!:])'
$$;
create function proguard_private.mary_semantic_allowed(p_inbox uuid) returns boolean language sql stable set search_path='' as $$
 select exists(select 1 from proguard_private.channel_inbox i join proguard_private.meta_channel_accounts a on (a.channel,a.provider_account_id,a.provider_recipient_id,a.department_id)=(i.channel,i.provider_account_id,i.provider_recipient_id,i.department_id) and a.active and a.outbound_enabled
 cross join lateral proguard_private.mary_triage('text',case when i.message_kind='audio' then proguard_private.mary_audio_text(i.id) else i.message_text end,'review_only') tr
 where i.id=p_inbox and i.channel='whatsapp' and i.provider_account_id='1172289471849809' and i.provider_recipient_id='1418409091364984' and i.message_kind in ('text','audio') and i.provider_event_at>now()-interval '10 minutes'
 and tr.intent in ('unknown','customer_support','booking','greeting') and proguard_private.mary_semantic_safe_text(case when i.message_kind='audio' then proguard_private.mary_audio_text(i.id) else i.message_text end)
 and exists(select 1 from proguard_private.mary_public_kb_control c where c.enabled and i.received_at>=c.enabled_at)
 and not exists(select 1 from proguard_private.meta_contact_blocks b where (b.channel,b.account_ref,b.recipient_ref,b.sender_ref)=(i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref))
 and not exists(select 1 from proguard_private.mary_threads t where (t.channel,t.account_ref,t.recipient_ref,t.sender_ref,t.department_id)=(i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref,i.department_id) and (t.state<>'review_only' or exists(select 1 from proguard_private.mary_proactive_contacts c where c.thread_id=t.id and c.active) or exists(select 1 from proguard_private.mary_customer_links l join proguard_private.mary_privacy_requests pr on pr.customer_id=l.customer_id and pr.kind in ('deletion','anonymization','restriction') where l.thread_id=t.id and l.state in ('verified','pending','shared')))))
$$;
create function public.mary_semantic_claim(p_limit int) returns table(inbox_id uuid,lease uuid,input jsonb) language plpgsql security definer set search_path='' as $$
declare r record;k uuid;facts jsonb;history jsonb;available int;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Worker only' using errcode='42501';end if;
 if p_limit is null or p_limit not between 1 and 3 then raise exception 'Invalid batch' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended('mary-semantic-claim',0));
 update proguard_private.mary_semantic_jobs j set state='failed',error_code='timeout',finished_at=clock_timestamp() where j.state='leased' and j.started_at<now()-interval '25 seconds';
 select greatest(0,100-count(*)::int) into available from proguard_private.mary_semantic_jobs j where j.started_at>now()-interval '24 hours';
 select coalesce(jsonb_agg(jsonb_build_object('topic',x.topic,'answer',x.answer) order by x.topic),'[]'::jsonb) into facts from (select topic,answer from proguard_private.mary_public_kb where enabled order by priority desc limit 50)x;
 for r in select i.* from proguard_private.channel_inbox i where i.status='queued' and i.received_at>now()-interval '2 minutes' and proguard_private.mary_semantic_allowed(i.id)
 and not exists(select 1 from proguard_private.mary_semantic_jobs j where j.inbox_id=i.id)
 and not exists(select 1 from proguard_private.channel_inbox n where n.status='queued' and (n.channel,n.provider_account_id,n.provider_recipient_id,n.sender_ref)=(i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref) and (n.provider_event_at,n.received_at,n.id)>(i.provider_event_at,i.received_at,i.id))
 order by i.received_at,i.id limit least(p_limit,available) for update of i skip locked loop
  k:=gen_random_uuid();
  select coalesce(jsonb_agg(jsonb_build_object('message',x.msg,'goal',x.goal,'question',x.question) order by x.event_at,x.received_at),'[]'::jsonb) into history from (
   select h.provider_event_at event_at,h.received_at,case when h.message_kind='audio' then proguard_private.mary_audio_text(h.id) else h.message_text end msg,j.goal,j.question
   from proguard_private.channel_inbox h left join proguard_private.mary_semantic_jobs j on j.inbox_id=h.id and j.state='ready'
   where (h.channel,h.provider_account_id,h.provider_recipient_id,h.sender_ref)=(r.channel,r.provider_account_id,r.provider_recipient_id,r.sender_ref) and (h.provider_event_at,h.received_at,h.id)<(r.provider_event_at,r.received_at,r.id) and h.provider_event_at>r.provider_event_at-interval '24 hours'
   and proguard_private.mary_semantic_safe_text(case when h.message_kind='audio' then proguard_private.mary_audio_text(h.id) else h.message_text end)
   order by h.provider_event_at desc,h.received_at desc limit 8)x;
  insert into proguard_private.mary_semantic_jobs(inbox_id,lease,state) values(r.id,k,'leased');
  return query select r.id,k,jsonb_build_object('message',case when r.message_kind='audio' then proguard_private.mary_audio_text(r.id) else r.message_text end,'history',history,'facts',facts,'local_date',(r.provider_event_at at time zone 'America/Fortaleza')::date);
 end loop;
end;$$;
create function public.mary_semantic_finish(p_inbox uuid,p_lease uuid,p_plan jsonb,p_error text default null) returns boolean language plpgsql security definer set search_path='' as $$
declare v_topic text;v_hash text;v_goal text;v_action text;v_question text;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Worker only' using errcode='42501';end if;
 if not proguard_private.mary_semantic_allowed(p_inbox) then p_plan:=null;p_error:='blocked';end if;
 if p_plan is not null then
  if jsonb_typeof(p_plan)<>'object' or octet_length(p_plan::text)>1000 or (select count(*) from jsonb_object_keys(p_plan))<>4 or not p_plan ?& array['goal','action','fact','question'] then raise exception 'Invalid plan' using errcode='22023';end if;
  v_goal:=p_plan->>'goal';v_action:=p_plan->>'action';v_topic:=nullif(p_plan->>'fact','none');v_question:=p_plan->>'question';
  if v_goal is null or v_action is null or v_question is null or v_goal not in ('information','booking','owner_service','fuel','maintenance','licensing','sales','other') or v_action not in ('answer','clarify','handoff') or v_question not in ('none','service','date','duration','party','vessel','details','time','dates_party') or (v_action='answer' and v_topic is null) or (v_action='clarify' and v_question='none') then raise exception 'Invalid plan' using errcode='22023';end if;
  if v_topic is not null then select encode(sha256(convert_to(k.answer,'UTF8')),'hex') into v_hash from proguard_private.mary_public_kb k where k.topic=v_topic and k.enabled;if not found then raise exception 'Fact unavailable' using errcode='22023';end if;end if;
  if v_goal in ('fuel','maintenance','owner_service','licensing') and v_topic is not null then raise exception 'Unverified owner service fact' using errcode='22023';end if;
 end if;
 update proguard_private.mary_semantic_jobs j set state=case when p_plan is not null then 'ready' else 'failed' end,goal=v_goal,action=v_action,fact_topic=v_topic,fact_hash=v_hash,question=v_question,error_code=case when p_plan is null then coalesce(p_error,'invalid') else null end,finished_at=clock_timestamp() where j.inbox_id=p_inbox and j.lease=p_lease and j.state='leased' and j.started_at>now()-interval '25 seconds';return found;
end;$$;
create function proguard_private.mary_semantic_render(p_inbox uuid,p_thread uuid) returns text language plpgsql stable set search_path='' as $$
declare j proguard_private.mary_semantic_jobs%rowtype;fact text;ask text;answer text;
begin
 if not proguard_private.mary_semantic_allowed(p_inbox) then return null;end if;
 if not exists(select 1 from proguard_private.channel_inbox i join proguard_private.mary_threads t on (t.channel,t.account_ref,t.recipient_ref,t.sender_ref,t.department_id)=(i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref,i.department_id) where i.id=p_inbox and t.id=p_thread and t.state='review_only') then return null;end if;
 select * into j from proguard_private.mary_semantic_jobs where inbox_id=p_inbox and state='ready';
 if not found then return null;end if;
 if j.fact_topic is not null then select k.answer into fact from proguard_private.mary_public_kb k where k.topic=j.fact_topic and k.enabled and encode(sha256(convert_to(k.answer,'UTF8')),'hex')=j.fact_hash;if not found then return null;end if;end if;
 ask:=case j.question when 'service' then 'Qual serviço você procura?' when 'date' then 'Para qual dia?' when 'duration' then 'Por quanto tempo?' when 'party' then 'Quantas pessoas?' when 'vessel' then 'Qual é o nome da embarcação?' when 'details' then 'Pode me contar um pouco mais do que precisa?' when 'time' then 'Qual horário você prefere?' when 'dates_party' then 'Qual data e quantas pessoas?' else '' end;
 answer:=case when j.action='handoff' then concat_ws(E'\n\n',fact,'Vou consultar nossa equipe para confirmar essa informação.') when j.action='clarify' then coalesce(fact,'') else fact end;
 if ask<>'' and (answer is null or right(trim(answer),1)<>'?') then answer:=concat_ws(E'\n\n',nullif(answer,''),ask);end if;
 if char_length(trim(coalesce(answer,''))) not between 1 and 1500 then return null;end if;
 return trim(answer);
end;$$;
revoke execute on function proguard_private.mary_semantic_safe_text(text),proguard_private.mary_semantic_allowed(uuid),proguard_private.mary_semantic_render(uuid,uuid),public.mary_semantic_claim(int),public.mary_semantic_finish(uuid,uuid,jsonb,text) from public,anon,authenticated;
grant execute on function public.mary_semantic_claim(int),public.mary_semantic_finish(uuid,uuid,jsonb,text) to service_role;
CREATE OR REPLACE FUNCTION proguard_private.process_mary_inbound(p_limit integer DEFAULT 20)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare i proguard_private.channel_inbox%rowtype; t proguard_private.mary_threads%rowtype; p record; faq record; k uuid; pub record; staff_reply text; conversation_reply text; effective_kind text; effective_text text; semantic_reply text; n integer:=0;
begin
 if (select auth.jwt()->>'role') is distinct from 'service_role' then raise exception 'Worker access denied' using errcode='42501';end if;
 if p_limit is null or p_limit not between 1 and 50 then raise exception 'Invalid batch size' using errcode='22023';end if;
 for i in select q.* from proguard_private.channel_inbox q join proguard_private.meta_channel_accounts a on a.channel=q.channel and a.provider_account_id=q.provider_account_id and a.provider_recipient_id=q.provider_recipient_id and a.department_id=q.department_id and a.active
 where q.status='queued' and q.sender_ref is not null and q.message_kind is not null
 and not proguard_private.mary_audio_waiting(q.id)
 and not exists(select 1 from proguard_private.mary_semantic_jobs j where j.inbox_id=q.id and j.state='leased' and j.started_at>now()-interval '25 seconds')
 and not exists(select 1 from proguard_private.channel_inbox older where (older.channel,older.provider_account_id,older.provider_recipient_id,older.sender_ref)=(q.channel,q.provider_account_id,q.provider_recipient_id,q.sender_ref) and older.status='queued' and (older.received_at,older.id)<(q.received_at,q.id) and proguard_private.mary_audio_waiting(older.id))
 order by q.received_at,q.id limit p_limit for update of q skip locked loop
  insert into proguard_private.mary_threads(department_id,channel,account_ref,recipient_ref,sender_ref)
  values(i.department_id,i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref)
  on conflict(department_id,channel,account_ref,recipient_ref,sender_ref) do update set updated_at=now()
  returning * into t;
  effective_text:=case when i.message_kind='audio' then proguard_private.mary_audio_text(i.id) else i.message_text end;
  effective_kind:=case when i.message_kind='audio' and effective_text is not null then 'text' else i.message_kind end;
  select * into p from proguard_private.mary_triage(effective_kind,effective_text,t.state);
  k:=null;
  staff_reply:=proguard_private.mary_staff_whatsapp_action(i.id,t.id);
  if staff_reply is not null then p.intent:='customer_support';p.reason:='verified_staff_command';p.draft:=staff_reply;end if;
  conversation_reply:=null;
  if staff_reply is null and i.channel='whatsapp' and i.provider_account_id='1172289471849809' and i.provider_recipient_id='1418409091364984' and t.state='review_only' and effective_kind='text' and p.intent in ('unknown','customer_support','booking','greeting') then
   conversation_reply:=proguard_private.mary_contextual_turn(i.id,t.id);
   if conversation_reply is not null then p.intent:='customer_support';p.reason:='contextual_turn';p.draft:=conversation_reply;end if;
  end if;
  semantic_reply:=null;
  if conversation_reply is null and staff_reply is null and t.state='review_only' and p.intent in ('unknown','customer_support','booking','greeting') then
   semantic_reply:=proguard_private.mary_semantic_render(i.id,t.id);
   if semantic_reply is not null then p.intent:='customer_support';p.reason:='semantic_turn';p.draft:=semantic_reply;end if;
  end if;
  if semantic_reply is null and conversation_reply is null and staff_reply is null and i.channel='whatsapp' and i.provider_account_id='1172289471849809' and i.provider_recipient_id='1418409091364984' and t.state='review_only' and effective_kind='text' and p.intent in ('unknown','customer_support','booking') then
   select * into pub from proguard_private.mary_public_match(effective_text);
   if found then p.intent:='customer_support';p.reason:='public_kb';p.draft:=pub.answer;end if;
  end if;
  if p.reason not in ('public_kb','verified_staff_command','contextual_turn','semantic_turn') and i.channel='whatsapp' and i.provider_account_id='1172289471849809' and i.provider_recipient_id='1418409091364984' and p.intent in ('unknown','customer_support','booking') and effective_kind='text' and t.state='review_only' then
   select f.* into faq from proguard_private.meta_channel_accounts a cross join lateral proguard_private.mary_channel_faq(a.setup_id,effective_text) f where a.channel=i.channel and a.provider_account_id=i.provider_account_id and a.provider_recipient_id=i.provider_recipient_id and a.department_id=i.department_id;
   if found then k:=faq.id;p.intent:='customer_support';p.reason:='approved_external_faq';p.draft:=faq.answer;end if;
  end if;
  if k is null and p.reason not in ('public_kb','verified_staff_command','contextual_turn','semantic_turn') and p.intent in ('unknown','customer_support') and effective_kind='text' and t.state='review_only'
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
 end loop;
 return n;
end; $function$
;
CREATE OR REPLACE FUNCTION proguard_private.mary_public_candidate(p_inbox uuid)
 RETURNS TABLE(topic text, answer text)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select case when d.reason='semantic_turn' then 'semantic_turn' when d.reason='contextual_turn' then 'contextual_turn' when d.reason='verified_staff_command' then 'verified_staff_command' else coalesce(m.topic,'fallback_'||d.reason) end,case when d.reason='semantic_turn' then proguard_private.mary_semantic_render(i.id,t.id) when d.reason='contextual_turn' then ct.reply when d.reason='verified_staff_command' then sr.reply else coalesce(m.answer,proguard_private.mary_bounded_conversation_reply(case when i.message_kind='audio' and au.transcript is not null then 'text' else i.message_kind end,coalesce(au.transcript,i.message_text),t.state,d.intent,d.reason,d.draft,exists(select 1 from proguard_private.mary_handoff_cases h where h.inbox_id=d.inbox_id and h.thread_id=t.id and h.department_id=t.department_id and h.state in ('pending','owned')))) end
 from proguard_private.mary_inbound_drafts d join proguard_private.channel_inbox i on i.id=d.inbox_id
 join proguard_private.mary_threads t on t.id=d.thread_id and t.state='review_only'
 join proguard_private.meta_channel_accounts a on (a.channel,a.provider_account_id,a.provider_recipient_id,a.department_id)=(t.channel,t.account_ref,t.recipient_ref,t.department_id) and a.active and a.outbound_enabled
 join proguard_private.mary_public_kb_control c on c.enabled and i.received_at>=c.enabled_at
 left join proguard_private.mary_contextual_turns ct on ct.inbox_id=i.id and ct.thread_id=t.id and d.reason='contextual_turn'
 left join proguard_private.mary_staff_whatsapp_receipts sr on sr.inbox_id=i.id and sr.thread_id=t.id and d.reason='verified_staff_command'
 left join lateral (select proguard_private.mary_audio_text(i.id) transcript where i.message_kind='audio') au on true
 left join lateral proguard_private.mary_public_match(coalesce(au.transcript,i.message_text)) m on (i.message_kind='text' or au.transcript is not null) and d.intent in ('unknown','customer_support','booking')
 where i.id=p_inbox and a.channel='whatsapp' and a.provider_account_id='1172289471849809' and a.provider_recipient_id='1418409091364984'
 and i.provider_event_at>now()-interval '10 minutes'
 and (d.reason is distinct from 'semantic_turn' or (d.draft=proguard_private.mary_semantic_render(i.id,t.id) and (not exists(select 1 from proguard_private.mary_semantic_jobs j where j.inbox_id=i.id and j.action='handoff') or exists(select 1 from proguard_private.mary_handoff_cases h where h.thread_id=t.id and h.state in ('pending','owned')))))
 and (d.reason is distinct from 'contextual_turn' or (ct.reply=d.draft and ct.reply is not null))
 and d.intent not in ('restricted','human_handoff','human_owned')
 and (d.reason is distinct from 'verified_staff_command' or (sr.reply=d.draft and proguard_private.mary_staff_channel_allowed(sr.staff_user,t.id,sr.department_id)))
 and proguard_private.meta_allowed(t.id,'text',null)
 and not exists(select 1 from proguard_private.channel_inbox newer where (newer.channel,newer.provider_account_id,newer.provider_recipient_id,newer.sender_ref)=(t.channel,t.account_ref,t.recipient_ref,t.sender_ref) and (newer.provider_event_at,newer.received_at,newer.id)>(i.provider_event_at,i.received_at,i.id))
 and not exists(select 1 from proguard_private.mary_customer_links l join proguard_private.mary_privacy_requests pr on pr.customer_id=l.customer_id and pr.kind in ('deletion','anonymization','restriction') where l.thread_id=t.id and l.state in ('verified','pending','shared'))
$function$
;

