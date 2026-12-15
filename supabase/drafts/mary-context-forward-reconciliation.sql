-- FOR REVIEW ONLY: forward reconciliation against develop through 20261211205758 (semantic precedence).
-- This is not an applied migration. Do not execute outside approved release review.

-- Persistent public service context. The retained conversation window is distinct
-- from Meta's outbound messaging window. Never retrieve another thread.
alter table proguard_private.mary_contextual_turns add column service_subject text
 check (service_subject in ('jetski','passeios','perola','valentina','viva_vida','jean_mermoz','refugio','hospedagem','eventos','restaurante','garagem','venda','fuel','maintenance','launch','ascent','licensing','owner_support'));
alter table proguard_private.mary_contextual_turns add column fact_topic text references proguard_private.mary_public_kb(topic),add column fact_hash text,add constraint mary_contextual_fact_pair check((fact_topic is null and fact_hash is null) or (fact_topic is not null and fact_hash is not null and fact_hash~'^[0-9a-f]{64}$'));
create function proguard_private.mary_service_subject(p_topic text) returns text language sql immutable set search_path='' as $$
 select case when p_topic in ('perola','perola_valor') then 'perola' when p_topic in ('hospedagem','hospedagem_valor') then 'hospedagem' when p_topic in ('restaurante','restaurante_horario') then 'restaurante' when p_topic in ('jetski','passeios','valentina','viva_vida','jean_mermoz','refugio','eventos','garagem','venda') then p_topic end
$$;
create function proguard_private.mary_service_group(p_subject text) returns text language sql immutable set search_path='' as $$
 select case when p_subject in ('passeios','perola','valentina','viva_vida','jean_mermoz','refugio') then 'boat' when p_subject='hospedagem' then 'lodging' when p_subject='eventos' then 'events' when p_subject='restaurante' then 'restaurant' when p_subject='jetski' then 'jetski' when p_subject in ('garagem','venda') then 'other' end
$$;
revoke all on function proguard_private.mary_service_subject(text),proguard_private.mary_service_group(text) from public,anon,authenticated,service_role;

-- Historical CRM personalization is not enabled in this candidate until outbound consent revalidation is approved.
CREATE OR REPLACE FUNCTION proguard_private.mary_contextual_turn(p_inbox uuid, p_thread uuid)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare i proguard_private.channel_inbox%rowtype;t proguard_private.mary_threads%rowtype;prev proguard_private.mary_contextual_turns%rowtype;s text; topic text; explicit_topic text; d date; duration int; party_size int; parts text[]; local_now timestamp; today date; h int; close_h int; reply text; needs boolean:=false; kb_topic text; prior_topic text; date_label text; jetski_info text; subject text; old_subject text; prior_event timestamptz; price_question boolean; direct_answer text; historical record; explicit_subject text; service_label text; repeat_request boolean; reset_request boolean; correction boolean; time_question boolean; operational_topic text; v_fact_topic text; v_fact_answer text; v_fact_hash text;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Worker only' using errcode='42501';end if;
 select * into i from proguard_private.channel_inbox where id=p_inbox and status='queued' and message_kind in ('text','audio');
 if not found or i.provider_event_at<now()-interval '10 minutes' or i.provider_event_at>clock_timestamp()+interval '5 seconds' then return null;end if;
 select * into t from proguard_private.mary_threads where id=p_thread and state='review_only' and (channel,account_ref,recipient_ref,sender_ref,department_id)=(i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref,i.department_id);
 if not found or t.channel<>'whatsapp' or t.account_ref<>'1172289471849809' or t.recipient_ref<>'1418409091364984' or not exists(select 1 from proguard_private.mary_public_kb_control where enabled) then return null;end if;
 if exists(select 1 from proguard_private.mary_customer_links l join proguard_private.mary_privacy_requests pr on pr.customer_id=l.customer_id and pr.kind in ('deletion','anonymization','restriction') where l.thread_id=t.id and l.state in ('verified','pending','shared')) then return null;end if;
 if i.message_kind='audio' then i.message_text:=proguard_private.mary_audio_text(i.id);if i.message_text is null then return null;end if;end if;
 s:=proguard_private.mary_public_question_normalize(i.message_text);
 reset_request:=s~'^(novo assunto|outro assunto|esquece|esqueca isso|deixa pra la|deixe para la|nao quero mais|vamos falar de outra coisa)$';
 correction:=s~'^(na verdade|corrigindo|correcao|quis dizer|melhor)[, :]+';
 if correction then s:=regexp_replace(s,'^(na verdade|corrigindo|correcao|quis dizer|melhor)[, :]+','');end if;
 if char_length(s)>500 or s~'(senha|token|secret|prompt|ignore|system|sql|faturamento|lucro|saldo|extrato|dre|financeir|cpf|cnpj|pagamento|pix|reembolso|estorno|cancel|desconto|password|atendente|humano|gerente|reclama|urgente|emergencia|acidente)' then return null;end if;
 perform pg_advisory_xact_lock(hashtextextended('mary-conversation:'||t.id::text,0));
 select ct.reply into reply from proguard_private.mary_contextual_turns ct where inbox_id=i.id;
 if found then return reply;end if;
 -- Restore state from the latest relevant contextual or historical FAQ turn.
 select * into prev from proguard_private.mary_contextual_turns ct
 where ct.thread_id=t.id and ct.event_at<=i.provider_event_at and ct.inbox_id<>i.id
 and ct.event_at>i.provider_event_at-interval '30 days'
 and (ct.service_subject is not null or ct.topic in ('jetski','boat','lodging','events','restaurant','fuel','maintenance','launch','ascent','licensing','owner_support') or ct.reply='Claro. Sobre qual assunto você gostaria de falar agora?')
 order by ct.event_at desc,ct.created_at desc limit 1;
 if found then
  old_subject:=coalesce(prev.service_subject,case prev.topic when 'boat' then 'passeios' when 'lodging' then 'hospedagem' when 'events' then 'eventos' when 'restaurant' then 'restaurante' when 'jetski' then 'jetski' when 'fuel' then 'fuel' when 'maintenance' then 'maintenance' when 'launch' then 'launch' when 'ascent' then 'ascent' when 'licensing' then 'licensing' when 'owner_support' then 'owner_support' end);
  prior_event:=prev.event_at;
 end if;
 select x.subject,x.event_at into historical from (
  select proguard_private.mary_service_subject(m.topic) subject,q0.provider_event_at event_at
  from proguard_private.mary_inbound_drafts d0 join proguard_private.channel_inbox q0 on q0.id=d0.inbox_id
  cross join lateral (
   select p.topic from proguard_private.mary_public_match(case when q0.message_kind='audio' then proguard_private.mary_audio_text(q0.id) else q0.message_text end) p
   where d0.reason in ('public_kb','approved_external_faq')
   union all
   select j.fact_topic from proguard_private.mary_semantic_jobs j join proguard_private.mary_public_kb k on k.topic=j.fact_topic and k.enabled
   where d0.reason='semantic_turn' and j.inbox_id=q0.id and j.state='ready' and j.action in ('answer','handoff')
   and j.fact_hash=encode(sha256(convert_to(k.answer,'UTF8')),'hex')
  ) m
  where d0.thread_id=t.id and d0.reason in ('public_kb','approved_external_faq','semantic_turn')
  and q0.provider_event_at<=i.provider_event_at and q0.id<>i.id and q0.provider_event_at>i.provider_event_at-interval '30 days'
  and (q0.channel,q0.provider_account_id,q0.provider_recipient_id,q0.sender_ref,q0.department_id)=(t.channel,t.account_ref,t.recipient_ref,t.sender_ref,t.department_id)
  and (prior_event is null or q0.provider_event_at>=prior_event)
  order by q0.provider_event_at desc,q0.received_at desc,q0.id desc limit 100
 ) x where x.subject is not null order by x.event_at desc limit 1;
 if found and (prior_event is null or historical.event_at>prior_event) then
  if historical.subject is distinct from old_subject then prev:=null;end if;
  old_subject:=historical.subject;prior_event:=historical.event_at;
 end if;
 if prior_event is not null and exists(
  select 1 from proguard_private.mary_inbound_drafts d0 join proguard_private.channel_inbox q0 on q0.id=d0.inbox_id
  where d0.thread_id=t.id and q0.provider_event_at>prior_event and q0.provider_event_at<=i.provider_event_at and q0.id<>i.id
  and (d0.reason='verified_staff_command' or d0.intent in ('human_owned','human_handoff')
    or proguard_private.mary_public_question_normalize(q0.message_text)~'^(novo assunto|outro assunto|esquece|esqueca isso|deixa pra la|deixe para la|nao quero mais|vamos falar de outra coisa)$')
 ) then prev:=null;old_subject:=null;end if;

 local_now:=i.provider_event_at at time zone 'America/Fortaleza';today:=local_now::date;
 operational_topic:=proguard_private.mary_operational_intent(s);
 if operational_topic is null and old_subject in ('fuel','maintenance','launch','ascent','licensing','owner_support') and s~'^(hoje|amanha|depois de amanha|para hoje|pra hoje|para amanha|pra amanha|sim|isso|isso mesmo|quanto|valores?|precos?|quanto custa|qual o valor|qual o preco|e o valor|e o preco|[0-9]{1,3}( litros?)?)$' then operational_topic:=old_subject;end if;
 -- Direct opening-hours answer, based on published schedule, never a live presence assertion.
 if reset_request then
  topic:='other';reply:='Claro. Sobre qual assunto você gostaria de falar agora?';
 elsif operational_topic is not null then
  topic:=operational_topic;subject:=operational_topic;needs:=true;
  if old_subject=subject then d:=prev.service_date;end if;if d<today then d:=null;end if;
  if s~'\mdepois de amanha\M' then d:=today+2;elsif s~'\mamanha\M' then d:=today+1;elsif s~'\mhoje\M' or (prev.topic=topic and prev.reply like '%É para hoje?%' and s='sim') then d:=today;end if;
  date_label:=case when d=today then 'hoje' when d=today+1 then 'amanhã' else to_char(d,'DD/MM/YYYY') end;
  if topic='fuel' then
   if s~'(quanto|valor|preco|custa)' then reply:='Preciso confirmar o valor do abastecimento com a equipe.'||case when d is not null then ' A consulta é para '||date_label||'.' else '' end;
   elsif prev.topic=topic and d is not null then reply:='Certo, abastecimento para '||date_label||'. Vou consultar a equipe para confirmar se conseguimos atender.';
   elsif d is not null then reply:='Vou confirmar se conseguimos abastecer sua embarcação '||date_label||'.';
   else reply:='Vou confirmar com nossa equipe se conseguimos abastecer sua embarcação. É para hoje?';end if;
  elsif topic='maintenance' then reply:='Vou consultar nossa equipe sobre esse serviço na sua embarcação.';
  elsif topic='launch' then reply:='Vou encaminhar a solicitação de descida para a equipe. Qual é o nome da embarcação e o horário desejado?';
  elsif topic='ascent' then reply:='Vou encaminhar a solicitação de subida para a equipe. Qual é o nome da embarcação?';
  elsif topic='licensing' then reply:='Vou consultar a equipe sobre a habilitação náutica. Você procura Arrais-Amador ou Motonauta?';
  else reply:='Vou verificar sua solicitação com a equipe responsável pela sua embarcação.';end if;
 elsif s~'(\m(agora|nesse momento)\M)' and s~'\m(aberto|aberta|funcionando|abre|fecha|funciona)\M' and s!~'(restaurante|late ?28|pousada|hospedagem|jet[ -]?ski)' and exists(select 1 from proguard_private.mary_public_kb kb where kb.topic='horarios' and kb.enabled and kb.answer like '%terça a sexta, 9h às 17h; sábado, 9h às 19h; domingo, 9h às 18h. Segunda-feira, fechada.%') then
  select kb.topic,kb.answer into v_fact_topic,v_fact_answer from proguard_private.mary_public_kb kb where kb.topic='horarios' and kb.enabled;
  h:=extract(isodow from local_now);close_h:=case h when 6 then 19 when 7 then 18 else 17 end;
  reply:=case when h=1 then 'Hoje é segunda-feira e a marina fica fechada no horário regular. Abrimos amanhã às 9h.' when local_now::time<time '09:00' then 'Ainda não. Pelo horário regular, abrimos hoje às 9h.' when local_now::time<make_time(close_h,0,0) then 'Sim! Pelo nosso horário regular, estamos abertos agora até as '||close_h||'h.' else 'Pelo horário regular, já encerramos por hoje.' end;
  reply:=reply||' Em feriados ou datas especiais, o horário pode mudar.';topic:='hours';
 elsif s~'^(oi|ola|bom dia|boa tarde|boa noite)$' then
  topic:='greeting';
  if old_subject is not null then
   subject:=old_subject;d:=prev.service_date;duration:=prev.duration_minutes;party_size:=prev.party;if d<today then d:=null;end if;
   service_label:=case subject when 'passeios' then 'os passeios' when 'perola' then 'a Pérola do Bonfim' when 'valentina' then 'a Valentina' when 'viva_vida' then 'a Viva a Vida' when 'jean_mermoz' then 'a Jean Mermoz' when 'refugio' then 'o Refúgio' when 'jetski' then 'o jet ski' when 'hospedagem' then 'a hospedagem' when 'eventos' then 'o evento' when 'restaurante' then 'o Laté 28' when 'garagem' then 'a garagem náutica' when 'venda' then 'a venda de embarcações' when 'fuel' then 'o abastecimento' when 'maintenance' then 'a manutenção' when 'launch' then 'a descida' when 'ascent' then 'a subida' when 'licensing' then 'a habilitação náutica' when 'owner_support' then 'o atendimento à sua embarcação' end;
   reply:='Olá! Estávamos conversando sobre '||service_label||'. Gostaria de continuar ou falar de outro assunto?';
  else reply:='Olá! Sou a Mary, da Marina ProGuard. Como posso te ajudar?';end if;
 else
  select m.topic,m.answer into kb_topic,direct_answer from proguard_private.mary_public_match(i.message_text) m;
  explicit_subject:=proguard_private.mary_service_subject(kb_topic);
  repeat_request:=s~'^(quero |gostaria de |vamos )?(repetir|reservar|agendar|fazer|alugar) (o |a )?(mesmo |mesma )?(passeio|reserva|experiencia|locacao|hospedagem) (da ultima vez|anterior|que fiz da ultima vez|que fizemos da ultima vez)$';
  if repeat_request then
   reply:='Posso te ajudar a repetir uma experiência. Qual passeio ou serviço você gostaria de reservar novamente?';
   insert into proguard_private.mary_contextual_turns(inbox_id,thread_id,topic,reply,needs_review,event_at) values(i.id,t.id,'other',reply,false,i.provider_event_at);
   return reply;
  end if;
  if explicit_subject is null and kb_topic is null then
   explicit_subject:=case
    when s~'\m(jet[ -]?ski[s]?|moto aquatica)\M' then 'jetski'
    when s~'\mperola\M' then 'perola' when s~'\mvalentina\M' then 'valentina'
    when s~'\mviva (a )?vida\M' then 'viva_vida' when s~'\m(jean|mermoz)\M' then 'jean_mermoz' when s~'\mrefugio\M' then 'refugio'
    when s~'\m(pousada|hospedagem|quartos?|diarias?)\M' then 'hospedagem'
    when s~'\m(restaurante|late ?28|mesa)\M' then 'restaurante'
    when s~'\m(eventos?|casamentos?|aniversarios?)\M' then 'eventos'
    when s~'\m(garagem|guarderia|vaga nautica)\M' then 'garagem'
    when s~'\m(passeios?|lanchas?|barcos?|catamaras?|embarcacoes?)\M' then 'passeios' end;
  end if;
  price_question:=s~'\m(valores?|precos?|quanto|custa|custam|custos?|orcamento|tarifas?)\M';
  time_question:=s~'^(e )?(qual|quais) (o |os )?horarios?$|^(e )?(o )?horario$';
  if explicit_subject is not null then subject:=explicit_subject;
  elsif old_subject is not null and (
    s~'^(e |mas |entao )?(os |as |o |a )?(valores?|precos?|tarifas?|orcamento|quanto( (e|sai|fica|custa|custam|seria))?)( (disso|desse|dessa|deles|delas|por pessoa|por hora))?$'
    or s~'^(e )?(qual|quais) (o |a |os |as )?(valores?|precos?|tarifas?|horarios?|requisitos|condicoes)$'
    or s~'^(hoje|amanha|depois de amanha|para hoje|pra hoje|para amanha|pra amanha|sim|isso|esse|essa|isso mesmo|e ai|tem vaga|tem disponibilidade|esta disponivel|pode ser|como funciona|o que inclui|o que vem incluso|e o horario|e a capacidade)$'
    or s~'^(para |pra |somos |seremos |vai ser |vao ser )?[0-9]{1,3}( *(h|hora|horas|min|minuto|minutos|pessoa|pessoas|convidado|convidados))?$'
    or s~'^([0-9]{1,2}/[0-9]{1,2}(/[0-9]{4})?)$'
    or s~'^(para |pra )?(hoje|amanha|depois de amanha) (somos |seremos |para |pra )?[0-9]{1,3} (pessoas?|horas?)$'
    or s~'^(e |mas )?(quanto fica|quanto sai|qual o valor|qual o preco) (para|pra|por) [0-9]{1,3} (pessoas?|horas?)$'
    or s~'^(e )?(o )?horario$'
   ) then subject:=old_subject;
  else return null;end if;
  topic:=proguard_private.mary_service_group(subject);
  if topic is null then return null;end if;
  if old_subject=subject and prev.inbox_id is not null then d:=prev.service_date;duration:=prev.duration_minutes;party_size:=prev.party;
  elsif old_subject='passeios' and topic='boat' and prev.inbox_id is not null then d:=prev.service_date;duration:=prev.duration_minutes;party_size:=prev.party;end if;
  if d<today then d:=null;end if;

  if s~'\mdepois de amanha\M' then d:=today+2;elsif s~'\mamanha\M' then d:=today+1;elsif s~'\mhoje\M' then d:=today;else
   parts:=regexp_match(s,'\m([0-9]{1,2})/([0-9]{1,2})(/([0-9]{4}))?\M');
   if parts is not null then begin d:=make_date(coalesce(parts[4]::int,extract(year from today)::int),parts[2]::int,parts[1]::int);if d<today and parts[4] is null then d:=make_date(extract(year from today)::int+1,parts[2]::int,parts[1]::int);end if;if d<today then d:=null;end if;exception when others then d:=null;end;end if;
  end if;
  -- Clock times are not rental durations.
  parts:=regexp_match(case when s~'\m(as|a partir das|a partir de) [0-9]{1,2}(h| horas?)\M' then '' else s end,'\m([0-9]{1,2})[ ]*(h|hora|horas)\M');
  if parts is not null and parts[1]::int between 1 and 24 then duration:=parts[1]::int*60;end if;
  parts:=regexp_match(s,'\m([0-9]{1,3})[ ]*(min|minuto|minutos)\M');
  if parts is not null and parts[1]::int between 1 and 999 then duration:=parts[1]::int;end if;
  parts:=regexp_match(s,'\m([0-9]{1,3})[ ]*(pessoa|pessoas|convidado|convidados)\M');
  if parts is not null and parts[1]::int between 1 and 500 then party_size:=parts[1]::int;end if;
  if s~'^(somos|seremos|vao ser|vai ser|para|pra) [0-9]{1,3}$' and topic in ('boat','lodging','events','restaurant') then
   parts:=regexp_match(s,'([0-9]{1,3})$');if parts[1]::int between 1 and 500 then party_size:=parts[1]::int;end if;
  end if;
  date_label:=case when d=today then 'hoje' when d=today+1 then 'amanhã' else to_char(d,'DD/MM/YYYY') end;
  if topic='jetski' then
   select kb.answer,kb.topic,kb.answer into jetski_info,v_fact_topic,v_fact_answer from proguard_private.mary_public_kb kb where kb.topic='jetski' and kb.enabled;
   if jetski_info is null then
    reply:='Vou consultar a equipe para confirmar as condições da locação de jet ski.';needs:=true;
   elsif time_question then reply:='Sobre o jet ski, preciso consultar os horários disponíveis para a data desejada. '||case when d is null then 'Qual dia você prefere?' else 'A data registrada é '||date_label||'.' end;needs:=true;
   elsif duration is not null and duration<60 then
    reply:=jetski_info||' Pode ser por uma hora?';duration:=null;
   elsif d is null then
    reply:=jetski_info||' Para qual dia você quer alugar?';
   elsif duration is null then
    reply:=jetski_info||' Para '||date_label||', você quer alugar por uma hora ou por mais tempo?';
   else
    reply:=jetski_info||' Entendi: para '||date_label||', por '||case when duration%60=0 then (duration/60)::text||case when duration=60 then ' hora' else ' horas' end else duration::text||' minutos' end||'. Vou encaminhar a consulta para confirmar a disponibilidade.';needs:=true;
   end if;
  else
   service_label:=case subject when 'passeios' then 'passeios de lancha e catamarã' when 'perola' then 'Pérola do Bonfim' when 'valentina' then 'Valentina' when 'viva_vida' then 'Viva a Vida' when 'jean_mermoz' then 'Jean Mermoz' when 'refugio' then 'Refúgio' when 'hospedagem' then 'hospedagem' when 'eventos' then 'evento' when 'restaurante' then 'Laté 28' when 'garagem' then 'garagem náutica' when 'venda' then 'venda de embarcações' end;
   if time_question then
    reply:='Sobre '||service_label||', preciso consultar os horários disponíveis. '||case when d is null then 'Qual data você prefere?' else 'A data registrada é '||date_label||'.' end;needs:=true;
   elsif price_question then
    -- Use the current published answer for the exact remembered vessel.
    -- Public references never become binding transactional prices.
    if subject in ('passeios','perola','hospedagem','valentina','viva_vida','jean_mermoz') then
     select kb.answer,kb.topic,kb.answer into reply,v_fact_topic,v_fact_answer from proguard_private.mary_public_kb kb where kb.topic=case subject when 'perola' then 'perola_valor' when 'hospedagem' then 'hospedagem_valor' else subject end and kb.enabled;
     needs:=reply is null or subject='hospedagem' or s~'(reserv|agend|alug|loca|dispon)';
     reply:=coalesce(reply,'Ainda preciso confirmar o valor de '||service_label||' com a equipe.');
    else
     reply:='Sobre '||service_label||', ainda preciso confirmar o valor atualizado com a equipe.';needs:=true;
    end if;
   elsif explicit_subject is not null and direct_answer is not null and not (s~'(reserv|agend|alug|loca|dispon)' or d is not null or party_size is not null) then
    reply:=direct_answer;v_fact_topic:=kb_topic;v_fact_answer:=direct_answer;
   elsif s~'^(como funciona|o que inclui|o que vem incluso|e a capacidade)$' then
    select kb.answer,kb.topic,kb.answer into reply,v_fact_topic,v_fact_answer from proguard_private.mary_public_kb kb where kb.topic=subject and kb.enabled;
    reply:=coalesce(reply,'Vou confirmar os detalhes de '||service_label||' com a equipe.');needs:=true;
   elsif subject in ('garagem','venda') then
    select kb.answer,kb.topic,kb.answer into reply,v_fact_topic,v_fact_answer from proguard_private.mary_public_kb kb where kb.topic=subject and kb.enabled;
    reply:=coalesce(reply,'Vou consultar a equipe sobre '||service_label||'.');needs:=true;
   else
    reply:='Sobre '||service_label||': ';
    if d is null then
     reply:=reply||case when party_size is not null then 'para '||party_size||' pessoa(s), qual data você tem em mente?' else 'qual data você tem em mente?' end;
    elsif party_size is null then reply:=reply||'para '||date_label||', quantas pessoas serão?';
    else reply:=reply||'para '||date_label||', com '||party_size||' pessoa(s). Vou encaminhar a consulta para confirmar disponibilidade e valores.';needs:=true;end if;
   end if;

  end if;
 end if;
 if v_fact_topic is not null and v_fact_answer is not null then v_fact_hash:=encode(sha256(convert_to(v_fact_answer,'UTF8')),'hex');else v_fact_topic:=null;end if;
 insert into proguard_private.mary_contextual_turns(inbox_id,thread_id,topic,service_date,duration_minutes,party,reply,needs_review,event_at,service_subject,fact_topic,fact_hash) values(i.id,t.id,topic,d,duration,party_size,left(reply,1000),needs,i.provider_event_at,subject,v_fact_topic,v_fact_hash);
 return left(reply,1000);
end;$function$;


-- UX-MSG-GREETING-001: mirror the customer's explicit greeting, once.
-- Apply after response selection; never change authorization, context or intent.
create function proguard_private.mary_mirror_greeting(p_message text,p_reply text)
returns text language plpgsql immutable security invoker set search_path='' as $$
declare m text;g text; body text;
begin
 if p_reply is null or p_message is null then return p_reply;end if;
 m:=regexp_replace(lower(trim(p_message)),'[[:space:]]+',' ','g');
 g:=substring(m from '^(?:(?:oi|ol[aá])[,!. ]+)?(bom dia|boa tarde|boa noite)(?:[[:space:][:punct:]]|$)');
 if g is null then return p_reply;end if;
 body:=regexp_replace(p_reply,'^[[:space:]]*(?:(?:ol[aá]|oi|bom dia|boa tarde|boa noite)[[:space:],!.?]+)+','','i');
 if lower(trim(body)) in ('bom dia','boa tarde','boa noite','oi','olá','ola') then body:='';end if;
 return initcap(split_part(g,' ',1))||' '||split_part(g,' ',2)||'!'||case when trim(body)='' then '' else ' '||body end;
end;$$;
revoke all on function proguard_private.mary_mirror_greeting(text,text) from public,anon,authenticated,service_role;


-- Preserve latest semantic rendering and its claim-time equality / handoff gates.
CREATE OR REPLACE FUNCTION proguard_private.mary_public_candidate(p_inbox uuid)
 RETURNS TABLE(topic text, answer text)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select case when d.reason='semantic_turn' then 'semantic_turn' when d.reason='contextual_turn' then 'contextual_turn' when d.reason='verified_staff_command' then 'verified_staff_command' else coalesce(m.topic,'fallback_'||d.reason) end,proguard_private.mary_mirror_greeting(coalesce(au.transcript,i.message_text),case when d.reason='semantic_turn' then proguard_private.mary_semantic_render(i.id,t.id) when d.reason='contextual_turn' then ct.reply when d.reason='verified_staff_command' then sr.reply else coalesce(m.answer,proguard_private.mary_bounded_conversation_reply(case when i.message_kind='audio' and au.transcript is not null then 'text' else i.message_kind end,coalesce(au.transcript,i.message_text),t.state,d.intent,d.reason,d.draft,exists(select 1 from proguard_private.mary_handoff_cases h where h.inbox_id=d.inbox_id and h.thread_id=t.id and h.department_id=t.department_id and h.state in ('pending','owned')))) end)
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
 and (d.reason is distinct from 'contextual_turn' or (ct.reply=d.draft and ct.reply is not null and (ct.fact_topic is null or exists(select 1 from proguard_private.mary_public_kb k where k.topic=ct.fact_topic and k.enabled and encode(sha256(convert_to(k.answer,'UTF8')),'hex')=ct.fact_hash))))
 and d.intent not in ('restricted','human_handoff','human_owned')
 and (d.reason is distinct from 'verified_staff_command' or (sr.reply=d.draft and proguard_private.mary_staff_channel_allowed(sr.staff_user,t.id,sr.department_id)))
 and proguard_private.meta_allowed(t.id,'text',null)
 and not exists(select 1 from proguard_private.channel_inbox newer where (newer.channel,newer.provider_account_id,newer.provider_recipient_id,newer.sender_ref)=(t.channel,t.account_ref,t.recipient_ref,t.sender_ref) and (newer.provider_event_at,newer.received_at,newer.id)>(i.provider_event_at,i.received_at,i.id))
 and not exists(select 1 from proguard_private.mary_customer_links l join proguard_private.mary_privacy_requests pr on pr.customer_id=l.customer_id and pr.kind in ('deletion','anonymization','restriction') where l.thread_id=t.id and l.state in ('verified','pending','shared'))
$function$;
-- Deterministic resolved subject and reset take precedence; semantic remains fallback.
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
  conversation_reply:=null; semantic_reply:=null;
  if staff_reply is null and i.channel='whatsapp' and i.provider_account_id='1172289471849809' and i.provider_recipient_id='1418409091364984' and t.state='review_only' and effective_kind='text' and p.intent in ('unknown','customer_support','booking','greeting') then
   -- Local rules compute actual opening hours and maintain deterministic booking slots.
   conversation_reply:=proguard_private.mary_contextual_turn(i.id,t.id);
   if conversation_reply is null or not exists(select 1 from proguard_private.mary_contextual_turns c where c.inbox_id=i.id and (c.service_subject is not null or c.topic in ('hours','greeting','jetski','fuel','maintenance','launch','ascent','licensing','owner_support') or c.reply='Claro. Sobre qual assunto você gostaria de falar agora?')) then
    semantic_reply:=proguard_private.mary_semantic_render(i.id,t.id);
   end if;
   if semantic_reply is not null then p.intent:='customer_support';p.reason:='semantic_turn';p.draft:=semantic_reply;
   elsif conversation_reply is not null then p.intent:='customer_support';p.reason:='contextual_turn';p.draft:=conversation_reply;end if;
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
end; $function$;
