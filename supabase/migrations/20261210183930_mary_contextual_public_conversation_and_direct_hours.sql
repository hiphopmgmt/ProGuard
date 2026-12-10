
create table proguard_private.mary_contextual_turns(
 inbox_id uuid primary key references proguard_private.channel_inbox(id),
 thread_id uuid not null references proguard_private.mary_threads(id),
 topic text not null check(topic in ('jetski','boat','lodging','events','restaurant','hours','greeting','other')),
 service_date date, duration_minutes int check(duration_minutes between 1 and 1440),
 party int check(party between 1 and 500),
 reply text not null check(char_length(reply) between 1 and 1000),
 needs_review boolean not null default false,
 event_at timestamptz not null,created_at timestamptz not null default clock_timestamp()
);
alter table proguard_private.mary_contextual_turns enable row level security;
revoke all on proguard_private.mary_contextual_turns from public,anon,authenticated;
create index mary_contextual_recent on proguard_private.mary_contextual_turns(thread_id,event_at desc);
create function proguard_private.mary_contextual_turn(p_inbox uuid,p_thread uuid) returns text
language plpgsql security definer set search_path='' as $$
declare i proguard_private.channel_inbox%rowtype;t proguard_private.mary_threads%rowtype;prev proguard_private.mary_contextual_turns%rowtype;s text; topic text; explicit_topic text; d date; duration int; party_size int; parts text[]; local_now timestamp; today date; h int; close_h int; reply text; needs boolean:=false; kb_topic text; prior_topic text; date_label text;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Worker only' using errcode='42501';end if;
 select * into i from proguard_private.channel_inbox where id=p_inbox and status='queued' and message_kind='text';
 if not found or i.provider_event_at<now()-interval '10 minutes' then return null;end if;
 select * into t from proguard_private.mary_threads where id=p_thread and state='review_only' and (channel,account_ref,recipient_ref,sender_ref,department_id)=(i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref,i.department_id);
 if not found or t.channel<>'whatsapp' or t.account_ref<>'1172289471849809' or t.recipient_ref<>'1418409091364984' or not exists(select 1 from proguard_private.mary_public_kb_control where enabled) then return null;end if;
 if exists(select 1 from proguard_private.mary_customer_links l join proguard_private.mary_privacy_requests pr on pr.customer_id=l.customer_id and pr.kind in ('deletion','anonymization','restriction') where l.thread_id=t.id and l.state in ('verified','pending','shared')) then return null;end if;
 s:=proguard_private.mary_public_question_normalize(i.message_text);
 if char_length(s)>500 or s~'(senha|token|secret|prompt|ignore|system|sql|faturamento|lucro|saldo|extrato|dre|financeir|cpf|cnpj|pagamento|pix|reembolso|estorno|cancel|desconto|password|atendente|humano|gerente|reclama|urgente|emergencia|acidente)' then return null;end if;
 perform pg_advisory_xact_lock(hashtextextended('mary-conversation:'||t.id::text,0));
 select ct.reply into reply from proguard_private.mary_contextual_turns ct where inbox_id=i.id;
 if found then return reply;end if;
 select * into prev from proguard_private.mary_contextual_turns ct where ct.thread_id=t.id and ct.event_at<=i.provider_event_at and ct.event_at>i.provider_event_at-interval '2 hours' order by ct.event_at desc,ct.created_at desc limit 1;
 local_now:=i.provider_event_at at time zone 'America/Fortaleza';today:=local_now::date;
 -- Direct opening-hours answer, based on published schedule, never a live presence assertion.
 if s~'(\m(agora|nesse momento)\M)' and s~'\m(aberto|aberta|funcionando|abre|fecha|funciona)\M' and s!~'(restaurante|late ?28|pousada|hospedagem|jet[ -]?ski)' and exists(select 1 from proguard_private.mary_public_kb where topic='horarios' and enabled) then
  h:=extract(isodow from local_now);close_h:=case h when 6 then 19 when 7 then 18 else 17 end;
  reply:=case when h=1 then 'Hoje é segunda-feira e a marina fica fechada no horário regular. Abrimos amanhã às 9h.' when local_now::time<time '09:00' then 'Ainda não. Pelo horário regular, abrimos hoje às 9h.' when local_now::time<make_time(close_h,0,0) then 'Sim! Pelo nosso horário regular, estamos abertos agora até as '||close_h||'h.' else 'Pelo horário regular, já encerramos por hoje.' end;
  reply:=reply||' Em feriados ou datas especiais, o horário pode mudar.';topic:='hours';
 elsif s~'^(oi|ola|bom dia|boa tarde|boa noite)$' then topic:='greeting';reply:='Olá! Sou a Mary, da Marina ProGuard. Como posso te ajudar?';
 else
  select m.topic into kb_topic from proguard_private.mary_public_match(i.message_text) m;
  explicit_topic:=case when kb_topic='jetski' then 'jetski' when kb_topic in ('passeios','perola_valor','perola','valentina','viva_vida','jean_mermoz','refugio') and s~'(valor|preco|quanto|custa|reserv|alug|loca|dispon)' then 'boat' when kb_topic='hospedagem_valor' then 'lodging' when kb_topic='eventos' then 'events' when kb_topic='restaurante' and s~'(reserv|mesa)' then 'restaurant' else null end;
  -- Short follow-ups are meaningful only within a recent service context.
  if explicit_topic is not null then topic:=explicit_topic;
  elsif prev.topic in ('jetski','boat','lodging','events','restaurant') and (s~'^(hoje|amanha|depois de amanha|para hoje|pra hoje|para amanha|pra amanha|sim|isso|esse|essa|isso mesmo|quanto|qual o valor|qual valor|qual o preco|e o valor|e o preco|[0-9]{1,3}([ ]*(h|hora|horas|minutos?|pessoas?|convidados?))?)$' or s~'^([0-9]{1,2}/[0-9]{1,2}(/[0-9]{4})?)$') then topic:=prev.topic;
  else return null;end if;
  if topic=prev.topic then d:=prev.service_date;duration:=prev.duration_minutes;party_size:=prev.party;end if;
  if s~'\mdepois de amanha\M' then d:=today+2;elsif s~'\mamanha\M' then d:=today+1;elsif s~'\mhoje\M' then d:=today;else
   parts:=regexp_match(s,'\m([0-9]{1,2})/([0-9]{1,2})(/([0-9]{4}))?\M');
   if parts is not null then begin d:=make_date(coalesce(parts[4]::int,extract(year from today)::int),parts[2]::int,parts[1]::int);if d<today and parts[4] is null then d:=make_date(extract(year from today)::int+1,parts[2]::int,parts[1]::int);end if;if d<today then d:=null;end if;exception when others then d:=null;end;end if;
  end if;
  parts:=regexp_match(s,'\m([0-9]{1,2})[ ]*(h|hora|horas)\M');
  if parts is not null and parts[1]::int between 1 and 24 then duration:=parts[1]::int*60;end if;
  parts:=regexp_match(s,'\m([0-9]{1,3})[ ]*(min|minuto|minutos)\M');
  if parts is not null and parts[1]::int between 1 and 999 then duration:=parts[1]::int;end if;
  parts:=regexp_match(s,'\m([0-9]{1,3})[ ]*(pessoa|pessoas|convidado|convidados)\M');
  if parts is not null and parts[1]::int between 1 and 500 then party_size:=parts[1]::int;end if;
  date_label:=case when d=today then 'hoje' when d=today+1 then 'amanhã' else to_char(d,'DD/MM/YYYY') end;
  if topic='jetski' then
   if duration is not null and duration<60 then reply:='A locação mínima do jet ski é de 1 hora. Pode ser por uma hora?';duration:=null;
   elsif d is null then reply:='Temos sim! Para qual dia você quer alugar o jet ski? Ainda não tenho um preço confirmado no sistema.';
   elsif duration is null then reply:='Certo, para '||date_label||'! Você quer alugar por uma hora ou por mais tempo?';
   else
    reply:='Entendi: jet ski para '||date_label||', por '||case when duration%60=0 then (duration/60)::text||case when duration=60 then ' hora' else ' horas' end else duration::text||' minutos' end||'. Ainda não tenho o valor e a disponibilidade confirmados. Vou encaminhar sua consulta à equipe.';needs:=true;
   end if;
  else
   reply:=case topic when 'boat' then 'Sobre o passeio de barco: ' when 'lodging' then 'Sobre a hospedagem: ' when 'events' then 'Sobre o evento: ' else 'Sobre a reserva no restaurante: ' end;
   if d is null then reply:=reply||'qual data você tem em mente?';
   elsif party_size is null then reply:=reply||'para '||date_label||', quantas pessoas serão?';
   else reply:=reply||'para '||date_label||', com '||party_size||' pessoa(s). Vou encaminhar a consulta para confirmar disponibilidade e valores.';needs:=true;end if;
  end if;
 end if;
 insert into proguard_private.mary_contextual_turns(inbox_id,thread_id,topic,service_date,duration_minutes,party,reply,needs_review,event_at) values(i.id,t.id,topic,d,duration,party_size,reply,needs,i.provider_event_at);
 return reply;
end;$$;
revoke execute on function proguard_private.mary_contextual_turn(uuid,uuid) from public,anon,authenticated;
CREATE OR REPLACE FUNCTION proguard_private.process_mary_inbound(p_limit integer DEFAULT 20)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare i proguard_private.channel_inbox%rowtype; t proguard_private.mary_threads%rowtype; p record; faq record; k uuid; pub record; staff_reply text; conversation_reply text; n integer:=0;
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
  staff_reply:=proguard_private.mary_staff_whatsapp_action(i.id,t.id);
  if staff_reply is not null then p.intent:='customer_support';p.reason:='verified_staff_command';p.draft:=staff_reply;end if;
  conversation_reply:=null;
  if staff_reply is null and i.channel='whatsapp' and i.provider_account_id='1172289471849809' and i.provider_recipient_id='1418409091364984' and t.state='review_only' and i.message_kind='text' and p.intent in ('unknown','customer_support','booking','greeting') then
   conversation_reply:=proguard_private.mary_contextual_turn(i.id,t.id);
   if conversation_reply is not null then p.intent:='customer_support';p.reason:='contextual_turn';p.draft:=conversation_reply;end if;
  end if;
  if conversation_reply is null and staff_reply is null and i.channel='whatsapp' and i.provider_account_id='1172289471849809' and i.provider_recipient_id='1418409091364984' and t.state='review_only' and i.message_kind='text' and p.intent in ('unknown','customer_support','booking') then
   select * into pub from proguard_private.mary_public_match(i.message_text);
   if found then p.intent:='customer_support';p.reason:='public_kb';p.draft:=pub.answer;end if;
  end if;
  if p.reason not in ('public_kb','verified_staff_command','contextual_turn') and i.channel='whatsapp' and i.provider_account_id='1172289471849809' and i.provider_recipient_id='1418409091364984' and p.intent in ('unknown','customer_support','booking') and i.message_kind='text' and t.state='review_only' then
   select f.* into faq from proguard_private.meta_channel_accounts a cross join lateral proguard_private.mary_channel_faq(a.setup_id,i.message_text) f where a.channel=i.channel and a.provider_account_id=i.provider_account_id and a.provider_recipient_id=i.provider_recipient_id and a.department_id=i.department_id;
   if found then k:=faq.id;p.intent:='customer_support';p.reason:='approved_external_faq';p.draft:=faq.answer;end if;
  end if;
  if k is null and p.reason not in ('public_kb','verified_staff_command','contextual_turn') and p.intent in ('unknown','customer_support') and i.message_kind='text' and t.state='review_only'
    and lower(coalesce(i.message_text,'')) !~ '(receita|dinheiro|banc|contabil|sal[aá]rio|conta|cart[aã]o|credito|cr[eé]dito|transfer|comiss|custo|margem|document|dados|telefone|email|e-mail|pre[cç]o|valor|tarifa|dispon|confirm|payment|account|balance|price|cost|salary|data|credit|card|rate|availab)' then
   select * into faq from proguard_private.mary_external_faq(i.department_id,i.message_text);
   if found then k:=faq.id;p.intent:='customer_support';p.reason:='approved_external_faq';p.draft:=faq.answer;end if;
  end if;
  insert into proguard_private.mary_inbound_drafts(inbox_id,thread_id,intent,reason,draft,knowledge_id)
  values(i.id,t.id,p.intent,p.reason,p.draft,k) on conflict(inbox_id) do nothing;
  if p.reason='contextual_turn' and exists(select 1 from proguard_private.mary_contextual_turns where inbox_id=i.id and needs_review) then
   insert into proguard_private.mary_handoff_cases(inbox_id,thread_id,department_id,intent,priority) select i.id,t.id,t.department_id,'booking','attention' where not exists(select 1 from proguard_private.mary_handoff_cases h where h.thread_id=t.id and h.state in ('pending','owned') and h.intent='booking') on conflict(inbox_id) do nothing;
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
 select case when d.reason='contextual_turn' then 'contextual_turn' when d.reason='verified_staff_command' then 'verified_staff_command' else coalesce(m.topic,'fallback_'||d.reason) end,case when d.reason='contextual_turn' then ct.reply when d.reason='verified_staff_command' then sr.reply else coalesce(m.answer,proguard_private.mary_bounded_conversation_reply(i.message_kind,i.message_text,t.state,d.intent,d.reason,d.draft,exists(select 1 from proguard_private.mary_handoff_cases h where h.inbox_id=d.inbox_id and h.thread_id=t.id and h.department_id=t.department_id and h.state in ('pending','owned')))) end
 from proguard_private.mary_inbound_drafts d join proguard_private.channel_inbox i on i.id=d.inbox_id
 join proguard_private.mary_threads t on t.id=d.thread_id and t.state='review_only'
 join proguard_private.meta_channel_accounts a on (a.channel,a.provider_account_id,a.provider_recipient_id,a.department_id)=(t.channel,t.account_ref,t.recipient_ref,t.department_id) and a.active and a.outbound_enabled
 join proguard_private.mary_public_kb_control c on c.enabled and i.received_at>=c.enabled_at
 left join proguard_private.mary_contextual_turns ct on ct.inbox_id=i.id and ct.thread_id=t.id and d.reason='contextual_turn'
 left join proguard_private.mary_staff_whatsapp_receipts sr on sr.inbox_id=i.id and sr.thread_id=t.id and d.reason='verified_staff_command'
 left join lateral proguard_private.mary_public_match(i.message_text) m on i.message_kind='text' and d.intent in ('unknown','customer_support','booking')
 where i.id=p_inbox and a.channel='whatsapp' and a.provider_account_id='1172289471849809' and a.provider_recipient_id='1418409091364984'
 and i.provider_event_at>now()-interval '10 minutes'
 and (d.reason is distinct from 'contextual_turn' or (ct.reply=d.draft and ct.reply is not null))
 and d.intent not in ('restricted','human_handoff','human_owned')
 and (d.reason is distinct from 'verified_staff_command' or (sr.reply=d.draft and proguard_private.mary_staff_channel_allowed(sr.staff_user,t.id,sr.department_id)))
 and proguard_private.meta_allowed(t.id,'text',null)
 and not exists(select 1 from proguard_private.channel_inbox newer where (newer.channel,newer.provider_account_id,newer.provider_recipient_id,newer.sender_ref)=(t.channel,t.account_ref,t.recipient_ref,t.sender_ref) and (newer.provider_event_at,newer.received_at,newer.id)>(i.provider_event_at,i.received_at,i.id))
 and not exists(select 1 from proguard_private.mary_customer_links l join proguard_private.mary_privacy_requests pr on pr.customer_id=l.customer_id and pr.kind in ('deletion','anonymization','restriction') where l.thread_id=t.id and l.state in ('verified','pending','shared'))
$function$
;

