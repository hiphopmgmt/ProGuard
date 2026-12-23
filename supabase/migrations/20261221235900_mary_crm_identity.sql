-- Bind a private turn to the specific reviewed identity, never a name or phone match.
alter table proguard_private.mary_contextual_turns
 add column crm_link_id uuid references proguard_private.mary_customer_links(id),
 add column crm_query text check(crm_query in ('fleet','history','past_bookings','quotes','requests','bookings','unverified'));

create function proguard_private.mary_crm_query(msg text) returns text
language sql immutable set search_path='' as $$
 with normalized as (
  select regexp_replace(regexp_replace(proguard_private.mary_public_question_normalize(msg),
    '^mary[,! ]+',''),'[, ]+por favor$','') as s
 ), request as (
  select regexp_replace(case
    when s~'^(eu )?tenho (algum )?(pedido|servico|chamado|orcamento|agendamento)' then regexp_replace(s,'^(eu )?tenho (algum )?', 'meus ')
    when s~'^(eu )?tenho (alguma )?' then regexp_replace(s,'^(eu )?tenho (alguma )?', 'minhas ')
    else s end,
    '^(pode me mostrar|me mostre|me mostra|mostre|liste|quero ver|quero consultar|quais sao|como estao|como esta|qual e|qual|como anda|como andam) (as |os |o |a )?','') as q
  from normalized
 )
 select case
  when q~'^(minhas (embarcacoes|lanchas)|meus (barcos|jets|jet skis)|minha frota)( cadastrados| cadastradas)?$'
    or q in ('quais embarcacoes tenho','quais barcos tenho') then 'fleet'
  when q='meu historico de reservas' then 'past_bookings'
  when q~'^(meu historico( de (atendimento|atendimentos|servicos|reservas))?|meus ultimos atendimentos|meus atendimentos anteriores)$' then 'history'
  when q~'^(minhas? (propostas?|negociacoes|negociacao|cotacoes|cotacao)|meus? orcamentos?)( em aberto| ativas?| pendentes?)?$' then 'quotes'
  when q~'^(meus? (pedidos?|servicos?|chamados?)|minhas? (solicitacoes|solicitacao))( em aberto| pendentes?| abertos?| abertas?)?$'
    or q in ('algum pedido pendente','alguma solicitacao em aberto') then 'requests'
  when q~'^(minhas? (proximas? )?reservas?|meus agendamentos?)( confirmadas?| em aberto)?$' then 'bookings'
 end from request
$$;
revoke all on function proguard_private.mary_crm_query(text) from public,anon,authenticated,service_role;

-- Private queries are handled locally. They also form a boundary for future model history.
create or replace function proguard_private.mary_semantic_safe_text(p_text text)
returns boolean language sql immutable set search_path='' as $$
 select p_text is not null and char_length(trim(p_text)) between 1 and 500
 and p_text !~* '(@|https?://|[0-9]{5,}|([0-9][ .()+-]*){8,}|cpf|cnpj|senha|password|token|secret|prompt|ignore|system|sql|faturamento|lucro|saldo|extrato|reembolso|estorno|cart[aã]o|dados pessoais|me chamo|meu nome|meu endere[cç]o|documento pessoal|/mary|^mary[,!:])'
 and proguard_private.mary_crm_query(p_text) is null
$$;

create function proguard_private.mary_crm_link(mid uuid,tid uuid) returns uuid
language sql stable set search_path='' as $$
 select l.id
 from proguard_private.channel_inbox i
 join proguard_private.mary_threads t on t.id=tid and t.state='review_only'
  and (t.channel,t.account_ref,t.recipient_ref,t.sender_ref,t.department_id)=
      (i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref,i.department_id)
 join proguard_private.meta_channel_accounts a on a.active and a.outbound_enabled and
  (a.channel,a.provider_account_id,a.provider_recipient_id,a.department_id)=
  (t.channel,t.account_ref,t.recipient_ref,t.department_id)
 join proguard_private.mary_customer_links l on l.thread_id=t.id and l.state='verified'
  and l.closed_at is null and l.expires_at>statement_timestamp() and l.expires_at>i.provider_event_at
  and l.verified_at<=i.provider_event_at and l.verified_at<=i.received_at
 join public.customers c on c.id=l.customer_id and c.department_id=t.department_id and c.archived_at is null
 where i.id=mid and i.group_ref is null and i.channel='whatsapp'
  and i.provider_account_id='1172289471849809' and i.provider_recipient_id='1418409091364984'
  and not exists(select 1 from proguard_private.mary_customer_links alt
    where alt.thread_id=t.id and alt.id<>l.id and alt.state in ('pending','shared','verified'))
  and not exists(select 1 from proguard_private.mary_privacy_requests r
    where r.customer_id=c.id and r.kind in ('restriction','deletion','anonymization'))
  and not exists(select 1 from proguard_private.meta_contact_blocks b
    where (b.channel,b.account_ref,b.recipient_ref,b.sender_ref)=(t.channel,t.account_ref,t.recipient_ref,t.sender_ref))
$$;
revoke all on function proguard_private.mary_crm_link(uuid,uuid) from public,anon,authenticated,service_role;

-- Return bounded, customer-facing metadata only. No notes, contacts, internal
-- sales funnel, price estimates, staff identities or financial information.
create function proguard_private.mary_crm_summary(mid uuid,tid uuid,kind_requested text)
returns text language plpgsql stable set search_path='' as $$
declare customer uuid; dept uuid; since_at timestamptz; lines text;
begin
 select l.customer_id,t.department_id,l.verified_at into customer,dept,since_at
 from proguard_private.mary_customer_links l join proguard_private.mary_threads t on t.id=l.thread_id
 where l.id=proguard_private.mary_crm_link(mid,tid);
 if not found then return null;end if;

 if kind_requested='fleet' then
  select string_agg('• '||(item->>'label'),E'\n' order by n) into lines
    from jsonb_array_elements(proguard_private.mary_owned_fleet(tid)) with ordinality f(item,n) where n<=5;
  return coalesce(E'Embarcações no seu cadastro (até 5)\n'||lines,
   'Não encontrei embarcações vinculadas ao seu cadastro nesta unidade.');
 elsif kind_requested in ('history','past_bookings') then
  select string_agg(to_char(x.at_time at time zone 'America/Fortaleza','DD/MM/YYYY')||' · '||x.label,
    E'\n' order by x.at_time desc,x.label) into lines from (
   select occurred_at as at_time,case kind when 'visit' then 'Visita' else 'Atendimento' end as label
    from proguard_private.crm_activities where kind_requested='history' and customer_id=customer and department_id=dept and occurred_at<=now()
   union all
   select service_end,'Reserva concluída' from proguard_private.bookings
    where customer_id=customer and department_id=dept and status='COMPLETED' and service_end<=now()
   order by 1 desc,2 limit 5
  ) x;
  if kind_requested='past_bookings' then
   return coalesce(E'Últimas reservas concluídas (até 5)\n'||lines,'Não encontrei reservas concluídas nesta unidade.');
  end if;
  return coalesce(E'Últimos atendimentos e reservas concluídas (até 5)\n'||lines,
    'Não encontrei atendimentos ou reservas concluídas nesta unidade.');
 elsif kind_requested='quotes' then
  select string_agg(to_char(x.service_start at time zone 'America/Fortaleza','DD/MM/YYYY HH24:MI')
    ||' · válida até '||to_char(x.expires_at at time zone 'America/Fortaleza','DD/MM HH24:MI'),
    E'\n' order by x.service_start,x.id) into lines from (
   select q.id,q.service_start,q.expires_at from proguard_private.mary_sales_quotes q
    where q.customer_id=customer and q.department_id=dept and q.thread_id=tid
     and q.created_at>=since_at and q.status='offered' and q.expires_at>statement_timestamp()
     and q.service_start>statement_timestamp()
    order by q.service_start,q.id limit 5
  ) x;
  return coalesce(E'Propostas em aberto nesta conversa (até 5, horário de Fortaleza)\n'||lines||
    E'\nA proposta ainda depende de confirmação da reserva.',
    'Não encontrei propostas vigentes nesta conversa.');
 elsif kind_requested='bookings' then
  select string_agg(to_char(x.service_start at time zone 'America/Fortaleza','DD/MM/YYYY HH24:MI')
    ||' · '||case x.kind when 'jetski' then 'Jet ski' when 'catamaran' then 'Catamarã' else initcap(x.kind) end,
    E'\n' order by x.service_start,x.id) into lines from (
   select b.id,b.service_start,b.kind from proguard_private.bookings b
    where b.customer_id=customer and b.department_id=dept and b.status='CONFIRMED' and b.service_start>statement_timestamp()
    order by b.service_start,b.id limit 5
  ) x;
  return coalesce(E'Próximas reservas confirmadas (até 5, horário de Fortaleza)\n'||lines,
    'Não encontrei reservas futuras confirmadas nesta unidade.');
 elsif kind_requested='requests' then
  select string_agg(x.label,E'\n' order by x.due,x.label) into lines from (
   select j.scheduled_for as due,proguard_private.mary_care_label(j.kind,j.status) as label
   from proguard_private.garage_care_jobs j join proguard_private.nautical_vessels v on v.id=j.vessel_id
   where v.owner_id=customer and v.department_id=dept and j.department_id=dept
    and j.status in ('scheduled','assigned','in_progress')
   union all
   select h.created_at,case h.state when 'owned' then 'Atendimento em andamento' else 'Atendimento aguardando a equipe' end
   from proguard_private.mary_handoff_cases h join proguard_private.channel_inbox i on i.id=h.inbox_id
   join proguard_private.mary_threads t on t.id=h.thread_id
   where h.thread_id=tid and h.department_id=dept and h.state in ('pending','owned')
    and i.group_ref is null and i.provider_event_at>=since_at and i.received_at>=since_at
    and (i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref,i.department_id)
      =(t.channel,t.account_ref,t.recipient_ref,t.sender_ref,t.department_id)
   order by 1,2 limit 5
  ) x;
  return coalesce(E'Serviços e atendimentos em aberto (até 5)\n'||lines,
    'Não encontrei serviços de garagem ou atendimentos em aberto nesta conversa.');
 end if;
 return null;
end $$;
revoke all on function proguard_private.mary_crm_summary(uuid,uuid,text) from public,anon,authenticated,service_role;

-- Keep the existing service router intact and private. The dispatcher calls
-- the guarded entry point below, including on audio and repeated delivery.
alter function proguard_private.mary_contextual_turn(uuid,uuid) rename to mary_service_turn_v3;
revoke all on function proguard_private.mary_service_turn_v3(uuid,uuid) from public,anon,authenticated,service_role;

create function proguard_private.mary_contextual_turn(p_inbox uuid,p_thread uuid)
returns text language plpgsql security definer set search_path='' as $$
declare i proguard_private.channel_inbox%rowtype; t proguard_private.mary_threads%rowtype;
 prior proguard_private.mary_contextual_turns%rowtype; link uuid; q text; msg text; result text;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Worker only' using errcode='42501';end if;
 select * into i from proguard_private.channel_inbox where id=p_inbox and status='queued'
  and group_ref is null and channel='whatsapp' and message_kind in ('text','audio')
  and provider_account_id='1172289471849809' and provider_recipient_id='1418409091364984'
  and provider_event_at>now()-interval '10 minutes';
 if not found or not exists(select 1 from proguard_private.mary_public_kb_control where enabled) then return null;end if;
 select * into t from proguard_private.mary_threads where id=p_thread and state='review_only'
  and (channel,account_ref,recipient_ref,sender_ref,department_id)=
      (i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref,i.department_id) for update;
 if not found then return null;end if;
 perform pg_advisory_xact_lock(hashtextextended('mary-conversation:'||t.id::text,0));
 link:=proguard_private.mary_crm_link(i.id,t.id);
 select * into prior from proguard_private.mary_contextual_turns where inbox_id=i.id;
 if found then
  if prior.thread_id<>t.id or (prior.crm_link_id is not null and prior.crm_link_id is distinct from link)
     or (prior.crm_query is not null and prior.crm_query<>'unverified'
         and prior.reply is distinct from proguard_private.mary_crm_summary(i.id,t.id,prior.crm_query))
  then return null;end if;
  return prior.reply;
 end if;
 msg:=case when i.message_kind='audio' then proguard_private.mary_audio_text(i.id) else i.message_text end;
 if msg is null or char_length(msg)>500 then return null;end if;
 q:=proguard_private.mary_crm_query(msg);
 if q is not null then
  if link is null then
   result:='Não consegui confirmar o vínculo deste WhatsApp com um cadastro individual. Peça à equipe que confira seu cadastro.';
   q:='unverified';
  else
   result:=proguard_private.mary_crm_summary(i.id,t.id,q);
  end if;
  if result is null then return null;end if;
  insert into proguard_private.mary_contextual_turns(inbox_id,thread_id,topic,reply,needs_review,event_at,crm_link_id,crm_query)
   values(i.id,t.id,'owner_support',result,false,i.provider_event_at,link,q);
  return result;
 end if;

 -- Do not let an older message authorize a write on a newly verified account.
 if link is null and exists(select 1 from proguard_private.mary_customer_links l
    where l.thread_id=t.id and l.state='verified' and l.expires_at>now()) then return null;end if;
 select * into prior from proguard_private.mary_contextual_turns ct
  where ct.thread_id=t.id and ct.event_at<=i.provider_event_at and ct.event_at>i.provider_event_at-interval '15 minutes'
  order by ct.event_at desc,ct.created_at desc limit 1;
 if prior.pending_service is not null and (link is null or prior.crm_link_id is distinct from link)
    and not proguard_private.mary_reset_requested(msg)
    and (proguard_private.mary_operational_intent(proguard_private.mary_public_question_normalize(msg)) is null
      or prior.pending_service='offer_fuel') then
  result:='Seu vínculo mudou. Envie novamente o pedido completo para conferirmos o cadastro.';
  insert into proguard_private.mary_contextual_turns(inbox_id,thread_id,topic,reply,needs_review,event_at,crm_query)
   values(i.id,t.id,'owner_support',result,false,i.provider_event_at,'unverified');
  return result;
 end if;
 result:=proguard_private.mary_service_turn_v3(i.id,t.id);
 if result is not null then
  update proguard_private.mary_contextual_turns set crm_link_id=link,
   crm_query=case when link is null then 'unverified' end
   where inbox_id=i.id and topic in ('owner_support','launch','ascent','maintenance','fuel');
 end if;
 return result;
end $$;
revoke all on function proguard_private.mary_contextual_turn(uuid,uuid) from public,anon,authenticated,service_role;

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
 -- Authorization and live data must still match at queueing and dispatch.
 and (ct.topic is null or ct.topic not in ('owner_support','launch','ascent','maintenance','fuel')
   or ct.crm_query='unverified'
   or (ct.crm_link_id is not null and ct.crm_link_id=proguard_private.mary_crm_link(i.id,t.id)
       and (ct.crm_query is null or ct.reply=proguard_private.mary_crm_summary(i.id,t.id,ct.crm_query))))
 and d.intent not in ('restricted','human_handoff','human_owned')
 and (d.reason is distinct from 'verified_staff_command' or (sr.reply=d.draft and proguard_private.mary_staff_channel_allowed(sr.staff_user,t.id,sr.department_id)))
 and (d.reason is distinct from 'group_notice' or d.draft is not null)
 and (d.reason is distinct from 'admin_mode' or (note.reply=d.draft and proguard_private.mary_admin_reply_allowed(note.reply)))
 and (d.reason is distinct from 'admin_descent' or d.draft is not null)
 and proguard_private.meta_allowed(t.id,'text',null)
 and not exists(select 1 from proguard_private.channel_inbox newer where (newer.channel,newer.provider_account_id,newer.provider_recipient_id,newer.sender_ref)=(t.channel,t.account_ref,t.recipient_ref,t.sender_ref) and (newer.provider_event_at,newer.received_at,newer.id)>(i.provider_event_at,i.received_at,i.id))
 and not exists(select 1 from proguard_private.mary_customer_links l join proguard_private.mary_privacy_requests pr on pr.customer_id=l.customer_id and pr.kind in ('deletion','anonymization','restriction') where l.thread_id=t.id and l.state in ('verified','pending','shared'))
$function$;

-- A change of identity also ends access to the preceding model history.
create or replace function proguard_private.mary_plan_input(r proguard_private.channel_inbox)
returns jsonb language sql stable set search_path='' as $$
 with boundary as (
  select max(greatest(l.created_at,l.verified_at,l.closed_at,
     case when l.expires_at<=statement_timestamp() then l.expires_at end)) as changed_at
  from proguard_private.mary_threads t join proguard_private.mary_customer_links l on l.thread_id=t.id
  where (t.channel,t.account_ref,t.recipient_ref,t.sender_ref,t.department_id)
       =(r.channel,r.provider_account_id,r.provider_recipient_id,r.sender_ref,r.department_id)
 ), recent as (
  select h.id,h.provider_event_at,h.received_at,
    case when h.message_kind='audio' then proguard_private.mary_audio_text(h.id) else h.message_text end msg,
    j.goal,j.question
  from proguard_private.channel_inbox h
  left join proguard_private.mary_semantic_jobs j on j.inbox_id=h.id and j.state='ready'
  where (h.department_id,h.channel,h.provider_account_id,h.provider_recipient_id,h.sender_ref)
       =(r.department_id,r.channel,r.provider_account_id,r.provider_recipient_id,r.sender_ref)
    and least(h.provider_event_at,h.received_at)>coalesce((select changed_at from boundary),'-infinity'::timestamptz)
    and h.group_ref is null and h.message_kind in ('text','audio')
    and (h.provider_event_at,h.received_at,h.id)<(r.provider_event_at,r.received_at,r.id)
    and h.provider_event_at>r.provider_event_at-interval '24 hours'
  order by h.provider_event_at desc,h.received_at desc,h.id desc limit 8
 ), scoped as (
  select *,bool_or(proguard_private.mary_reset_requested(msg) or not proguard_private.mary_semantic_safe_text(msg))
    over (order by provider_event_at desc,received_at desc,id desc) as stop_here from recent
 ), facts as (
  select topic,answer from proguard_private.mary_public_kb where enabled order by priority desc,topic limit 50
 )
 select jsonb_build_object(
  'message',case when r.message_kind='audio' then proguard_private.mary_audio_text(r.id) else r.message_text end,
  'history',coalesce((select jsonb_agg(jsonb_build_object('message',msg,'goal',goal,'question',question)
     order by provider_event_at,received_at,id) from scoped where not stop_here),'[]'::jsonb),
  'facts',coalesce((select jsonb_agg(to_jsonb(f) order by f.topic) from facts f),'[]'::jsonb),
  'local_date',(r.provider_event_at at time zone 'America/Fortaleza')::date)
$$;
