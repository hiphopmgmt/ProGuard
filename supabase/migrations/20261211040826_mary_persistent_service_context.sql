
-- Persistent public service context. The retained conversation window is distinct
-- from Meta's outbound messaging window. Never retrieve another thread.
alter table proguard_private.mary_contextual_turns add column service_subject text
 check (service_subject in ('jetski','passeios','perola','valentina','viva_vida','jean_mermoz','refugio','hospedagem','eventos','restaurante','garagem','venda'));
create function proguard_private.mary_service_subject(p_topic text) returns text language sql immutable set search_path='' as $$
 select case when p_topic in ('perola','perola_valor') then 'perola' when p_topic in ('hospedagem','hospedagem_valor') then 'hospedagem' when p_topic in ('restaurante','restaurante_horario') then 'restaurante' when p_topic in ('jetski','passeios','valentina','viva_vida','jean_mermoz','refugio','eventos','garagem','venda') then p_topic end
$$;
create function proguard_private.mary_service_group(p_subject text) returns text language sql immutable set search_path='' as $$
 select case when p_subject in ('passeios','perola','valentina','viva_vida','jean_mermoz','refugio') then 'boat' when p_subject='hospedagem' then 'lodging' when p_subject='eventos' then 'events' when p_subject='restaurante' then 'restaurant' when p_subject='jetski' then 'jetski' when p_subject in ('garagem','venda') then 'other' end
$$;
revoke all on function proguard_private.mary_service_subject(text),proguard_private.mary_service_group(text) from public,anon,authenticated,service_role;

-- Resolve an explicit request to repeat a completed experience. No financial
-- details, customer identifier, past dates, or inferred preference are returned.
create function proguard_private.mary_repeat_service(p_inbox uuid,p_thread uuid)
returns table(service_subject text,service_name text)
language sql stable set search_path='' as $$
 with authorized as (
  select c.id customer_id,t.department_id
  from proguard_private.mary_threads t
  join proguard_private.channel_inbox i on i.id=p_inbox
   and (i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref,i.department_id)=(t.channel,t.account_ref,t.recipient_ref,t.sender_ref,t.department_id)
  join proguard_private.meta_channel_accounts a on (a.channel,a.provider_account_id,a.provider_recipient_id,a.department_id)=(t.channel,t.account_ref,t.recipient_ref,t.department_id) and a.active and a.outbound_enabled
  join proguard_private.mary_customer_links l on l.thread_id=t.id and l.state='verified' and l.verified_at<=i.provider_event_at and l.expires_at>now()
  join public.customers c on c.id=l.customer_id and c.archived_at is null and c.department_id=t.department_id
  join proguard_private.mary_customer_consents k on k.customer_id=c.id and k.channel=t.channel and k.purpose='personalization' and k.status='granted' and k.expires_at>now() and k.recorded_at<=i.provider_event_at
  where auth.jwt()->>'role'='service_role' and t.id=p_thread and t.state='review_only' and t.channel='whatsapp'
    and i.status='queued' and i.provider_event_at between now()-interval '10 minutes' and clock_timestamp()+interval '5 seconds'
    and not exists(select 1 from proguard_private.mary_customer_links l2 where l2.thread_id=t.id and l2.id<>l.id and l2.state in ('pending','verified','shared'))
    and not exists(select 1 from proguard_private.mary_privacy_requests pr where pr.customer_id=c.id and pr.kind in ('deletion','anonymization','restriction'))
    and not exists(select 1 from proguard_private.meta_contact_blocks b where (b.channel,b.account_ref,b.recipient_ref,b.sender_ref)=(t.channel,t.account_ref,t.recipient_ref,t.sender_ref))
    and not exists(select 1 from proguard_private.mary_proactive_contacts pc where pc.thread_id=t.id and pc.active and pc.expires_at>now())
 ), latest as (
  select s.name,s.kind
  from authorized c join proguard_private.bookings b on b.customer_id=c.customer_id and b.department_id=c.department_id
  join proguard_private.services s on s.id=b.service_id and s.department_id=b.department_id
  where b.status='COMPLETED' and b.service_end<=now() and b.service_end>now()-interval '365 days'
  order by b.service_end desc,b.id desc limit 1
 )
 select coalesce(proguard_private.mary_service_subject(m.topic),case l.kind when 'jetski' then 'jetski' when 'lancha' then 'passeios' when 'catamaran' then 'passeios' when 'pousada' then 'hospedagem' when 'restaurante' then 'restaurante' when 'evento' then 'eventos' when 'garagem' then 'garagem' end),trim(l.name)
 from latest l left join lateral proguard_private.mary_public_match(l.name) m on true
 where char_length(trim(l.name)) between 2 and 160 and l.name !~ '[[:cntrl:]]'
$$;
revoke all on function proguard_private.mary_repeat_service(uuid,uuid) from public,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION proguard_private.mary_contextual_turn(p_inbox uuid, p_thread uuid)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare i proguard_private.channel_inbox%rowtype;t proguard_private.mary_threads%rowtype;prev proguard_private.mary_contextual_turns%rowtype;s text; topic text; explicit_topic text; d date; duration int; party_size int; parts text[]; local_now timestamp; today date; h int; close_h int; reply text; needs boolean:=false; kb_topic text; prior_topic text; date_label text; jetski_info text; subject text; old_subject text; prior_event timestamptz; price_question boolean; direct_answer text; historical record; explicit_subject text; service_label text; repeat_request boolean; repeat_service record;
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
 -- Restore state from the latest relevant contextual or historical FAQ turn.
 select * into prev from proguard_private.mary_contextual_turns ct
 where ct.thread_id=t.id and ct.event_at<=i.provider_event_at and ct.inbox_id<>i.id
 and ct.event_at>i.provider_event_at-interval '30 days'
 and (ct.service_subject is not null or ct.topic in ('jetski','boat','lodging','events','restaurant'))
 order by ct.event_at desc,ct.created_at desc limit 1;
 if found then
  old_subject:=coalesce(prev.service_subject,case prev.topic when 'boat' then 'passeios' when 'lodging' then 'hospedagem' when 'events' then 'eventos' when 'restaurant' then 'restaurante' when 'jetski' then 'jetski' end);
  prior_event:=prev.event_at;
 end if;
 select x.subject,x.event_at into historical from (
  select proguard_private.mary_service_subject(m.topic) subject,q0.provider_event_at event_at
  from proguard_private.mary_inbound_drafts d0 join proguard_private.channel_inbox q0 on q0.id=d0.inbox_id
  cross join lateral proguard_private.mary_public_match(case when q0.message_kind='audio' then proguard_private.mary_audio_text(q0.id) else q0.message_text end) m
  where d0.thread_id=t.id and d0.reason in ('public_kb','approved_external_faq')
  and q0.provider_event_at<=i.provider_event_at and q0.id<>i.id and q0.provider_event_at>i.provider_event_at-interval '30 days'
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
 -- Direct opening-hours answer, based on published schedule, never a live presence assertion.
 if s~'(\m(agora|nesse momento)\M)' and s~'\m(aberto|aberta|funcionando|abre|fecha|funciona)\M' and s!~'(restaurante|late ?28|pousada|hospedagem|jet[ -]?ski)' and exists(select 1 from proguard_private.mary_public_kb kb where kb.topic='horarios' and kb.enabled and kb.answer like '%terça a sexta, 9h às 17h; sábado, 9h às 19h; domingo, 9h às 18h. Segunda-feira, fechada.%') then
  h:=extract(isodow from local_now);close_h:=case h when 6 then 19 when 7 then 18 else 17 end;
  reply:=case when h=1 then 'Hoje é segunda-feira e a marina fica fechada no horário regular. Abrimos amanhã às 9h.' when local_now::time<time '09:00' then 'Ainda não. Pelo horário regular, abrimos hoje às 9h.' when local_now::time<make_time(close_h,0,0) then 'Sim! Pelo nosso horário regular, estamos abertos agora até as '||close_h||'h.' else 'Pelo horário regular, já encerramos por hoje.' end;
  reply:=reply||' Em feriados ou datas especiais, o horário pode mudar.';topic:='hours';
 elsif s~'^(oi|ola|bom dia|boa tarde|boa noite)$' then topic:='greeting';reply:='Olá! Sou a Mary, da Marina ProGuard. Como posso te ajudar?';
 else
  select m.topic,m.answer into kb_topic,direct_answer from proguard_private.mary_public_match(i.message_text) m;
  explicit_subject:=proguard_private.mary_service_subject(kb_topic);
  repeat_request:=s~'^(quero |gostaria de |vamos )?(repetir|reservar|agendar|fazer|alugar) (o |a )?(mesmo |mesma )?(passeio|reserva|experiencia|locacao|hospedagem) (da ultima vez|anterior|que fiz da ultima vez|que fizemos da ultima vez)$';
  if repeat_request then
   select * into repeat_service from proguard_private.mary_repeat_service(i.id,t.id);
   if not found or repeat_service.service_subject is null then
    reply:='Posso te ajudar a repetir uma experiência. Qual passeio ou serviço você gostaria de reservar novamente?';
    insert into proguard_private.mary_contextual_turns(inbox_id,thread_id,topic,reply,needs_review,event_at) values(i.id,t.id,'other',reply,false,i.provider_event_at);
    return reply;
   end if;
   explicit_subject:=repeat_service.service_subject;prev:=null;old_subject:=null;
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
  if explicit_subject is not null then subject:=explicit_subject;
  elsif old_subject is not null and (
    s~'^(e |mas |entao )?(os |as |o |a )?(valores?|precos?|tarifas?|orcamento|quanto( (e|sai|fica|custa|custam|seria))?)( (disso|desse|dessa|deles|delas|por pessoa|por hora))?$'
    or s~'^(e )?(qual|quais) (o |a |os |as )?(valores?|precos?|tarifas?|horarios?|requisitos|condicoes)$'
    or s~'^(hoje|amanha|depois de amanha|para hoje|pra hoje|para amanha|pra amanha|sim|isso|esse|essa|isso mesmo|e ai|tem vaga|tem disponibilidade|esta disponivel|pode ser|como funciona|o que inclui|o que vem incluso|e o horario|e a capacidade)$'
    or s~'^(para |pra |somos |seremos |vai ser |vao ser )?[0-9]{1,3}( *(h|hora|horas|min|minuto|minutos|pessoa|pessoas|convidado|convidados))?$'
    or s~'^([0-9]{1,2}/[0-9]{1,2}(/[0-9]{4})?)$'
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
  parts:=regexp_match(s,'\m([0-9]{1,2})[ ]*(h|hora|horas)\M');
  if parts is not null and parts[1]::int between 1 and 24 then duration:=parts[1]::int*60;end if;
  parts:=regexp_match(s,'\m([0-9]{1,3})[ ]*(min|minuto|minutos)\M');
  if parts is not null and parts[1]::int between 1 and 999 then duration:=parts[1]::int;end if;
  parts:=regexp_match(s,'\m([0-9]{1,3})[ ]*(pessoa|pessoas|convidado|convidados)\M');
  if parts is not null and parts[1]::int between 1 and 500 then party_size:=parts[1]::int;end if;
  if s~'^(somos|seremos|vao ser|vai ser|para|pra) [0-9]{1,3}$' and topic in ('boat','lodging','events','restaurant') then
   parts:=regexp_match(s,'([0-9]{1,3})$');if parts[1]::int between 1 and 500 then party_size:=parts[1]::int;end if;
  end if;
  date_label:=case when d=today then 'hoje' when d=today+1 then 'amanhã' else to_char(d,'DD/MM/YYYY') end;
  if repeat_request then
   reply:='Você gostaria de repetir a experiência de '||repeat_service.service_name||'? Para qual nova data? Vou consultar as condições e a disponibilidade atuais.';
  elsif topic='jetski' then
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
   service_label:=case subject when 'passeios' then 'passeios de lancha e catamarã' when 'perola' then 'Pérola do Bonfim' when 'valentina' then 'Valentina' when 'viva_vida' then 'Viva a Vida' when 'jean_mermoz' then 'Jean Mermoz' when 'refugio' then 'Refúgio' when 'hospedagem' then 'hospedagem' when 'eventos' then 'evento' when 'restaurante' then 'Laté 28' when 'garagem' then 'garagem náutica' when 'venda' then 'venda de embarcações' end;
   if price_question then
    if subject='passeios' then
     select kb.answer into direct_answer from proguard_private.mary_public_kb kb where kb.topic='perola_valor' and kb.enabled;
     reply:='Os valores dos passeios variam conforme a embarcação. '||coalesce(direct_answer,'Ainda preciso confirmar as tarifas com a equipe.')||' Para as demais embarcações, preciso consultar os valores atualizados.';
    elsif subject in ('perola','hospedagem') then
     select kb.answer into reply from proguard_private.mary_public_kb kb where kb.topic=case subject when 'perola' then 'perola_valor' else 'hospedagem_valor' end and kb.enabled;
     reply:=coalesce(reply,'Ainda preciso confirmar o valor de '||service_label||' com a equipe.');
    else
     reply:='Sobre '||service_label||', ainda preciso confirmar o valor atualizado com a equipe.';
    end if;
    needs:=true;
   elsif explicit_subject is not null and direct_answer is not null and not (s~'(reserv|agend|alug|loca|dispon)' or d is not null or party_size is not null) then
    reply:=direct_answer;
   elsif s~'^(como funciona|o que inclui|o que vem incluso|e a capacidade)$' then
    select kb.answer into reply from proguard_private.mary_public_kb kb where kb.topic=subject and kb.enabled;
    reply:=coalesce(reply,'Vou confirmar os detalhes de '||service_label||' com a equipe.');needs:=true;
   elsif subject in ('garagem','venda') then
    select kb.answer into reply from proguard_private.mary_public_kb kb where kb.topic=subject and kb.enabled;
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
 insert into proguard_private.mary_contextual_turns(inbox_id,thread_id,topic,service_date,duration_minutes,party,reply,needs_review,event_at,service_subject) values(i.id,t.id,topic,d,duration,party_size,left(reply,1000),needs,i.provider_event_at,subject);
 return left(reply,1000);
end;$function$;
