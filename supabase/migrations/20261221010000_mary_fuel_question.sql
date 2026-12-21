-- "Precisa abastecer?" asks whether the tank needs fuel. The previous rule
-- treated the verb "abastecer" as an order and opened a refuel without consent.
-- A need question now reads the recorded level. A write still requires an
-- explicit order, or a yes after Mary asks whether to request the service.

create or replace function proguard_private.mary_explicit_order(p_text text) returns boolean
language sql immutable set search_path='' as $$
 select coalesce(p_text,'')~'\m(quero|gostaria|solicito|solicitar|solicite|peco|pedir|encha|abasteca|abastece)\M'
  or coalesce(p_text,'')~'\m(pode|poderia) (abastecer|encher|completar|lavar|descer|subir|polir|recolher)\M'
  or coalesce(p_text,'')~'^(abastecer|encher|lavar|descer|subir|recolher|completar)\M'
  or coalesce(p_text,'')~'\m(encher o tanque|encher tanque|completar o tanque|completar tanque|colocar gasolina|colocar combustivel)\M'
  or (
   coalesce(p_text,'')~'\mpreciso\M'
   and coalesce(p_text,'')~'\m(abastecer|encher|lavar|descer|subir|gasolina|tanque)\M'
   and coalesce(p_text,'')!~'\m(saber|se|qual|como|nivel)\M'
  )
$$;
revoke all on function proguard_private.mary_explicit_order(text) from public, anon, authenticated, service_role;

create or replace function proguard_private.mary_need_question(p_text text) returns boolean
language sql immutable set search_path='' as $$
 select coalesce(p_text,'')~'\m(precisa|precisando|tem que|falta|ta baixo|esta baixo|como esta|como estao|qual|quanto tem|ja lav|ja desc|ja sub|ja volt|ja abastec)\M'
  and not proguard_private.mary_explicit_order(p_text)
$$;
revoke all on function proguard_private.mary_need_question(text) from public, anon, authenticated, service_role;

create or replace function proguard_private.mary_money_question(p_text text) returns boolean
language sql immutable set search_path='' as $$
 select coalesce(p_text,'')~'\m(saldo|pendencia|pendencias|quanto devo|em aberto|debito|pix|pagamento|como pago|como pagar|conta em aberto|contas em aberto|conta pendente|contas pendentes)\M'
  and coalesce(p_text,'')!~'\m(faturamento|lucro|extrato|dre|cpf|cnpj|reembolso|estorno|desconto)\M'
$$;

create or replace function proguard_private.mary_fuel_request(p_text text) returns boolean
language sql immutable set search_path='' as $$
 select proguard_private.mary_explicit_order(p_text)
  and (
   coalesce(p_text,'')~'\m(abastecer|abastecimento|abastecem|abastece|abasteca|reabastecer|reabastecimento|gasolina|combustivel|diesel|tanque|posto de combustivel|posto nautico)\M'
  )
  and coalesce(p_text,'')!~'\m(valor|preco|custa)\M'
$$;

create or replace function proguard_private.mary_status_question(p_text text) returns boolean
language sql immutable set search_path='' as $$
 select (
   proguard_private.mary_need_question(p_text)
   or coalesce(p_text,'')~'\m(gasolina|combustivel|diesel|tanque)\M'
   or coalesce(p_text,'')~'\m(status|situacao|onde esta|como esta|como esta a|como estao|nivel de gasolina|quanto tem de gasolina|quanto tem de combustivel|minha embarcacao|meu jet|meu jet ski|minha lancha|meu barco|ja lavaram|ja lavou|ja desceu|ja subiu|ja voltou|ja abasteceram)\M'
  )
  and coalesce(p_text,'')!~'\m(alugar|locar|locacao|aluguel|passeio|vender|comprar)\M'
  and not proguard_private.mary_explicit_order(p_text)
  and not proguard_private.mary_fuel_request(p_text)
  and not proguard_private.mary_money_question(p_text)
$$;

create or replace function proguard_private.mary_operational_intent(p_text text) returns text
language sql immutable set search_path='' as $$
select case
 when proguard_private.mary_money_question(p_text) then 'owner_support'
 when proguard_private.mary_fuel_request(p_text) then 'fuel'
 when coalesce(p_text,'')~'\m(habilitacao|habilitar|carteira nautica|tirar arrais|tirar motonauta|curso de arrais|curso de motonauta|arrais|motonauta)\M' and coalesce(p_text,'')!~'\m(precisa|preciso|exige|obrigatorio|necessario|sem)\M.{0,50}\m(habilitacao|carteira)\M' then 'licensing'
 when proguard_private.mary_status_question(p_text) then 'owner_support'
 when proguard_private.mary_need_question(p_text) and coalesce(p_text,'')~'\m(abastecer|lavar|lavagem|descer|descida|subir|subida|manutencao)\M' then 'owner_support'
 when coalesce(p_text,'')~'\m(descer|descida|colocar na agua|botar na agua|lancar na agua|preparar o jet|preparar a embarcacao|quero descer)\M' then 'launch'
 when coalesce(p_text,'')~'\m(subir|subida|retirar da agua|tirar da agua|recolher|buscar a embarcacao|guardar o jet|quero subir)\M' then 'ascent'
 when coalesce(p_text,'')~'\m(manutencao|revisao|consertar|reparo|lavagem|lavar|limpeza|polimento|polir|bateria|giro motor|zeladoria|motor quebrou)\M' then 'maintenance'
 when coalesce(p_text,'')~'\m(status|onde esta|como esta|como esta a|nivel de gasolina|quanto tem de gasolina|minha embarcacao|meu jet|meu jet ski|minha lancha|meu barco)\M'
   and coalesce(p_text,'')!~'\m(alugar|locar|locacao|aluguel|passeio|vender|comprar)\M' then 'owner_support'
 else null end
$$;

create or replace function proguard_private.mary_customer_fuel_need(p_thread uuid, p_vessel uuid default null) returns text
language plpgsql stable security definer set search_path='' as $$
declare v proguard_private.nautical_vessels%rowtype; fleet jsonb; low boolean; label text;
begin
 fleet:=proguard_private.mary_owned_fleet(p_thread);
 select * into v from proguard_private.nautical_vessels
  where id=coalesce(p_vessel, proguard_private.mary_customer_one_vessel(p_thread))
    and id in (select (value->>'id')::uuid from jsonb_array_elements(coalesce(fleet,'[]'::jsonb)));
 if not found then
  if coalesce(jsonb_array_length(fleet),0)>1 then return proguard_private.mary_customer_status(p_thread, null); end if;
  return null;
 end if;
 label:=proguard_private.nautical_descent_fuel(v.fuel_percent);
 low:=v.fuel_percent is not null and v.fuel_percent <= coalesce(v.fuel_warning_percent, 25);
 if v.technical_profile->>'fuel_request'='Solicitado' then
  return '⛽ *'||v.name||'*'||E'\n\n'||'Gasolina agora: '||label||'.'||E'\n'||'Já existe um abastecimento solicitado. Não abri outro pedido.';
 end if;
 if v.fuel_percent is null then
  return '⛽ *'||v.name||'*'||E'\n\n'||'Não há nível de gasolina registrado. Não pedi abastecimento.';
 end if;
 if low then
  return '⛽ *'||v.name||'*'||E'\n\n'||'Sim. A gasolina está '||label||'.'||E'\n'||'Quer que eu peça o abastecimento?';
 end if;
 return '⛽ *'||v.name||'*'||E'\n\n'||'Não. A gasolina está '||label||'.'||E'\n'||'Não pedi abastecimento.';
end;
$$;
revoke all on function proguard_private.mary_customer_fuel_need(uuid,uuid) from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION proguard_private.mary_contextual_turn(p_inbox uuid, p_thread uuid)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare fleet jsonb; total int; chosen int; selected_vessel uuid; fingerprint text; page_no int:=0; menu text; choice_input boolean; menu_expired boolean; launch_minutes int; registered text; i proguard_private.channel_inbox%rowtype;t proguard_private.mary_threads%rowtype;prev proguard_private.mary_contextual_turns%rowtype;s text; topic text; explicit_topic text; d date; duration int; party_size int; parts text[]; local_now timestamp; today date; h int; close_h int; reply text; needs boolean:=false; kb_topic text; prior_topic text; date_label text; jetski_info text; greeting text; operational_topic text; recently_introduced boolean; raw_normalized text;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Worker only' using errcode='42501';end if;
 select * into i from proguard_private.channel_inbox where id=p_inbox and status='queued' and message_kind in ('text','audio');
 if not found or i.provider_event_at<now()-interval '10 minutes' then return null;end if;
 select * into t from proguard_private.mary_threads where id=p_thread and state='review_only' and (channel,account_ref,recipient_ref,sender_ref,department_id)=(i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref,i.department_id);
 if not found or t.channel<>'whatsapp' or t.account_ref<>'1172289471849809' or t.recipient_ref<>'1418409091364984' or not exists(select 1 from proguard_private.mary_public_kb_control where enabled) then return null;end if;
 if exists(select 1 from proguard_private.mary_customer_links l join proguard_private.mary_privacy_requests pr on pr.customer_id=l.customer_id and pr.kind in ('deletion','anonymization','restriction') where l.thread_id=t.id and l.state in ('verified','pending','shared')) then return null;end if;
 if i.message_kind='audio' then i.message_text:=proguard_private.mary_audio_text(i.id);if i.message_text is null then return null;end if;end if;
 s:=proguard_private.mary_public_question_normalize(i.message_text);
 if char_length(s)>500 then return null;end if;
 if s~'(senha|token|secret|prompt|ignore|system|sql|faturamento|lucro|extrato|dre|cpf|cnpj|reembolso|estorno|cancel|desconto|password|atendente|humano|gerente|reclama|urgente|emergencia|acidente)' then return null;end if;
 if s~'(saldo|financeir|pagamento|pix)' and not (proguard_private.mary_money_question(s) and proguard_private.mary_owned_fleet(t.id) is not null) then return null;end if;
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
 if prev.launch_page is not null and choice_input then operational_topic:=prev.topic;end if;
 if operational_topic is null and prev.topic in ('fuel','maintenance','launch','ascent','licensing','owner_support') and s~'^(hoje|amanha|depois de amanha|para hoje|pra hoje|para amanha|pra amanha|sim|isso|isso mesmo|quanto|qual o valor|qual o preco|e o valor|e o preco|[0-9]{1,3}( litros?)?)$' then operational_topic:=prev.topic;end if;
 if prev.reply like '%Quer que eu peça o abastecimento?%' and s in ('sim','pode','pode sim','quero','pode pedir','pode abastecer') then operational_topic:='fuel'; end if;
 if operational_topic is null and prev.topic='launch' and proguard_private.mary_launch_minutes(s, prev.reply like '%horário%') is not null then operational_topic:='launch';end if;
 -- Direct opening-hours answer, based on published schedule, never a live presence assertion.
 if operational_topic is not null then
  topic:=operational_topic;needs:=true;
  if prev.topic=topic then d:=prev.service_date;end if;
  if s~'\mdepois de amanha\M' then d:=today+2;elsif s~'\mamanha\M' then d:=today+1;elsif s~'\mhoje\M' or (prev.topic=topic and prev.reply like '%É para hoje?%' and s='sim') then d:=today;end if;
  if topic='launch' then launch_minutes:=coalesce(proguard_private.mary_launch_minutes(s, prev.topic='launch' and prev.reply like '%horário%'), case when prev.topic='launch' then prev.launch_minutes end); end if;
  date_label:=case when d=today then 'hoje' when d=today+1 then 'amanhã' else to_char(d,'DD/MM/YYYY') end;
  if topic in ('fuel','maintenance','ascent','owner_support') then
   select x.vessel,x.menu,x.page_no,x.fingerprint,x.expired into selected_vessel,menu,page_no,fingerprint,menu_expired
    from proguard_private.mary_customer_vessel_menu(t.id,s,prev.launch_vessel,prev.launch_page,prev.launch_fingerprint,prev.event_at,i.provider_event_at) x;
   if menu_expired then reply:='A seleção expirou ou seu cadastro mudou. Envie de novo o que você precisa.'; needs:=false;
   elsif proguard_private.mary_owned_fleet(t.id) is null then
    reply:='Não consegui verificar uma embarcação no seu cadastro. Vou pedir à equipe que confira o vínculo com você.'; needs:=true;
   elsif topic='owner_support' and proguard_private.mary_money_question(s) then
    reply:=proguard_private.mary_customer_balance(t.id,s,selected_vessel); needs:=false; menu:=null;
   elsif topic='owner_support' and s~'\m(precisa|precisando|falta|baixo)\M' and s~'\m(abastecer|gasolina|combustivel|tanque)\M' then
    reply:=proguard_private.mary_customer_fuel_need(t.id, selected_vessel); needs:=false; menu:=null;
   elsif topic='owner_support' or (topic='fuel' and not proguard_private.mary_explicit_order(s) and s!~'Quer que eu peça') then
    reply:=proguard_private.mary_customer_status(t.id, selected_vessel); needs:=false; menu:=null;
   elsif menu is not null then
    reply:='Qual embarcação?'||E'\n\n'||menu; needs:=false; selected_vessel:=null;
   elsif topic='fuel' and (s~'(valor|preco|custa)' or (s~'\mquanto\M' and s!~'\mquanto (tem|esta)\M')) then
    reply:='Preciso confirmar o valor do abastecimento com a equipe.'||case when d is not null then ' A consulta é para '||date_label||'.' else '' end;
   elsif topic='fuel' and (proguard_private.mary_explicit_order(s) or s in ('sim','pode','pode sim','quero','pode pedir','pode abastecer')) then reply:=proguard_private.mary_customer_request_service(t.id,'fuel',i.id,selected_vessel,s); needs:=true;
   elsif topic='fuel' then reply:=proguard_private.mary_customer_fuel_need(t.id, selected_vessel); needs:=false;
   elsif topic='maintenance' then reply:=proguard_private.mary_customer_request_service(t.id,'maintenance',i.id,selected_vessel,s); needs:=true;
   else reply:=proguard_private.mary_customer_request_service(t.id,'ascent',i.id,selected_vessel,s); needs:=reply like '⬆️ *SUBIDA%'; end if;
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
     if d is not null and launch_minutes is not null then
      registered:=proguard_private.mary_customer_request_launch(t.id, selected_vessel, ((d + make_time(launch_minutes/60, launch_minutes%60, 0)) at time zone 'America/Fortaleza'));
      reply:=registered;
      needs:=registered like '🟢%' or registered like '🟡%';
     else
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
 if prev.topic in ('jetski','boat','lodging','events','restaurant','fuel','maintenance','launch','ascent','licensing','owner_support') then topic:=prev.topic;d:=prev.service_date;duration:=prev.duration_minutes;party_size:=prev.party;reply:=coalesce(greeting,'Olá!')||' Pode continuar, estou te acompanhando.';end if;
 else
  select m.topic into kb_topic from proguard_private.mary_public_match(i.message_text) m;
  explicit_topic:=case when kb_topic='jetski' then 'jetski' when kb_topic in ('passeios','perola_valor','perola','valentina','viva_vida','jean_mermoz','refugio') and s~'(valor|preco|quanto|custa|reserv|alug|loca|dispon)' then 'boat' when kb_topic='hospedagem_valor' then 'lodging' when kb_topic='eventos' and s~'(valor|preco|quanto|custa|reserv|orcamento|dispon|quero|gostaria)' then 'events' when kb_topic='restaurante' and s~'(reserv|mesa)' then 'restaurant' else null end;
  -- Short follow-ups are meaningful only within a recent service context.
  if explicit_topic is not null then topic:=explicit_topic;
  elsif prev.topic in ('jetski','boat','lodging','events','restaurant') and (s~'^(hoje|amanha|depois de amanha|para hoje|pra hoje|para amanha|pra amanha|sim|isso|esse|essa|isso mesmo|quanto|qual o valor|qual valor|qual o preco|e o valor|e o preco|[0-9]{1,3}([ ]*(h|hora|horas|minutos?|pessoas?|convidados?))?)$' or s~'^([0-9]{1,2}/[0-9]{1,2}(/[0-9]{4})?)$') then topic:=prev.topic;
  elsif proguard_private.mary_customer_status(t.id) is not null then topic:='owner_support'; reply:=proguard_private.mary_customer_help(t.id); needs:=false;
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
 insert into proguard_private.mary_contextual_turns(inbox_id,thread_id,topic,service_date,duration_minutes,party,reply,needs_review,event_at,launch_vessel,launch_fingerprint,launch_page,launch_minutes) values(i.id,t.id,topic,d,duration,party_size,reply,needs,i.provider_event_at,selected_vessel,fingerprint,case when menu is not null then page_no end,case when topic='launch' then launch_minutes end);
 return reply;
end;$function$;
