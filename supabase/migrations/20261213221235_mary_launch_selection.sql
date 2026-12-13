-- A menu is a read-only step. Selection never launches a vessel or settles a debt.
begin;
alter table proguard_private.mary_contextual_turns
 add column launch_vessel uuid,
 add column launch_fingerprint text,
 add column launch_page integer;

create function proguard_private.mary_owned_fleet(p_thread uuid)
returns jsonb language sql stable set search_path='' as $$
 select jsonb_agg(jsonb_build_object('id',v.id,'label',
   left(regexp_replace(v.name,'[[:cntrl:]*~_]+',' ','g'),80)
   ||' · final '||right(regexp_replace(v.registration,'[^a-zA-Z0-9]','','g'),4))
   order by lower(v.name),v.id)
 from proguard_private.mary_threads t
 join proguard_private.mary_customer_links l on l.thread_id=t.id and l.state='verified'
   and l.expires_at>now() and l.closed_at is null
 join public.customers c on c.id=l.customer_id and c.department_id=t.department_id and c.archived_at is null
 join proguard_private.nautical_vessels v on v.owner_id=c.id and v.department_id=t.department_id
 where t.id=p_thread and t.channel='whatsapp' and t.state='review_only'
 and not exists(select 1 from proguard_private.mary_privacy_requests pr where pr.customer_id=c.id
   and pr.kind in ('deletion','anonymization','restriction'))
$$;
revoke all on function proguard_private.mary_owned_fleet(uuid) from public,anon,authenticated;

CREATE OR REPLACE FUNCTION proguard_private.mary_contextual_turn(p_inbox uuid, p_thread uuid)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare fleet jsonb; total int; chosen int; selected_vessel uuid; fingerprint text; page_no int:=0; menu text; choice_input boolean; i proguard_private.channel_inbox%rowtype;t proguard_private.mary_threads%rowtype;prev proguard_private.mary_contextual_turns%rowtype;s text; topic text; explicit_topic text; d date; duration int; party_size int; parts text[]; local_now timestamp; today date; h int; close_h int; reply text; needs boolean:=false; kb_topic text; prior_topic text; date_label text; jetski_info text; greeting text; operational_topic text; recently_introduced boolean; raw_normalized text;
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
 choice_input:=s~'^([0-9]{1,6}|mais|voltar)$';
 if prev.launch_page is not null and choice_input then operational_topic:='launch';end if;
 if operational_topic is null and prev.topic in ('fuel','maintenance','launch','ascent','licensing','owner_support') and s~'^(hoje|amanha|depois de amanha|para hoje|pra hoje|para amanha|pra amanha|sim|isso|isso mesmo|quanto|qual o valor|qual o preco|e o valor|e o preco|[0-9]{1,3}( litros?)?)$' then operational_topic:=prev.topic;end if;
 -- Direct opening-hours answer, based on published schedule, never a live presence assertion.
 if operational_topic is not null then
  topic:=operational_topic;needs:=true;
  if prev.topic=topic then d:=prev.service_date;end if;
  if s~'\mdepois de amanha\M' then d:=today+2;elsif s~'\mamanha\M' then d:=today+1;elsif s~'\mhoje\M' or (prev.topic=topic and prev.reply like '%É para hoje?%' and s='sim') then d:=today;end if;
  date_label:=case when d=today then 'hoje' when d=today+1 then 'amanhã' else to_char(d,'DD/MM/YYYY') end;
  if topic='fuel' then
   if s~'(quanto|valor|preco|custa)' then reply:='Preciso confirmar o valor do abastecimento com a equipe.'||case when d is not null then ' A consulta é para '||date_label||'.' else '' end;
   elsif prev.topic=topic and d is not null then reply:='Certo, abastecimento para '||date_label||'. Vou consultar a equipe para confirmar se conseguimos atender.';
   elsif d is not null then reply:='Vou confirmar se conseguimos abastecer sua embarcação '||date_label||'.';
   else reply:='Vou confirmar com nossa equipe se conseguimos abastecer sua embarcação. É para hoje?';end if;
  elsif topic='maintenance' then reply:='Vou consultar nossa equipe sobre esse serviço na sua embarcação.';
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
    elsif prev.launch_vessel is not null and prev.launch_fingerprint=fingerprint and proguard_private.mary_operational_intent(s) is null then
     select n::int into chosen from jsonb_array_elements(fleet) with ordinality f(x,n) where x->>'id'=prev.launch_vessel::text;
    end if;
    if chosen is null then
     needs:=false;
     select string_agg(n::text||'. '||(x->>'label'),E'\n' order by n) into menu
       from jsonb_array_elements(fleet) with ordinality f(x,n) where n between page_no*5+1 and page_no*5+5;
     reply:=E'🚜🪝 *Descida de embarcação*\n\nQual das suas embarcações você quer que a equipe prepare? 😊\n\n'
       ||menu||E'\n\nResponda com o número da embarcação.'
       ||case when total>page_no*5+5 then E'\nEnvie *mais* para ver as próximas.' else '' end
       ||case when page_no>0 then E'\nEnvie *voltar* para ver as anteriores.' else '' end;
    else
     selected_vessel:=(fleet->(chosen-1)->>'id')::uuid;
     reply:='🛥️ *'||(fleet->(chosen-1)->>'label')||E'*\n\n'
      ||case when d is null then 'Para qual dia e horário você deseja a descida?' else 'Qual horário você prefere para a descida '||date_label||'?' end
      ||' A equipe vai conferir a solicitação.';
    end if;
   end if;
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
    reply:=case when prev.topic='jetski' and s!~'(valor|preco|quanto|custa)' then 'Para qual dia você quer alugar?' else jetski_info||' Para qual dia você quer alugar?' end;
   elsif duration is null then
    reply:=case when prev.topic='jetski' then 'Para '||date_label||', você quer alugar por uma hora ou por mais tempo?' else jetski_info||' Para '||date_label||', você quer alugar por uma hora ou por mais tempo?' end;
   else
    reply:=case when prev.topic='jetski' then '' else jetski_info||' ' end||'Entendi: para '||date_label||', por '||case when duration%60=0 then (duration/60)::text||case when duration=60 then ' hora' else ' horas' end else duration::text||' minutos' end||'. Vou encaminhar a consulta para confirmar a disponibilidade.';needs:=true;
   end if;
  else
   reply:=case topic when 'boat' then 'Sobre o passeio de barco: ' when 'lodging' then 'Sobre a hospedagem: ' when 'events' then 'Sobre o evento: ' else 'Sobre a reserva no restaurante: ' end;
   if d is null then reply:=case when kb_topic='perola_valor' then 'O site divulga R$ 4.000 como referência para 6 horas na Pérola do Bonfim. Preciso confirmar o valor atual. Qual data você tem em mente?' when kb_topic='hospedagem_valor' then 'O site divulga diárias a partir de R$ 440, ou R$ 420 por diária na contratação de duas diárias, com café da manhã. Preciso confirmar a tarifa atual. Quais datas você tem em mente?' else reply||'qual data você tem em mente?' end;
   elsif party_size is null then reply:=reply||'para '||date_label||', quantas pessoas serão?';
   else reply:=reply||'para '||date_label||', com '||party_size||' pessoa(s). Vou encaminhar a consulta para confirmar disponibilidade e valores.';needs:=true;end if;
  end if;
 end if;
 if greeting is not null and left(reply,char_length(greeting))<>greeting then reply:=greeting||' '||reply;end if;
 insert into proguard_private.mary_contextual_turns(inbox_id,thread_id,topic,service_date,duration_minutes,party,reply,needs_review,event_at,launch_vessel,launch_fingerprint,launch_page) values(i.id,t.id,topic,d,duration,party_size,reply,needs,i.provider_event_at,selected_vessel,fingerprint,case when menu is not null then page_no end);
 return reply;
end;$function$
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
 and (ct.launch_fingerprint is null or ct.launch_fingerprint=md5(proguard_private.mary_owned_fleet(t.id)::text))
 and d.intent not in ('restricted','human_handoff','human_owned')
 and (d.reason is distinct from 'verified_staff_command' or (sr.reply=d.draft and proguard_private.mary_staff_channel_allowed(sr.staff_user,t.id,sr.department_id)))
 and proguard_private.meta_allowed(t.id,'text',null)
 and not exists(select 1 from proguard_private.channel_inbox newer where (newer.channel,newer.provider_account_id,newer.provider_recipient_id,newer.sender_ref)=(t.channel,t.account_ref,t.recipient_ref,t.sender_ref) and (newer.provider_event_at,newer.received_at,newer.id)>(i.provider_event_at,i.received_at,i.id))
 and not exists(select 1 from proguard_private.mary_customer_links l join proguard_private.mary_privacy_requests pr on pr.customer_id=l.customer_id and pr.kind in ('deletion','anonymization','restriction') where l.thread_id=t.id and l.state in ('verified','pending','shared'))
$function$
;
commit;
