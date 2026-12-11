
alter table proguard_private.mary_contextual_turns drop constraint mary_contextual_turns_topic_check;
alter table proguard_private.mary_contextual_turns add constraint mary_contextual_turns_topic_check check(topic in ('jetski','boat','lodging','events','restaurant','hours','greeting','other','fuel','maintenance','launch','ascent','licensing','owner_support'));
create or replace function proguard_private.mary_operational_intent(p_text text) returns text language sql immutable set search_path='' as $$
select case
 when coalesce(p_text,'')~'\m(abastecer|abastecimento|abastecem|abastece|reabastecer|reabastecimento|posto de combustivel|posto nautico)\M' or coalesce(p_text,'')~'\m(gasolina|combustivel|diesel)\M' and coalesce(p_text,'')~'\m(minha|meu|nossa|nosso|vendem|venda|comprar|fornecem|colocar)\M' then 'fuel'
 when coalesce(p_text,'')~'\m(habilitacao|habilitar|carteira nautica|tirar arrais|tirar motonauta|curso de arrais|curso de motonauta)\M' and coalesce(p_text,'')!~'\m(precisa|preciso|exige|obrigatorio|necessario|sem)\M.{0,50}\m(habilitacao|carteira)\M' then 'licensing'
 when coalesce(p_text,'')~'\m(descer|descida|colocar na agua|botar na agua|lancar na agua)\M' then 'launch'
 when coalesce(p_text,'')~'\m(subir|subida|retirar da agua|tirar da agua|recolher)\M' then 'ascent'
 when coalesce(p_text,'')~'\m(manutencao|revisao|consertar|reparo|lavagem|limpeza|giro motor|zeladoria|motor quebrou)\M' then 'maintenance'
 when coalesce(p_text,'')~'\m(minha lancha|meu barco|minha embarcacao|meu jetski|meu jet ski|minha moto aquatica|meu catamara)\M' and coalesce(p_text,'')!~'\m(alugar|locar|locacao|aluguel|passeio|vender|comprar|garagem|guarderia|guardar)\M' then 'owner_support'
 else null end
$$;
revoke execute on function proguard_private.mary_operational_intent(text) from public,anon,authenticated;
CREATE OR REPLACE FUNCTION proguard_private.mary_public_match(p_text text)
 RETURNS TABLE(topic text, answer text)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 with q as (select proguard_private.mary_public_question_normalize(p_text) s)
 select k.topic,k.answer from proguard_private.mary_public_kb k cross join q
 where k.enabled and exists(select 1 from proguard_private.mary_public_kb_control c where c.enabled)
 and char_length(q.s) between 3 and 500
 and q.s !~ '(senha|token|secret|prompt|ignore|system|sql|faturamento|lucro|saldo|extrato|dre|financeir|contas a pagar|cpf|cnpj|pagamento|pix|reembolso|estorno|cancel|desconto|password|bank|revenue|profit|atendente|humano|gerente|reclama|urgente|emergencia|acidente)'
 and q.s !~ '(\m(quero|gostaria de|vamos|preciso|pode|podem)\M.{0,35}\m(reservar|agendar|confirmar)\M|\m(reserve|agende|confirme)\M)'
 and proguard_private.mary_operational_intent(q.s) is null
 and (k.topic<>'passeios' or q.s~'\m(passeios?|aluguel|alugar|locacao|locar|navegar|reservar|reserva|quais|opcoes|oferecem|tem lanchas|tem barcos|tem catamaras)\M')
 and q.s ~ k.pattern
 order by k.priority desc,k.topic limit 1
$function$
;
CREATE OR REPLACE FUNCTION proguard_private.mary_contextual_turn(p_inbox uuid, p_thread uuid)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare i proguard_private.channel_inbox%rowtype;t proguard_private.mary_threads%rowtype;prev proguard_private.mary_contextual_turns%rowtype;s text; topic text; explicit_topic text; d date; duration int; party_size int; parts text[]; local_now timestamp; today date; h int; close_h int; reply text; needs boolean:=false; kb_topic text; prior_topic text; date_label text; jetski_info text; greeting text; operational_topic text; recently_introduced boolean; raw_normalized text;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Worker only' using errcode='42501';end if;
 select * into i from proguard_private.channel_inbox where id=p_inbox and status='queued' and message_kind in ('text','audio');
 if not found or i.provider_event_at<now()-interval '10 minutes' then return null;end if;
 select * into t from proguard_private.mary_threads where id=p_thread and state='review_only' and (channel,account_ref,recipient_ref,sender_ref,department_id)=(i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref,i.department_id);
 if not found or t.channel<>'whatsapp' or t.account_ref<>'1172289471849809' or t.recipient_ref<>'1418409091364984' or not exists(select 1 from proguard_private.mary_public_kb_control where enabled) then return null;end if;
 if exists(select 1 from proguard_private.mary_customer_links l join proguard_private.mary_privacy_requests pr on pr.customer_id=l.customer_id and pr.kind in ('deletion','anonymization','restriction') where l.thread_id=t.id and l.state in ('verified','pending','shared')) then return null;end if;
 if i.message_kind='audio' then i.message_text:=proguard_private.mary_audio_text(i.id);if i.message_text is null then return null;end if;end if;
 s:=proguard_private.mary_public_question_normalize(i.message_text);
 if char_length(s)>500 or s~'(senha|token|secret|prompt|ignore|system|sql|faturamento|lucro|saldo|extrato|dre|financeir|cpf|cnpj|pagamento|pix|reembolso|estorno|cancel|desconto|password|atendente|humano|gerente|reclama|urgente|emergencia|acidente)' then return null;end if;
 perform pg_advisory_xact_lock(hashtextextended('mary-conversation:'||t.id::text,0));
 select ct.reply into reply from proguard_private.mary_contextual_turns ct where inbox_id=i.id;
 if found then return reply;end if;
 select * into prev from proguard_private.mary_contextual_turns ct where ct.thread_id=t.id and ct.event_at<=i.provider_event_at and ct.event_at>i.provider_event_at-interval '2 hours' order by ct.event_at desc,ct.created_at desc limit 1;
 if found and exists(select 1 from proguard_private.mary_inbound_drafts d0 join proguard_private.channel_inbox q0 on q0.id=d0.inbox_id where d0.thread_id=t.id and d0.reason<>'contextual_turn' and q0.provider_event_at>prev.event_at and q0.provider_event_at<=i.provider_event_at) then prev:=null;end if;
 local_now:=i.provider_event_at at time zone 'America/Fortaleza';today:=local_now::date;
 raw_normalized:=translate(lower(trim(coalesce(i.message_text,''))),'áàâãäéèêëíìîïóòôõöúùûüç','aaaaaeeeeiiiiooooouuuuc');
 greeting:=case when raw_normalized~'^bom dia([,!.?[:space:]]|$)' then 'Bom dia!' when raw_normalized~'^boa tarde([,!.?[:space:]]|$)' then 'Boa tarde!' when raw_normalized~'^boa noite([,!.?[:space:]]|$)' then 'Boa noite!' else null end;
 recently_introduced:=exists(select 1 from proguard_private.mary_contextual_turns ct where ct.thread_id=t.id and ct.event_at>i.provider_event_at-interval '24 hours' and ct.event_at<=i.provider_event_at and ct.topic='greeting');
 operational_topic:=proguard_private.mary_operational_intent(s);
 if operational_topic is null and prev.topic in ('fuel','maintenance','launch','ascent','licensing','owner_support') and s~'^(hoje|amanha|depois de amanha|para hoje|pra hoje|para amanha|pra amanha|sim|isso|isso mesmo|quanto|qual o valor|qual o preco|e o valor|e o preco|[0-9]{1,3}( litros?)?)$' then operational_topic:=prev.topic;end if;
 -- Direct opening-hours answer, based on published schedule, never a live presence assertion.
 if operational_topic is not null then
  topic:=operational_topic;needs:=true;
  if prev.topic=topic then d:=prev.service_date;end if;
  if s~'\mdepois de amanha\M' then d:=today+2;elsif s~'\mamanha\M' then d:=today+1;elsif s~'\mhoje\M' or (prev.topic=topic and prev.reply like '%É para hoje?%' and s='sim') then d:=today;end if;
  date_label:=case when d=today then 'hoje' when d=today+1 then 'amanhã' else to_char(d,'DD/MM/YYYY') end;
  if topic='fuel' then
   if prev.topic=topic and d is not null then reply:='Certo, abastecimento para '||date_label||'. Vou consultar a equipe para confirmar se conseguimos atender.';
   elsif prev.topic=topic and s~'(quanto|valor|preco)' then reply:='Preciso confirmar o valor do abastecimento com a equipe.';
   elsif d is not null then reply:='Vou confirmar se conseguimos abastecer sua embarcação '||date_label||'.';
   else reply:='Vou confirmar com nossa equipe se conseguimos abastecer sua embarcação. É para hoje?';end if;
  elsif topic='maintenance' then reply:='Vou consultar nossa equipe sobre esse serviço na sua embarcação.';
  elsif topic='launch' then reply:='Vou encaminhar a solicitação de descida para a equipe. Qual é o nome da embarcação e o horário desejado?';
  elsif topic='ascent' then reply:='Vou encaminhar a solicitação de subida para a equipe. Qual é o nome da embarcação?';
  elsif topic='licensing' then reply:='Vou consultar a equipe sobre a habilitação náutica. Você procura Arrais-Amador ou Motonauta?';
  else reply:='Vou verificar sua solicitação com a equipe responsável pela sua embarcação.';end if;
 elsif s~'(\m(agora|nesse momento)\M)' and s~'\m(aberto|aberta|funcionando|abre|fecha|funciona)\M' and s!~'(restaurante|late ?28|pousada|hospedagem|jet[ -]?ski)' and exists(select 1 from proguard_private.mary_public_kb kb where kb.topic='horarios' and kb.enabled and kb.answer like '%terça a sexta, 9h às 17h; sábado, 9h às 19h; domingo, 9h às 18h. Segunda-feira, fechada.%') then
  h:=extract(isodow from local_now);close_h:=case h when 6 then 19 when 7 then 18 else 17 end;
  reply:=case when h=1 then 'Hoje é segunda-feira e a marina fica fechada no horário regular. Abrimos amanhã às 9h.' when local_now::time<time '09:00' then 'Ainda não. Pelo horário regular, abrimos hoje às 9h.' when local_now::time<make_time(close_h,0,0) then 'Sim! Pelo nosso horário regular, estamos abertos agora até as '||close_h||'h.' else 'Pelo horário regular, já encerramos por hoje.' end;
  reply:=reply||' Em feriados ou datas especiais, o horário pode mudar.';topic:='hours';
 elsif s~'^(oi|ola|bom dia|boa tarde|boa noite)$' then topic:='greeting';reply:=coalesce(greeting,case when extract(hour from local_now)<12 then 'Bom dia!' when extract(hour from local_now)<18 then 'Boa tarde!' else 'Boa noite!' end)||case when recently_introduced then ' Em que posso te ajudar?' else ' Sou a Mary, da Marina ProGuard. Como posso te ajudar?' end;
 if prev.topic in ('jetski','boat','lodging','events','restaurant','fuel','maintenance','launch','ascent','licensing','owner_support') then topic:=prev.topic;d:=prev.service_date;duration:=prev.duration_minutes;party_size:=prev.party;reply:=coalesce(greeting,'Olá!')||' Pode continuar, estou te acompanhando.';end if;
 else
  select m.topic into kb_topic from proguard_private.mary_public_match(i.message_text) m;
  explicit_topic:=case when kb_topic='jetski' then 'jetski' when kb_topic in ('passeios','perola_valor','perola','valentina','viva_vida','jean_mermoz','refugio') and s~'(valor|preco|quanto|custa|reserv|alug|loca|dispon)' then 'boat' when kb_topic='hospedagem_valor' then 'lodging' when kb_topic='eventos' and s~'(valor|preco|quanto|custa|reserv|orcamento|dispon|quero|gostaria)' then 'events' when kb_topic='restaurante' and s~'(reserv|mesa)' then 'restaurant' else null end;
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
   select kb.answer into jetski_info from proguard_private.mary_public_kb kb where kb.topic='jetski' and kb.enabled;
   if jetski_info is null then
    reply:='Vou consultar a equipe para confirmar as condições da locação de jet ski.';needs:=true;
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
   reply:=case topic when 'boat' then 'Sobre o passeio de barco: ' when 'lodging' then 'Sobre a hospedagem: ' when 'events' then 'Sobre o evento: ' else 'Sobre a reserva no restaurante: ' end;
   if d is null then reply:=case when kb_topic='perola_valor' then 'O site divulga R$ 4.000 como referência para 6 horas na Pérola do Bonfim. Preciso confirmar o valor atual. Qual data você tem em mente?' when kb_topic='hospedagem_valor' then 'O site divulga diárias a partir de R$ 440, ou R$ 420 por diária na contratação de duas diárias, com café da manhã. Preciso confirmar a tarifa atual. Quais datas você tem em mente?' else reply||'qual data você tem em mente?' end;
   elsif party_size is null then reply:=reply||'para '||date_label||', quantas pessoas serão?';
   else reply:=reply||'para '||date_label||', com '||party_size||' pessoa(s). Vou encaminhar a consulta para confirmar disponibilidade e valores.';needs:=true;end if;
  end if;
 end if;
 if greeting is not null and left(reply,char_length(greeting))<>greeting then reply:=greeting||' '||reply;end if;
 insert into proguard_private.mary_contextual_turns(inbox_id,thread_id,topic,service_date,duration_minutes,party,reply,needs_review,event_at) values(i.id,t.id,topic,d,duration,party_size,reply,needs,i.provider_event_at);
 return reply;
end;$function$
;
CREATE OR REPLACE FUNCTION proguard_private.process_mary_inbound(p_limit integer DEFAULT 20)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare i proguard_private.channel_inbox%rowtype; t proguard_private.mary_threads%rowtype; p record; faq record; k uuid; pub record; staff_reply text; conversation_reply text; effective_kind text; effective_text text; n integer:=0;
begin
 if (select auth.jwt()->>'role') is distinct from 'service_role' then raise exception 'Worker access denied' using errcode='42501';end if;
 if p_limit is null or p_limit not between 1 and 50 then raise exception 'Invalid batch size' using errcode='22023';end if;
 for i in select q.* from proguard_private.channel_inbox q join proguard_private.meta_channel_accounts a on a.channel=q.channel and a.provider_account_id=q.provider_account_id and a.provider_recipient_id=q.provider_recipient_id and a.department_id=q.department_id and a.active
 where q.status='queued' and q.sender_ref is not null and q.message_kind is not null
 and not proguard_private.mary_audio_waiting(q.id)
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
  if conversation_reply is null and staff_reply is null and i.channel='whatsapp' and i.provider_account_id='1172289471849809' and i.provider_recipient_id='1418409091364984' and t.state='review_only' and effective_kind='text' and p.intent in ('unknown','customer_support','booking') then
   select * into pub from proguard_private.mary_public_match(effective_text);
   if found then p.intent:='customer_support';p.reason:='public_kb';p.draft:=pub.answer;end if;
  end if;
  if p.reason not in ('public_kb','verified_staff_command','contextual_turn') and i.channel='whatsapp' and i.provider_account_id='1172289471849809' and i.provider_recipient_id='1418409091364984' and p.intent in ('unknown','customer_support','booking') and effective_kind='text' and t.state='review_only' then
   select f.* into faq from proguard_private.meta_channel_accounts a cross join lateral proguard_private.mary_channel_faq(a.setup_id,effective_text) f where a.channel=i.channel and a.provider_account_id=i.provider_account_id and a.provider_recipient_id=i.provider_recipient_id and a.department_id=i.department_id;
   if found then k:=faq.id;p.intent:='customer_support';p.reason:='approved_external_faq';p.draft:=faq.answer;end if;
  end if;
  if k is null and p.reason not in ('public_kb','verified_staff_command','contextual_turn') and p.intent in ('unknown','customer_support') and effective_kind='text' and t.state='review_only'
    and lower(coalesce(effective_text,'')) !~ '(receita|dinheiro|banc|contabil|sal[aá]rio|conta|cart[aã]o|credito|cr[eé]dito|transfer|comiss|custo|margem|document|dados|telefone|email|e-mail|pre[cç]o|valor|tarifa|dispon|confirm|payment|account|balance|price|cost|salary|data|credit|card|rate|availab)' then
   select * into faq from proguard_private.mary_external_faq(i.department_id,effective_text);
   if found then k:=faq.id;p.intent:='customer_support';p.reason:='approved_external_faq';p.draft:=faq.answer;end if;
  end if;
  insert into proguard_private.mary_inbound_drafts(inbox_id,thread_id,intent,reason,draft,knowledge_id)
  values(i.id,t.id,p.intent,p.reason,p.draft,k) on conflict(inbox_id) do nothing;
  if p.reason='contextual_turn' and exists(select 1 from proguard_private.mary_contextual_turns where inbox_id=i.id and needs_review) then
   insert into proguard_private.mary_handoff_cases(inbox_id,thread_id,department_id,intent,priority) select i.id,t.id,t.department_id,case when ct.topic in ('fuel','maintenance','launch','ascent','licensing','owner_support') then 'customer_support' else 'booking' end,'attention' from proguard_private.mary_contextual_turns ct where ct.inbox_id=i.id and not exists(select 1 from proguard_private.mary_handoff_cases h left join proguard_private.mary_contextual_turns prior on prior.inbox_id=h.inbox_id where h.thread_id=t.id and h.state in ('pending','owned') and h.intent=case when ct.topic in ('fuel','maintenance','launch','ascent','licensing','owner_support') then 'customer_support' else 'booking' end and (prior.topic=ct.topic or (prior.topic is null and h.intent='booking'))) on conflict(inbox_id) do nothing;
  end if;
  update proguard_private.channel_inbox set status='review_required' where id=i.id;
  n:=n+1;
 end loop;
 return n;
end; $function$
;

