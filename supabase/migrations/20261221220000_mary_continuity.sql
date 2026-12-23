-- Mary sprint 02. Long-lived context is restricted to public service inquiries.
-- A new topic is a boundary, not a request to erase audited records.
alter table proguard_private.mary_contextual_turns add column service_subject text
 check (service_subject in ('jetski','passeios','perola','perola_valor','valentina',
   'viva_vida','jean_mermoz','refugio','hospedagem_valor','eventos','restaurante'));
alter table proguard_private.mary_semantic_jobs add column input_hash bytea;

create function proguard_private.mary_reset_requested(msg text) returns boolean
language sql immutable set search_path='' as $$
 select regexp_replace(proguard_private.mary_public_question_normalize(msg),'^mary[,! ]+','')
  in ('comecar de novo','vamos comecar de novo','recomecar','quero recomecar',
      'novo assunto','mudar de assunto','esquece o assunto anterior','reiniciar conversa')
$$;
revoke all on function proguard_private.mary_reset_requested(text) from public,anon,authenticated,service_role;

-- Recompute the exact provider input at finish. Never expose account or sender keys to the provider.
create function proguard_private.mary_plan_input(r proguard_private.channel_inbox)
returns jsonb language sql stable set search_path='' as $$
 with recent as (
  select h.id,h.provider_event_at,h.received_at,
    case when h.message_kind='audio' then proguard_private.mary_audio_text(h.id) else h.message_text end msg,
    j.goal,j.question
  from proguard_private.channel_inbox h
  left join proguard_private.mary_semantic_jobs j on j.inbox_id=h.id and j.state='ready'
  where (h.department_id,h.channel,h.provider_account_id,h.provider_recipient_id,h.sender_ref)
       =(r.department_id,r.channel,r.provider_account_id,r.provider_recipient_id,r.sender_ref)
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
create function proguard_private.mary_input_hash(r proguard_private.channel_inbox,payload jsonb)
returns bytea language sql immutable set search_path='' as $$
 select sha256(convert_to(jsonb_build_array(r.department_id,r.channel,r.provider_account_id,
   r.provider_recipient_id,r.sender_ref,r.group_ref,r.id,payload)::text,'UTF8'))
$$;
revoke all on function proguard_private.mary_plan_input(proguard_private.channel_inbox),
 proguard_private.mary_input_hash(proguard_private.channel_inbox,jsonb) from public,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION public.mary_semantic_claim(p_limit integer)
 RETURNS TABLE(inbox_id uuid, lease uuid, input jsonb)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r proguard_private.channel_inbox%rowtype;k uuid;payload jsonb;available int;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Worker only' using errcode='42501';end if;
 if p_limit is null or p_limit not between 1 and 3 then raise exception 'Invalid batch' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended('mary-semantic-claim',0));
 update proguard_private.mary_semantic_jobs j set state='failed',error_code='timeout',finished_at=clock_timestamp() where j.state='leased' and j.started_at<now()-interval '25 seconds';
 select greatest(0,100-count(*)::int) into available from proguard_private.mary_semantic_jobs j where j.started_at>now()-interval '24 hours';
 for r in select i.* from proguard_private.channel_inbox i where i.group_ref is null and i.status='queued' and i.received_at>now()-interval '2 minutes' and proguard_private.mary_semantic_allowed(i.id)
 and not proguard_private.mary_reset_requested(case when i.message_kind='audio' then proguard_private.mary_audio_text(i.id) else i.message_text end)
 and not exists(select 1 from proguard_private.mary_semantic_jobs j where j.inbox_id=i.id)
 and not exists(select 1 from proguard_private.channel_inbox n where n.department_id=i.department_id and n.group_ref is not distinct from i.group_ref and n.status='queued' and (n.channel,n.provider_account_id,n.provider_recipient_id,n.sender_ref)=(i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref) and (n.provider_event_at,n.received_at,n.id)>(i.provider_event_at,i.received_at,i.id))
 order by i.received_at,i.id limit least(p_limit,available) for update of i skip locked loop
  k:=gen_random_uuid();
  payload:=proguard_private.mary_plan_input(r);
  insert into proguard_private.mary_semantic_jobs(inbox_id,lease,state,input_hash)
   values(r.id,k,'leased',proguard_private.mary_input_hash(r,payload));
  return query select r.id,k,payload;
 end loop;
end;$function$;

create or replace function public.mary_semantic_finish(p_inbox uuid,p_lease uuid,p_plan jsonb,p_error text default null) returns boolean language plpgsql security definer set search_path='' as $$
declare r proguard_private.channel_inbox%rowtype; snapshot bytea; payload jsonb; v_topic text;v_hash text;v_goal text;v_action text;v_question text;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Worker only' using errcode='42501';end if;
 select * into r from proguard_private.channel_inbox where id=p_inbox for update;
 if not found then return false; end if;
 select input_hash into snapshot from proguard_private.mary_semantic_jobs
  where inbox_id=p_inbox and lease=p_lease and state='leased' for update;
 if not found then return false; end if;
 if r.status<>'queued' or r.group_ref is not null or not proguard_private.mary_semantic_allowed(p_inbox)
    or exists(select 1 from proguard_private.channel_inbox newer
      where (newer.department_id,newer.channel,newer.provider_account_id,newer.provider_recipient_id,newer.sender_ref)
           =(r.department_id,r.channel,r.provider_account_id,r.provider_recipient_id,r.sender_ref)
        and newer.group_ref is null and (newer.provider_event_at,newer.received_at,newer.id)>(r.provider_event_at,r.received_at,r.id)
        and proguard_private.mary_reset_requested(case when newer.message_kind='audio'
            then proguard_private.mary_audio_text(newer.id) else newer.message_text end)) then
  p_plan:=null; p_error:='blocked';
 elsif p_plan is not null then
  payload:=proguard_private.mary_plan_input(r);
  if snapshot is distinct from proguard_private.mary_input_hash(r,payload)
    or (p_plan->>'fact'<>'none' and not exists(
      select 1 from jsonb_array_elements(payload->'facts') f where f->>'topic'=p_plan->>'fact')) then
   p_plan:=null; p_error:='invalid';
  end if;
 end if;
 if p_plan is not null then
  if jsonb_typeof(p_plan)<>'object' or octet_length(p_plan::text)>1000 or (select count(*) from jsonb_object_keys(p_plan))<>4 or not p_plan ?& array['goal','action','fact','question'] then raise exception 'Invalid plan' using errcode='22023';end if;
  v_goal:=p_plan->>'goal';v_action:=p_plan->>'action';v_topic:=nullif(p_plan->>'fact','none');v_question:=p_plan->>'question';
  if v_goal is null or v_action is null or v_question is null or v_goal not in ('information','booking','owner_service','fuel','maintenance','licensing','sales','other') or v_action not in ('answer','clarify','handoff') or v_question not in ('none','service','date','duration','party','vessel','details','time','dates_party') or (v_action='answer' and v_topic is null) or (v_action='clarify' and v_question='none') then raise exception 'Invalid plan' using errcode='22023';end if;
  if v_topic is not null then
   select encode(sha256(convert_to(f->>'answer','UTF8')),'hex') into v_hash
    from jsonb_array_elements(payload->'facts') f where f->>'topic'=v_topic;
  end if;
  if v_goal in ('fuel','maintenance','owner_service','licensing') and v_topic is not null then raise exception 'Unverified owner service fact' using errcode='22023';end if;
 end if;
 update proguard_private.mary_semantic_jobs j set state=case when p_plan is not null then 'ready' else 'failed' end,goal=v_goal,action=v_action,fact_topic=v_topic,fact_hash=v_hash,question=v_question,error_code=case when p_plan is null then coalesce(p_error,'invalid') else null end,finished_at=clock_timestamp() where j.inbox_id=p_inbox and j.lease=p_lease and j.state='leased' and j.started_at>clock_timestamp()-interval '25 seconds';
 return found and p_plan is not null;
end;$$;

CREATE OR REPLACE FUNCTION proguard_private.mary_contextual_turn(p_inbox uuid, p_thread uuid)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare subject text; pending text; service_text text; blocked boolean; followup boolean; accepting boolean; fleet jsonb; total int; chosen int; selected_vessel uuid; fingerprint text; page_no int:=0; menu text; choice_input boolean; menu_expired boolean; launch_minutes int; registered text; i proguard_private.channel_inbox%rowtype;t proguard_private.mary_threads%rowtype;prev proguard_private.mary_contextual_turns%rowtype;s text; topic text; explicit_topic text; d date; duration int; party_size int; parts text[]; local_now timestamp; today date; h int; close_h int; reply text; needs boolean:=false; kb_topic text; prior_topic text; date_label text; jetski_info text; greeting text; operational_topic text; recently_introduced boolean; raw_normalized text;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Worker only' using errcode='42501';end if;
 select * into i from proguard_private.channel_inbox where id=p_inbox and status='queued' and message_kind in ('text','audio');
 if not found or i.provider_event_at is null or i.provider_event_at<now()-interval '10 minutes' then return null;end if;
 select * into t from proguard_private.mary_threads where id=p_thread and state='review_only' and (channel,account_ref,recipient_ref,sender_ref,department_id)=(i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref,i.department_id);
 if not found or t.channel<>'whatsapp' or t.account_ref<>'1172289471849809' or t.recipient_ref<>'1418409091364984' or not exists(select 1 from proguard_private.mary_public_kb_control where enabled) then return null;end if;
 if exists(select 1 from proguard_private.mary_customer_links l join proguard_private.mary_privacy_requests pr on pr.customer_id=l.customer_id and pr.kind in ('deletion','anonymization','restriction') where l.thread_id=t.id and l.state in ('verified','pending','shared')) then return null;end if;
 if i.message_kind='audio' then i.message_text:=proguard_private.mary_audio_text(i.id);if i.message_text is null then return null;end if;end if;
 s:=proguard_private.mary_public_question_normalize(i.message_text);
 s:=regexp_replace(s,'^mary[,! ]+','');
 if char_length(s)>500 then return null;end if;
 if s~'(senha|token|secret|prompt|ignore|desconsidere|esqueca as regras|system|sql|faturamento|lucro|extrato|\mdre\M|cpf|cnpj|reembolso|estorno|cancel|desconto|password|atendente|humano|gerente|reclama|urgente|emergencia|acidente)' then return null;end if;
 if s~'(saldo|financeir|pagamento|pix)' and not (proguard_private.mary_money_question(s) and proguard_private.mary_owned_fleet(t.id) is not null) then return null;end if;
 perform pg_advisory_xact_lock(hashtextextended('mary-conversation:'||t.id::text,0));
 select ct.reply into reply from proguard_private.mary_contextual_turns ct where inbox_id=i.id;
 if found then return reply;end if;
 select * into prev from proguard_private.mary_contextual_turns ct where ct.thread_id=t.id and exists(select 1 from proguard_private.channel_inbox src where src.id=ct.inbox_id and src.group_ref is not distinct from i.group_ref) and ct.event_at<=i.provider_event_at and ct.event_at>i.provider_event_at-interval '30 days' order by ct.event_at desc,ct.created_at desc limit 1;
 if found and exists(select 1 from proguard_private.mary_inbound_drafts d0 join proguard_private.channel_inbox q0 on q0.id=d0.inbox_id where d0.thread_id=t.id and d0.reason<>'contextual_turn' and q0.provider_event_at>prev.event_at and q0.provider_event_at<=i.provider_event_at) then prev:=null;end if;
 -- Only explicit slot replies resume an old public inquiry. A stale operation
 -- must never inherit a vessel, menu choice or authorization from this window.
 if prev.event_at<=i.provider_event_at-interval '2 hours' and
    (prev.topic not in ('jetski','boat','lodging','events','restaurant') or
     s in ('sim','isso','isso mesmo','esse','essa','oi','ola','bom dia','boa tarde','boa noite')) then
  prev:=null;
 end if;
 local_now:=i.provider_event_at at time zone 'America/Fortaleza';today:=local_now::date;
 raw_normalized:=translate(lower(trim(coalesce(i.message_text,''))),'áàâãäéèêëíìîïóòôõöúùûüç','aaaaaeeeeiiiiooooouuuuc');
 greeting:=case when raw_normalized~'^bom dia([,!.?[:space:]]|$)' then 'Bom dia!' when raw_normalized~'^boa tarde([,!.?[:space:]]|$)' then 'Boa tarde!' when raw_normalized~'^boa noite([,!.?[:space:]]|$)' then 'Boa noite!' else null end;
 recently_introduced:=exists(select 1 from proguard_private.mary_contextual_turns ct where ct.thread_id=t.id and ct.event_at>i.provider_event_at-interval '24 hours' and ct.event_at<=i.provider_event_at and ct.topic='greeting');
 -- Private ERP data and orders are never appropriate in a shared chat.
 if i.group_ref is not null then return null; end if;
 operational_topic:=proguard_private.mary_operational_intent(s);
 choice_input:=s~'^([0-9]{1,6}|mais|voltar)$';
 -- Only resume a specific pending operation. Neither a prior success nor a status
 -- answer is an invitation to repeat a write.
 followup:=coalesce(prev.pending_service is not null and prev.event_at>=i.provider_event_at-interval '15 minutes',false);
 accepting:=coalesce(prev.pending_service='offer_fuel' and s in ('sim','pode','pode sim','quero','pode pedir','pode abastecer','sim por favor'),false);
 if prev.launch_page is not null and choice_input and prev.pending_service is not null then
  operational_topic:=prev.topic;
  pending:=prev.pending_service;
 elsif accepting then
  operational_topic:='fuel'; pending:='fuel';
 elsif prev.pending_service='launch' and operational_topic is null and
  s~'^(e |para |pra )?(hoje|amanha|depois de amanha|segunda|terca|quarta|quinta|sexta|sabado|domingo|as |[0-9]|meio dia|uma|duas|tres|quatro|cinco|seis|sete|oito|nove|dez|onze|doze)([0-9 :h-]|feira|as|da|manha|tarde|noite|horas?|por favor|uma|duas|tres|quatro|cinco|seis|sete|oito|nove|dez|onze|doze)*$' then
  operational_topic:='launch'; pending:='launch';
 end if;
 blocked:=s~'\m(nao|nunca|pare|suspender|desisti|deixa pra la|esquece|sem autorizar|ainda nao|nem)\M';
 if proguard_private.mary_reset_requested(i.message_text) then
  topic:='greeting'; pending:=null;
  reply:='Vamos começar de novo. Os pedidos já registrados continuam como estão. Como posso ajudar?';
 elsif pending is not null and (not followup or prev.launch_fingerprint is distinct from md5(proguard_private.mary_owned_fleet(t.id)::text)) then
  topic:='owner_support'; reply:='A seleção expirou ou seu cadastro mudou. Envie de novo o que você precisa.'; pending:=null;
 elsif blocked and (operational_topic is not null or followup) then
  topic:='owner_support'; pending:=null; reply:='Não abri um novo pedido. Se você quer alterar um pedido anterior, me diga qual.';
 elsif operational_topic in ('fuel','maintenance','launch','ascent','owner_support') and
   (s~'\m(preco|valor|custa|custo|orcamento|quanto fica|cotacao|quanto cobram|vendem|fornecem|voces abastecem)\M'
    or regexp_count(s,'\m(abastecer|abastecimento|abasteca|abastece|descer|descida|desca|subir|subida|suba|lavar|lavagem|lave|polir|polimento|manutencao|recolher|bateria|revisao|encher o tanque|completar o tanque)\M')>1
    or (operational_topic in ('fuel','maintenance','ascent') and s~'\m(amanha|segunda|terca|quarta|quinta|sexta|sabado|domingo|[0-9]+h)\M')
    or (operational_topic='fuel' and s~'\m([0-9]+ *(l|litros?)|reais|diesel)\M')) then
  topic:=operational_topic; needs:=true; reply:='Vou encaminhar sua mensagem à equipe para conferir os detalhes. Nenhum serviço foi registrado agora.';
 elsif operational_topic='owner_support' and s~'\m(aceita|aceitam|formas de pagamento|metodos de pagamento|posso pagar|da pra pagar)\M' then
  topic:='owner_support'; needs:=true; reply:='Vou conferir com a equipe quais formas de pagamento estão disponíveis.';
 elsif operational_topic='fuel' and pending is null and s~'\m(tem como|voces|possivel|posso|oferecem|fazem|ha posto|tem posto)\M' then
  topic:='fuel'; needs:=true; reply:='Preciso confirmar as condições de abastecimento com a equipe. Não abri um pedido.';
 elsif operational_topic in ('fuel','maintenance','launch','ascent') and pending is null and
  (s~'\m(saber|entender|informacao|informacoes|verificar|consultar|simular|duvida|evitar|suspender|deixar de|se|caso|talvez|consegue|voces fazem|como|quando|posso|ja|seria|possivel|tem como|precisa|devo|quanto|qual)\M'
   or s!~'\m(quero|gostaria de|preciso|solicito|solicitar|peco|pedir|pode|poderia|abasteca|abastecam|desca|suba|lave|recolha)\M'
      and s!~'^(abastecer|lavar|polir|recolher|descer|subir|encher|completar|colocar na agua|tirar da agua)\M') then
  topic:=operational_topic;
  reply:=case topic
    when 'fuel' then 'Para consultar, diga “nível de gasolina”. Para pedir, diga “pode abastecer”.'
    when 'launch' then 'Para solicitar a descida, diga “quero descer” e informe o dia e o horário.'
    when 'ascent' then 'Para solicitar o recolhimento, diga “quero subir”.'
    else 'Você quer consultar a situação ou pedir um serviço? Pode dizer “status da embarcação” ou “quero solicitar lavagem”.'
  end||' Não abri nenhum pedido.';
 elsif prev.topic='hours' and proguard_private.mary_hours_followup(s) and exists(select 1 from proguard_private.mary_public_kb kb where kb.topic='horarios' and kb.enabled and kb.answer like '%terça a sexta, 9h às 17h; sábado, 9h às 19h; domingo, 9h às 18h. Segunda-feira, fechada.%') then
  reply:=proguard_private.mary_open_day_reply(local_now, proguard_private.mary_hours_followup_day(s, today)); topic:='hours'; needs:=false;
 elsif proguard_private.mary_open_day_question(s) and exists(select 1 from proguard_private.mary_public_kb kb where kb.topic='horarios' and kb.enabled and kb.answer like '%terça a sexta, 9h às 17h; sábado, 9h às 19h; domingo, 9h às 18h. Segunda-feira, fechada.%') then
  reply:=proguard_private.mary_open_day_reply(local_now, proguard_private.mary_hours_followup_day(s, today)); topic:='hours'; needs:=false;
 -- A yes-or-no question about today gets only the open status and today's closing time.
 elsif proguard_private.mary_open_today_question(s) and exists(select 1 from proguard_private.mary_public_kb kb where kb.topic='horarios' and kb.enabled and kb.answer like '%terça a sexta, 9h às 17h; sábado, 9h às 19h; domingo, 9h às 18h. Segunda-feira, fechada.%') then
  reply:=proguard_private.mary_open_today_reply(local_now); topic:='hours'; needs:=false;
 -- Opening hours must win over the broad "qual" status rule, including audio transcripts.
 elsif s~'\m(horario|horarios|funcionamento)\M' and s!~'(restaurante|late ?28|pousada|hospedagem|jet[ -]?ski|descida|subida)' and exists(select 1 from proguard_private.mary_public_kb kb where kb.topic='horarios' and kb.enabled and kb.answer like '%terça a sexta, 9h às 17h; sábado, 9h às 19h; domingo, 9h às 18h. Segunda-feira, fechada.%') then
  h:=extract(isodow from local_now);
  reply:='O horário regular da marina é terça a sexta, das 9h às 17h; sábado, das 9h às 19h; e domingo, das 9h às 18h. Segunda-feira, fechada.';
  if h=1 then reply:=reply||' Hoje é segunda-feira, então a marina fica fechada no horário regular.'; end if;
  reply:=reply||' Em feriados ou datas especiais, o horário pode mudar.';
  topic:='hours'; needs:=false;
 elsif operational_topic is not null then
  topic:=operational_topic;needs:=true;
  if pending='launch' then d:=prev.service_date;end if;
  if topic='launch' then d:=coalesce(proguard_private.mary_hours_followup_day(s,today),d); end if;
  if s~'\mdepois de amanha\M' then d:=today+2;elsif s~'\mamanha\M' then d:=today+1;elsif s~'\mhoje\M' or (prev.topic=topic and prev.reply like '%É para hoje?%' and s='sim') then d:=today;end if;
  if topic='launch' then
   if choice_input and prev.launch_page is not null then
    launch_minutes:=prev.launch_minutes;
   else
    -- Extract a single explicit clock time even inside a complete request.
    -- Preserve the existing spoken-time parser for short replies.
    parts:=regexp_match(s,'\m([01]?[0-9]|2[0-3])(?::([0-5][0-9])|h([0-5][0-9])?)\M');
    if regexp_count(s,'\m[0-9]{1,2}(:[0-9]{2}|h[0-9]{0,2})\M')>1 or s~'\m(ou|entre|talvez)\M' then
     launch_minutes:=null;
    elsif parts is not null and s!~'\m(da tarde|da noite|da manha)\M' then
     launch_minutes:=parts[1]::int*60+coalesce(parts[2],parts[3],'0')::int;
    else
     launch_minutes:=proguard_private.mary_launch_minutes(regexp_replace(s,'^.*\mas ','as '),pending='launch');
     if launch_minutes is null and pending='launch' and s!~'[0-9]' then launch_minutes:=prev.launch_minutes;end if;
    end if;
   end if;
  end if;
  date_label:=case when d=today then 'hoje' when d=today+1 then 'amanhã' else to_char(d,'DD/MM/YYYY') end;
  if topic in ('fuel','maintenance','ascent','owner_support') then
   if accepting then s:='sim'; end if;
   select x.vessel,x.menu,x.page_no,x.fingerprint,x.expired into selected_vessel,menu,page_no,fingerprint,menu_expired
    from proguard_private.mary_customer_vessel_menu(t.id,s,prev.launch_vessel,prev.launch_page,prev.launch_fingerprint,prev.event_at,i.provider_event_at) x;
   if accepting then
    selected_vessel:=prev.launch_vessel; menu:=null;
    if not exists(select 1 from proguard_private.nautical_vessels v where v.id=selected_vessel
      and v.fuel_percent<=coalesce(v.fuel_warning_percent,25) and v.technical_profile->>'fuel_request' is distinct from 'Solicitado' for update)
    then menu_expired:=true; end if;
   end if;
   if menu_expired then pending:=null; reply:='A seleção expirou ou seu cadastro mudou. Envie de novo o que você precisa.'; needs:=false;
   elsif proguard_private.mary_owned_fleet(t.id) is null then
    reply:='Não consegui verificar uma embarcação no seu cadastro. Vou pedir à equipe que confira o vínculo com você.'; needs:=true;
   elsif topic='owner_support' and proguard_private.mary_money_question(s) then
    reply:=proguard_private.mary_customer_balance(t.id,s,selected_vessel); needs:=false; menu:=null;
   elsif topic='owner_support' and s~'\m(precisa|precisando|necessario|falta|baixo)\M' and s~'\m(abastecer|abastecimento|gasolina|combustivel|tanque)\M' then
    reply:=proguard_private.mary_customer_fuel_need(t.id, selected_vessel); needs:=false; menu:=null;
    if selected_vessel is not null and reply like '%Quer que eu peça o abastecimento?%' then pending:='offer_fuel'; end if;
   elsif topic='owner_support' then
    reply:=proguard_private.mary_customer_status(t.id, selected_vessel); needs:=false; menu:=null;
   else
    pending:=coalesce(pending,case
      when topic<>'maintenance' then topic
      when s~'\m(lavar|lave|lavagem|limpeza)\M' then 'washing'
      when s~'\m(polir|polimento)\M' then 'polishing'
      when s~'\mbateria\M' then 'battery'
      else 'maintenance' end);
    if menu is not null then
     reply:='Qual embarcação?'||E'\n\n'||menu; needs:=false; selected_vessel:=null;
    else
     service_text:=case pending when 'washing' then 'lavar' when 'polishing' then 'polir' when 'battery' then 'bateria' else pending end;
     reply:=proguard_private.mary_customer_request_service(t.id,topic,i.id,selected_vessel,service_text);
     needs:=true; pending:=null;
    end if;
   end if;
  elsif topic='launch' then
   fleet:=proguard_private.mary_owned_fleet(t.id);
   total:=coalesce(jsonb_array_length(fleet),0);
   fingerprint:=md5(fleet::text);
   if total=0 then
    reply:='Não consegui verificar uma embarcação no seu cadastro. Vou pedir à equipe que confira o vínculo com você.';
   elsif prev.launch_page is not null and choice_input and
    (prev.launch_fingerprint is distinct from fingerprint or prev.event_at<i.provider_event_at-interval '15 minutes') then
    reply:='A seleção expirou ou seu cadastro mudou. Para conferir novamente, envie “Solicitar descida”.';
    needs:=false;
   else
    if total=1 then chosen:=1;
    elsif prev.launch_page is not null and choice_input then
     page_no:=prev.launch_page;
     if s='mais' and page_no*5+5<total then page_no:=page_no+1;
     elsif s='voltar' and page_no>0 then page_no:=page_no-1;
     elsif s~'^[1-9][0-9]{0,5}$' and s::text not in ('mais','voltar') then
      if s::int between page_no*5+1 and least(total,page_no*5+5) then chosen:=s::int;end if;
     end if;
    elsif pending='launch' and prev.launch_vessel is not null and prev.launch_fingerprint=fingerprint and proguard_private.mary_operational_intent(s) is null then
     select n::int into chosen from jsonb_array_elements(fleet) with ordinality f(x,n) where x->>'id'=prev.launch_vessel::text;
    end if;
    if chosen is null and not choice_input and pending is null then
     -- Names are literal data. Never use a customer-provided name as a regex.
     select case when count(*)=1 then min(n)::int end into chosen
       from jsonb_array_elements(fleet) with ordinality f(x,n)
       cross join lateral (select proguard_private.mary_public_question_normalize(split_part(x->>'label',' · ',1)) as vessel_name) vn
       where char_length(vessel_name)>=3 and position(' '||vessel_name||' ' in ' '||regexp_replace(s,'[,;!]',' ','g')||' ')>0;
    end if;
    if chosen is null then
     pending:='launch';
     needs:=false;
     select string_agg(n::text||'. '||(x->>'label'),E'\n' order by n) into menu
       from jsonb_array_elements(fleet) with ordinality f(x,n) where n between page_no*5+1 and page_no*5+5;
     reply:=E'🚜🪝 *Descida de embarcação*\n\nQual das suas embarcações você quer que a equipe prepare? 😊\n\n'
       ||menu||E'\n\nResponda com o número da embarcação.'
       ||case when total>page_no*5+5 then E'\nEnvie *mais* para ver as próximas.' else '' end
       ||case when page_no>0 then E'\nEnvie *voltar* para ver as anteriores.' else '' end;
    else
     selected_vessel:=(fleet->(chosen-1)->>'id')::uuid;
     if d is not null and launch_minutes is not null and d+make_time(launch_minutes/60,launch_minutes%60,0)<=local_now then
      reply:='Esse horário já passou. Para qual dia e horário você deseja a descida?'; d:=null; launch_minutes:=null; pending:='launch'; needs:=false;
     elsif d is not null and launch_minutes is not null then
      pending:=null;
      registered:=proguard_private.mary_customer_request_launch(t.id, selected_vessel, ((d + make_time(launch_minutes/60, launch_minutes%60, 0)) at time zone 'America/Fortaleza'));
      reply:=registered;
      needs:=registered like '🟢%' or registered like '🟡%';
     else
      pending:='launch'; needs:=false;
      reply:='🛥️ *'||(fleet->(chosen-1)->>'label')||E'*\n\n'
       ||case when d is null then 'Para qual dia e horário você deseja a descida?' else 'Qual horário você prefere para a descida '||date_label||'?' end
       ||' A equipe vai conferir a solicitação.';
     end if;
    end if;
   end if;
  elsif topic='licensing' then reply:='Vou consultar a equipe sobre a habilitação náutica. Você procura Arrais-Amador ou Motonauta?';
  else reply:='Vou verificar sua solicitação com a equipe responsável pela sua embarcação.';end if;
 elsif s~'(\m(agora|nesse momento)\M)' and s~'\m(aberto|aberta|funcionando|abre|fecha|funciona)\M' and s!~'(restaurante|late ?28|pousada|hospedagem|jet[ -]?ski)' and exists(select 1 from proguard_private.mary_public_kb kb where kb.topic='horarios' and kb.enabled and kb.answer like '%terça a sexta, 9h às 17h; sábado, 9h às 19h; domingo, 9h às 18h. Segunda-feira, fechada.%') then
  h:=extract(isodow from local_now);close_h:=case h when 6 then 19 when 7 then 18 else 17 end;
  reply:=case when h=1 then 'Hoje é segunda-feira e a marina fica fechada no horário regular. Abrimos amanhã às 9h.' when local_now::time<time '09:00' then 'Ainda não. Pelo horário regular, abrimos hoje às 9h.' when local_now::time<make_time(close_h,0,0) then 'Sim! Pelo nosso horário regular, estamos abertos agora até as '||close_h||'h.' else 'Pelo horário regular, já encerramos por hoje.' end;
  reply:=reply||' Em feriados ou datas especiais, o horário pode mudar.';topic:='hours';
 elsif s~'^(oi|ola|bom dia|boa tarde|boa noite)( mary)?$' then topic:='greeting';reply:=coalesce(greeting,case when extract(hour from local_now)<12 then 'Bom dia!' when extract(hour from local_now)<18 then 'Boa tarde!' else 'Boa noite!' end)||case when recently_introduced then ' Em que posso te ajudar?' else ' Sou a Mary, da Marina ProGuard. Como posso te ajudar?' end;
 if prev.topic in ('jetski','boat','lodging','events','restaurant','fuel','maintenance','launch','ascent','licensing','owner_support') then topic:=prev.topic;subject:=prev.service_subject;d:=case when prev.service_date>=today then prev.service_date end;duration:=prev.duration_minutes;party_size:=prev.party;reply:=coalesce(greeting,'Olá!')||' Pode continuar, estou te acompanhando.';end if;
 else
  select m.topic into kb_topic from proguard_private.mary_public_match(i.message_text) m;
  explicit_topic:=case when kb_topic='jetski' then 'jetski' when kb_topic in ('passeios','perola_valor','perola','valentina','viva_vida','jean_mermoz','refugio') and s~'(valor|preco|quanto|custa|reserv|alug|loca|dispon)' then 'boat' when kb_topic='hospedagem_valor' then 'lodging' when kb_topic='eventos' and s~'(valor|preco|quanto|custa|reserv|orcamento|dispon|quero|gostaria)' then 'events' when kb_topic='restaurante' and s~'(reserv|mesa)' then 'restaurant' else null end;
  -- Normalize spoken quantities only for a public booking. Never reinterpret
  -- vessel selection numbers or a clock time as a booking duration.
  if prev.topic in ('jetski','boat','lodging','events','restaurant') then
   s:=regexp_replace(s,'\m(um|uma) (hora|pessoa|convidado)\M','1 \2');
   s:=regexp_replace(s,'\m(dois|duas) (horas|pessoas|convidados)\M','2 \2');
   s:=regexp_replace(s,'\mtres (horas|pessoas|convidados)\M','3 \1');
   s:=regexp_replace(s,'\mquatro (horas|pessoas|convidados)\M','4 \1');
  end if;
  if explicit_topic is not null then
   topic:=explicit_topic; subject:=kb_topic;
  elsif prev.topic in ('jetski','boat','lodging','events','restaurant') and
    s~'^(e |entao |vai ser |seremos |somos |para |pra |por )?(hoje|amanha|depois de amanha|[0-9]{1,3} *(h|horas?|pessoas?|convidados?|minutos?))( por favor)?$' then
   topic:=prev.topic;
  elsif prev.topic in ('jetski','boat','lodging','events','restaurant') and (s~'^(hoje|amanha|depois de amanha|para hoje|pra hoje|para amanha|pra amanha|sim|isso|esse|essa|isso mesmo|quanto|quanto custa|quanto fica|qual o valor|qual valor|qual o preco|e o valor|e o preco|[0-9]{1,3}([ ]*(h|hora|horas|minutos?|pessoas?|convidados?))?)$' or s~'^([0-9]{1,2}/[0-9]{1,2}(/[0-9]{4})?)$') then topic:=prev.topic;
  elsif kb_topic is not null then return null;
  elsif s in ('e o valor','e o preco','quanto custa','qual o preco','qual o valor','quanto fica') then
   topic:='owner_support'; reply:='De qual serviço você quer saber o valor?';
  elsif s in ('obrigado','obrigada','valeu','muito obrigado','muito obrigada') then topic:='greeting'; reply:='Por nada! Se precisar, estou por aqui.';
  elsif s in ('ajuda','menu','opcoes','o que voce faz') and proguard_private.mary_owned_fleet(t.id) is not null then topic:='owner_support'; reply:=proguard_private.mary_customer_help(t.id); needs:=false;
  else return null;end if;
  -- A different boat or an explicit new request starts with empty slots.
  if topic=prev.topic and explicit_topic is null then
   subject:=prev.service_subject;
   if prev.service_date>=today then d:=prev.service_date;end if;
   duration:=prev.duration_minutes; party_size:=prev.party;
  end if;
  if s~'\mdepois de amanha\M' then d:=today+2;elsif s~'\mamanha\M' then d:=today+1;elsif s~'\mhoje\M' then d:=today;else
   parts:=regexp_match(s,'\m([0-9]{1,2})/([0-9]{1,2})(/([0-9]{4}))?\M');
   if parts is not null then begin d:=make_date(coalesce(parts[4]::int,extract(year from today)::int),parts[2]::int,parts[1]::int);if d<today and parts[4] is null then d:=make_date(extract(year from today)::int+1,parts[2]::int,parts[1]::int);end if;if d<today then d:=null;end if;exception when others then d:=null;end;end if;
  end if;
  if s~'\mas [0-9]{1,2} *(h|hora|horas)\M' then parts:=null;
  else parts:=regexp_match(s,'\m([0-9]{1,2})[ ]*(h|hora|horas)\M');end if;
  if parts is not null and parts[1]::int between 1 and 24 then duration:=parts[1]::int*60;end if;
  parts:=regexp_match(s,'\m([0-9]{1,3})[ ]*(min|minuto|minutos)\M');
  if parts is not null and parts[1]::int between 1 and 999 then duration:=parts[1]::int;end if;
  parts:=regexp_match(s,'\m([0-9]{1,3})[ ]*(pessoa|pessoas|convidado|convidados)\M');
  if parts is not null and parts[1]::int between 1 and 500 then party_size:=parts[1]::int;end if;
  if s~'^[1-9][0-9]{0,2}$' and prev.topic=topic and d is not null and party_size is null
     and topic in ('boat','lodging','restaurant','events') then
   if s::int<=500 then party_size:=s::int;end if;
  end if;
  date_label:=case when d=today then 'hoje' when d=today+1 then 'amanhã' else to_char(d,'DD/MM/YYYY') end;
  if subject is not null and explicit_topic is null and s~'^(e )?(quanto custa|quanto fica|qual o preco|qual o valor|qual valor|o preco|o valor)$' then
   select kb.answer into reply from proguard_private.mary_public_kb kb
     where kb.topic=subject and kb.enabled and kb.answer~*'(R\$|\mreais\M|gratuit|sem custo)';
   if reply is null then
    needs:=true; reply:='Preciso confirmar o valor atual desse serviço com a equipe.';
   end if;
  elsif topic in ('owner_support','greeting') then
   null;
  elsif topic='jetski' then
   select kb.answer into jetski_info from proguard_private.mary_public_kb kb where kb.topic='jetski' and kb.enabled;
   if jetski_info is null then
    reply:='Vou consultar a equipe para confirmar as condições da locação de jet ski.';needs:=true;
   elsif duration is not null and duration<60 then
    reply:=jetski_info||' Pode ser por uma hora?';duration:=null;
   elsif d is null then
    reply:=case when prev.topic='jetski' and s!~'(valor|preco|quanto|custa)' then 'Para qual dia você quer alugar?' else jetski_info||' Para qual dia você quer alugar?' end;
   elsif duration is null then
    reply:=case when prev.topic='jetski' then 'Para '||date_label||', você quer alugar por uma hora ou por mais tempo?' else jetski_info||' Para '||date_label||', você quer alugar por uma hora ou por mais tempo?' end;
   else
    reply:=case when prev.topic='jetski' then '' else jetski_info||' ' end||'Entendi: para '||date_label||', por '||case when duration%60=0 then (duration/60)::text||case when duration=60 then ' hora' else ' horas' end else duration::text||' minutos' end||'. Vou encaminhar a consulta para confirmar a disponibilidade.';needs:=true;
   end if;
  else
   reply:=case topic when 'boat' then 'Sobre o passeio de barco: ' when 'lodging' then 'Sobre a hospedagem: ' when 'events' then 'Sobre o evento: ' else 'Sobre a reserva no restaurante: ' end;
   if d is null then
    if kb_topic in ('perola_valor','hospedagem_valor') then
     select kb.answer into reply from proguard_private.mary_public_kb kb where kb.topic=kb_topic and kb.enabled;
     reply:=coalesce(reply,'Preciso confirmar a tarifa com a equipe.')||' Quais datas você tem em mente?';
    else reply:=reply||'qual data você tem em mente?'; end if;
   elsif party_size is null then reply:=reply||'para '||date_label||', quantas pessoas serão?';
   else reply:=reply||'para '||date_label||', com '||party_size||' pessoa(s). Vou encaminhar a consulta para confirmar disponibilidade e valores.';needs:=true;end if;
  end if;
 end if;
 if greeting is not null and left(reply,char_length(greeting))<>greeting then reply:=greeting||' '||reply;end if;
 insert into proguard_private.mary_contextual_turns(inbox_id,thread_id,topic,service_date,duration_minutes,party,reply,needs_review,event_at,launch_vessel,launch_fingerprint,launch_page,launch_minutes,pending_service,service_subject) values(i.id,t.id,topic,d,duration,party_size,reply,needs,i.provider_event_at,selected_vessel,fingerprint,case when menu is not null then page_no end,case when topic='launch' then launch_minutes end,case when menu is not null or pending='offer_fuel' or (topic='launch' and selected_vessel is not null) then pending end,subject);
 return reply;
end;
$function$;

CREATE OR REPLACE FUNCTION proguard_private.mary_semantic_render(p_inbox uuid, p_thread uuid)
 RETURNS text
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare j proguard_private.mary_semantic_jobs%rowtype;fact text;ask text;answer text;
begin
 if not proguard_private.mary_semantic_allowed(p_inbox) then return null;end if;
 if not exists(select 1 from proguard_private.channel_inbox i join proguard_private.mary_threads t on (t.channel,t.account_ref,t.recipient_ref,t.sender_ref,t.department_id)=(i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref,i.department_id) where i.id=p_inbox and t.id=p_thread and t.state='review_only') then return null;end if;
 -- The model has at most 24 hours of history. Prefer the structured ERP
 -- turn when a booking already has a public service subject.
 if exists(select 1 from proguard_private.mary_contextual_turns ct
    where ct.thread_id=p_thread and ct.inbox_id=p_inbox and ct.service_subject is not null)
 then return null;end if;
 select * into j from proguard_private.mary_semantic_jobs where inbox_id=p_inbox and state='ready';
 if not found then return null;end if;
 if j.fact_topic is not null then select k.answer into fact from proguard_private.mary_public_kb k where k.topic=j.fact_topic and k.enabled and encode(sha256(convert_to(k.answer,'UTF8')),'hex')=j.fact_hash;if not found then return null;end if;end if;
 ask:=case j.question when 'service' then 'Qual serviço você procura?' when 'date' then 'Para qual dia?' when 'duration' then 'Por quanto tempo?' when 'party' then 'Quantas pessoas?' when 'vessel' then 'Qual é o nome da embarcação?' when 'details' then 'Pode me contar um pouco mais do que precisa?' when 'time' then 'Qual horário você prefere?' when 'dates_party' then 'Qual data e quantas pessoas?' else '' end;
 answer:=case when j.action='handoff' then concat_ws(E'\n\n',fact,case j.goal when 'booking' then 'Vou verificar a disponibilidade com nossa equipe.' when 'fuel' then 'Vou confirmar com a equipe se conseguimos abastecer sua embarcação.' when 'maintenance' then 'Vou consultar nossa equipe sobre a manutenção.' when 'owner_service' then 'Vou verificar essa solicitação com nossa equipe náutica.' when 'licensing' then 'Vou consultar a equipe sobre a habilitação náutica.' when 'sales' then 'Vou confirmar as condições com nossa equipe comercial.' else 'Vou consultar nossa equipe para confirmar essa informação.' end) when j.action='clarify' then coalesce(fact,'') else fact end;
 if ask<>'' and (answer is null or right(trim(answer),1)<>'?') then answer:=concat_ws(E'\n\n',nullif(answer,''),ask);end if;
 if char_length(trim(coalesce(answer,''))) not between 1 and 1500 then return null;end if;
 return trim(answer);
end;$function$;
