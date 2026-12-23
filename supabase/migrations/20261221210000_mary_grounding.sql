-- Backfill the menu fields present on the pilot database but absent on clean installs.
alter table proguard_private.mary_contextual_turns
 add column if not exists launch_page integer,
 add column if not exists launch_fingerprint text,
 add column if not exists launch_vessel uuid,
 add column if not exists pending_service text check (pending_service in
 ('fuel','washing','polishing','maintenance','battery','ascent','launch','offer_fuel'));

CREATE OR REPLACE FUNCTION proguard_private.mary_customer_open_care(p_vessel uuid, p_kind text, p_title text, p_note text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v proguard_private.nautical_vessels%rowtype; actor uuid; task uuid; job uuid; existing text;
begin
 select * into v from proguard_private.nautical_vessels where id=p_vessel for update;
 if not found then return 'unavailable'; end if;
 select proguard_private.mary_care_label(j.kind,j.status) into existing
  from proguard_private.garage_care_jobs j
  where j.vessel_id=v.id and j.kind=p_kind
    and (p_kind<>'maintenance' or (j.title like 'Subir %')=(p_title like 'Subir %'))
    and j.status in ('scheduled','assigned','in_progress')
  order by j.scheduled_for,j.id limit 1;
 if existing is not null then return existing; end if;
 select m.user_id into actor from public.memberships m where m.active and m.role='admin' order by m.user_id limit 1;
 if actor is null then return 'unavailable'; end if;
 insert into public.operational_tasks(department_id,title,description,created_by)
 values(v.department_id, left(p_title,200), left(p_note,4000), actor)
 returning id into task;
 if p_kind='fuel' then
  update proguard_private.nautical_vessels
   set technical_profile=jsonb_set(coalesce(technical_profile,'{}'::jsonb),'{fuel_request}','"Solicitado"'::jsonb), version=version+1, updated_at=clock_timestamp()
   where id=v.id;
 end if;
 insert into proguard_private.garage_care_jobs(batch_id,vessel_id,department_id,kind,status,title,note,scheduled_for,priority,task_id,created_by)
 values(gen_random_uuid(), v.id, v.department_id, p_kind, 'scheduled', left(p_title,160), left(coalesce(p_note,''),1000), clock_timestamp(), 'normal', case when p_kind='fuel' then task end, actor)
 returning id into job;
 insert into proguard_private.garage_care_events(job_id,vessel_id,department_id,event,note,actor_id)
 values(job, v.id, v.department_id, 'scheduled', left(coalesce(p_note,''),1000), actor);
 return 'created';
end;
$function$;

create or replace function proguard_private.mary_customer_status(p_thread uuid, p_vessel uuid default null) returns text
language plpgsql stable security definer set search_path='' as $$
declare v proguard_private.nautical_vessels%rowtype; c proguard_private.nautical_cycles%rowtype; stage text; care text; pending bigint; fleet jsonb; item jsonb; lines text:='';
begin
 fleet:=proguard_private.mary_owned_fleet(p_thread);
 if p_vessel is null and coalesce(jsonb_array_length(fleet),0)>1 then
  for item in select value from jsonb_array_elements(fleet) loop
   lines:=lines||case when lines='' then '' else E'\n\n' end||proguard_private.mary_customer_status(p_thread,(item->>'id')::uuid);
  end loop;
  return nullif(lines,'');
 end if;
 select * into v from proguard_private.nautical_vessels
  where id=coalesce(p_vessel, proguard_private.mary_customer_one_vessel(p_thread))
    and id in (select (value->>'id')::uuid from jsonb_array_elements(coalesce(fleet,'[]'::jsonb)));
 if not found then return null; end if;
 select * into c from proguard_private.nautical_cycles cycle where cycle.vessel_id=v.id and cycle.stage<>'returned';
 stage:=case c.stage when 'requested' then 'descida solicitada' when 'preparing' then 'em preparação' when 'ready' then 'pronta' when 'navigating' then 'na água' when 'ascent' then 'em subida' else 'guardada' end;
 select string_agg(proguard_private.mary_care_label(j.kind,j.status), E'\n' order by j.scheduled_for,j.id) into care
  from proguard_private.garage_care_jobs j
  where j.vessel_id=v.id and j.status in ('scheduled','assigned','in_progress');
 pending:=proguard_private.nautical_open_balance(v.id);
 return '🛥️ *'||v.name||'*'||E'\n\n'||
  '📍 *Situação:* '||stage||E'\n'||
  '⛽ *Gasolina registrada:* '||coalesce(v.fuel_percent::text||'%', 'não informado')||E'\n'||
  case when c.planned_departure is not null then '🌊 *Descida prevista para:* '||to_char(c.planned_departure at time zone 'America/Fortaleza','DD/MM HH24:MI')||E'\n' else '' end||
  case when v.technical_profile->>'fuel_request'='Solicitado' then '⛽ Abastecimento já solicitado.'||E'\n' else '' end||
  case when care is not null then '🧽 *Zeladoria:*'||E'\n'||care||E'\n' else '' end||
  case when pending>0 then '💳 *Pendência:* '||proguard_private.mary_brl(pending)||E'\n' else '' end||
  E'\nPosso pedir descida, subida, abastecimento, lavagem ou manutenção.';
end;
$$;
CREATE OR REPLACE FUNCTION proguard_private.mary_customer_fuel_need(p_thread uuid, p_vessel uuid DEFAULT NULL::uuid)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
 label:=coalesce(v.fuel_percent::text||'%', 'não informado');
 low:=v.fuel_percent is not null and v.fuel_percent <= coalesce(v.fuel_warning_percent, 25);
 if v.technical_profile->>'fuel_request'='Solicitado' then
  return '⛽ *'||v.name||'*'||E'\n\n'||'Último nível registrado: '||label||'.'||E'\n'||'Já existe um abastecimento solicitado. Não abri outro pedido.';
 end if;
 if v.fuel_percent is null then
  return '⛽ *'||v.name||'*'||E'\n\n'||'Não há nível de gasolina registrado. Não pedi abastecimento.';
 end if;
 if low then
  return '⛽ *'||v.name||'*'||E'\n\n'||'Sim. Último nível registrado: '||label||'.'||E'\n'||'Quer que eu peça o abastecimento?';
 end if;
 return '⛽ *'||v.name||'*'||E'\n\n'||'Não. Último nível registrado: '||label||'.'||E'\n'||'Não pedi abastecimento.';
end;
$function$;

CREATE OR REPLACE FUNCTION proguard_private.mary_customer_request_service(p_thread uuid, p_kind text, p_inbox uuid, p_vessel uuid DEFAULT NULL::uuid, p_text text DEFAULT NULL::text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v proguard_private.nautical_vessels%rowtype; c proguard_private.nautical_cycles%rowtype; care_kind text; title text; opened text; fleet jsonb;
begin
 fleet:=proguard_private.mary_owned_fleet(p_thread);
 select * into v from proguard_private.nautical_vessels
  where id=coalesce(p_vessel, proguard_private.mary_customer_one_vessel(p_thread))
    and id in (select (value->>'id')::uuid from jsonb_array_elements(coalesce(fleet,'[]'::jsonb)))
  for update;
 if not found then
  return case p_kind
   when 'fuel' then 'Vou confirmar com nossa equipe se conseguimos abastecer sua embarcação. É para hoje?'
   when 'ascent' then 'Vou encaminhar a solicitação de subida para a equipe. Qual é o nome da embarcação?'
   else 'Vou consultar nossa equipe sobre esse serviço na sua embarcação.' end;
 end if;
 if p_kind='ascent' then
  select * into c from proguard_private.nautical_cycles cycle where cycle.vessel_id=v.id and cycle.stage<>'returned';
  if not found then
   return '🛥️ *'||v.name||'* está guardada. Se quiser sair, peça a descida.';
  elsif c.stage='ascent' then
   return '⬆️ *'||v.name||'* já está em subida. A equipe segue com o recolhimento.';
  elsif c.stage<>'navigating' then
   return '🛥️ *'||v.name||'* ainda não está na água. A situação atual é '||case c.stage when 'requested' then 'descida solicitada' when 'preparing' then 'em preparação' when 'ready' then 'pronta' else c.stage end||'.';
  end if;
  opened:=proguard_private.mary_customer_open_care(v.id,'maintenance','Subir '||v.name,'Pedido de subida do proprietário no WhatsApp para '||v.name||'.');
  if opened is null or opened='unavailable' then
   return 'Não consegui registrar o pedido no sistema. Vou encaminhar para conferência da equipe.';
  elsif opened<>'created' then
   return '🛥️ *'||v.name||'*'||E'\n\n'||opened||'. A equipe já tem esse pedido.';
  end if;
  return '⬆️ *SUBIDA SOLICITADA*'||E'\n\n'||'🚤 *Embarcação:* '||v.name||E'\n'||'A equipe vai confirmar a subida quando a embarcação voltar.';
 end if;
 if p_kind='fuel' then
  care_kind:='fuel'; title:='Abastecer '||v.name;
 elsif coalesce(p_text,'')~'\m(lavar|lavagem|limpeza)\M' then
  care_kind:='washing'; title:='Lavar '||v.name;
 elsif coalesce(p_text,'')~'\m(polir|polimento)\M' then
  care_kind:='polishing'; title:='Polir '||v.name;
 elsif coalesce(p_text,'')~'\m(bateria)\M' then
  care_kind:='battery'; title:='Bateria '||v.name;
 else
  care_kind:='maintenance'; title:='Atender '||v.name;
 end if;
 opened:=proguard_private.mary_customer_open_care(v.id, care_kind, title, 'Pedido do proprietário no WhatsApp: '||care_kind||' para '||v.name||'.');
 if opened is null or opened='unavailable' then
   return 'Não consegui registrar o pedido no sistema. Vou encaminhar para conferência da equipe.';
  elsif opened<>'created' then
   return '🛥️ *'||v.name||'*'||E'\n\n'||opened||'. A equipe já tem esse pedido.';
  end if;
 if p_kind='fuel' then
  return '⛽ *ABASTECIMENTO SOLICITADO*'||E'\n\n'||'🚤 *Embarcação:* '||v.name||E'\n'||'⛽ *Último nível registrado:* '||coalesce(v.fuel_percent::text||'%', 'não informado')||E'\n'||'O pedido foi registrado e aguarda a equipe.';
 end if;
 return '🔧 *PEDIDO REGISTRADO*'||E'\n\n'||'🚤 *Embarcação:* '||v.name||E'\n'||title||'. Aguarde a confirmação da zeladoria.';
end;
$function$;

CREATE OR REPLACE FUNCTION proguard_private.mary_status_question(p_text text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
 select (
   coalesce(p_text,'')~'\m(gasolina|combustivel|diesel|tanque)\M'
   or coalesce(p_text,'')~'\m(status da embarcacao|situacao da embarcacao|meu jetski|minha moto aquatica|nivel de gasolina|quanto tem de gasolina|quanto tem de combustivel|minha embarcacao|meu jet|meu jet ski|minha lancha|meu barco|ja lavaram|ja lavou|ja desceu|ja subiu|ja voltou|ja abasteceram)\M'
  )
  and coalesce(p_text,'')!~'\m(alugar|locar|locacao|aluguel|passeio|vender|comprar)\M'
  and not proguard_private.mary_explicit_order(p_text)
  and not proguard_private.mary_fuel_request(p_text)
  and not proguard_private.mary_money_question(p_text)
$function$;

CREATE OR REPLACE FUNCTION proguard_private.mary_operational_intent(p_text text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
select case
 when proguard_private.mary_money_question(p_text) then 'owner_support'
 when p_text~'\m(abastecer|abastecimento|abasteco|abasteca|abastece|abastecem|abastecam|reabastecer|encher o tanque|completar o tanque)\M' then
  case when p_text~'\m(precisa|necessario|precisando|falta|baixo|nivel|ja abasteceram)\M' then 'owner_support' else 'fuel' end
 when p_text~'\m(meus jets|meus barcos|minhas embarcacoes|minhas lanchas|minha moto aquatica|meu jet)\M'
    and p_text~'\m(onde|situacao|status|quais|como|quantos|quantas)\M' then 'owner_support'
 when proguard_private.mary_fuel_request(p_text) then 'fuel'
 when coalesce(p_text,'')~'\m(habilitacao|habilitar|carteira nautica|tirar arrais|tirar motonauta|curso de arrais|curso de motonauta|arrais|motonauta)\M' and coalesce(p_text,'')!~'\m(precisa|preciso|exige|obrigatorio|necessario|sem)\M.{0,50}\m(habilitacao|carteira)\M' then 'licensing'
 when coalesce(p_text,'')~'\m(abastecer|abastecimento|gasolina|diesel|combustivel|abastecem|abastece)\M' and p_text~'\m(preco|custa|quanto custa|valor|vendem|fornecem|voces abastecem)\M' then 'fuel'
 when coalesce(p_text,'')~'\m(desca|baixar o jet|por na agua|bota na agua|coloca na agua)\M' then 'launch'
 when coalesce(p_text,'')~'\m(suba|recolha|retirar .* da agua|tirar .* da agua)\M' then 'ascent'
 when coalesce(p_text,'')~'\m(lave|polir|fazer a revisao)\M' then 'maintenance'
 when proguard_private.mary_status_question(p_text) then 'owner_support'
 when proguard_private.mary_need_question(p_text) and coalesce(p_text,'')~'\m(abastecer|lavar|lavagem|descer|descida|subir|subida|manutencao)\M' then 'owner_support'
 when coalesce(p_text,'')~'\m(descer|descida|colocar na agua|botar na agua|lancar na agua|preparar o jet|preparar a embarcacao|quero descer)\M' then 'launch'
 when coalesce(p_text,'')~'\m(subir|subida|retirar da agua|tirar da agua|recolher|buscar a embarcacao|guardar o jet|quero subir)\M' then 'ascent'
 when coalesce(p_text,'')~'\m(manutencao|revisao|consertar|reparo|lavagem|lavar|limpeza|polimento|polir|bateria|giro motor|zeladoria|motor quebrou)\M' then 'maintenance'
 when coalesce(p_text,'')~'\m(status da embarcacao|meu jetski|nivel de gasolina|quanto tem de gasolina|minha embarcacao|meu jet|meu jet ski|minha lancha|meu barco)\M'
   and coalesce(p_text,'')!~'\m(alugar|locar|locacao|aluguel|passeio|vender|comprar)\M' then 'owner_support'
 else null end
$function$;

CREATE OR REPLACE FUNCTION public.mary_semantic_claim(p_limit integer)
 RETURNS TABLE(inbox_id uuid, lease uuid, input jsonb)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r record;k uuid;facts jsonb;history jsonb;available int;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Worker only' using errcode='42501';end if;
 if p_limit is null or p_limit not between 1 and 3 then raise exception 'Invalid batch' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended('mary-semantic-claim',0));
 update proguard_private.mary_semantic_jobs j set state='failed',error_code='timeout',finished_at=clock_timestamp() where j.state='leased' and j.started_at<now()-interval '25 seconds';
 select greatest(0,100-count(*)::int) into available from proguard_private.mary_semantic_jobs j where j.started_at>now()-interval '24 hours';
 select coalesce(jsonb_agg(jsonb_build_object('topic',x.topic,'answer',x.answer) order by x.topic),'[]'::jsonb) into facts from (select topic,answer from proguard_private.mary_public_kb where enabled order by priority desc limit 50)x;
 for r in select i.* from proguard_private.channel_inbox i where i.group_ref is null and i.status='queued' and i.received_at>now()-interval '2 minutes' and proguard_private.mary_semantic_allowed(i.id)
 and not exists(select 1 from proguard_private.mary_semantic_jobs j where j.inbox_id=i.id)
 and not exists(select 1 from proguard_private.channel_inbox n where n.department_id=i.department_id and n.group_ref is not distinct from i.group_ref and n.status='queued' and (n.channel,n.provider_account_id,n.provider_recipient_id,n.sender_ref)=(i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref) and (n.provider_event_at,n.received_at,n.id)>(i.provider_event_at,i.received_at,i.id))
 order by i.received_at,i.id limit least(p_limit,available) for update of i skip locked loop
  k:=gen_random_uuid();
  select coalesce(jsonb_agg(jsonb_build_object('message',x.msg,'goal',x.goal,'question',x.question) order by x.event_at,x.received_at),'[]'::jsonb) into history from (
   select h.provider_event_at event_at,h.received_at,case when h.message_kind='audio' then proguard_private.mary_audio_text(h.id) else h.message_text end msg,j.goal,j.question
   from proguard_private.channel_inbox h left join proguard_private.mary_semantic_jobs j on j.inbox_id=h.id and j.state='ready'
   where h.department_id=r.department_id and h.group_ref is not distinct from r.group_ref and (h.channel,h.provider_account_id,h.provider_recipient_id,h.sender_ref)=(r.channel,r.provider_account_id,r.provider_recipient_id,r.sender_ref) and (h.provider_event_at,h.received_at,h.id)<(r.provider_event_at,r.received_at,r.id) and h.provider_event_at>r.provider_event_at-interval '24 hours'
   and proguard_private.mary_semantic_safe_text(case when h.message_kind='audio' then proguard_private.mary_audio_text(h.id) else h.message_text end)
   order by h.provider_event_at desc,h.received_at desc limit 8)x;
  insert into proguard_private.mary_semantic_jobs(inbox_id,lease,state) values(r.id,k,'leased');
  return query select r.id,k,jsonb_build_object('message',case when r.message_kind='audio' then proguard_private.mary_audio_text(r.id) else r.message_text end,'history',history,'facts',facts,'local_date',(r.provider_event_at at time zone 'America/Fortaleza')::date);
 end loop;
end;$function$;

CREATE OR REPLACE FUNCTION proguard_private.mary_contextual_turn(p_inbox uuid, p_thread uuid)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare pending text; service_text text; blocked boolean; followup boolean; accepting boolean; fleet jsonb; total int; chosen int; selected_vessel uuid; fingerprint text; page_no int:=0; menu text; choice_input boolean; menu_expired boolean; launch_minutes int; registered text; i proguard_private.channel_inbox%rowtype;t proguard_private.mary_threads%rowtype;prev proguard_private.mary_contextual_turns%rowtype;s text; topic text; explicit_topic text; d date; duration int; party_size int; parts text[]; local_now timestamp; today date; h int; close_h int; reply text; needs boolean:=false; kb_topic text; prior_topic text; date_label text; jetski_info text; greeting text; operational_topic text; recently_introduced boolean; raw_normalized text;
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
 select * into prev from proguard_private.mary_contextual_turns ct where ct.thread_id=t.id and exists(select 1 from proguard_private.channel_inbox src where src.id=ct.inbox_id and src.group_ref is not distinct from i.group_ref) and ct.event_at<=i.provider_event_at and ct.event_at>i.provider_event_at-interval '2 hours' order by ct.event_at desc,ct.created_at desc limit 1;
 if found and exists(select 1 from proguard_private.mary_inbound_drafts d0 join proguard_private.channel_inbox q0 on q0.id=d0.inbox_id where d0.thread_id=t.id and d0.reason<>'contextual_turn' and q0.provider_event_at>prev.event_at and q0.provider_event_at<=i.provider_event_at) then prev:=null;end if;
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
 if pending is not null and (not followup or prev.launch_fingerprint is distinct from md5(proguard_private.mary_owned_fleet(t.id)::text)) then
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
 if prev.topic in ('jetski','boat','lodging','events','restaurant','fuel','maintenance','launch','ascent','licensing','owner_support') then topic:=prev.topic;d:=prev.service_date;duration:=prev.duration_minutes;party_size:=prev.party;reply:=coalesce(greeting,'Olá!')||' Pode continuar, estou te acompanhando.';end if;
 else
  select m.topic into kb_topic from proguard_private.mary_public_match(i.message_text) m;
  explicit_topic:=case when kb_topic='jetski' then 'jetski' when kb_topic in ('passeios','perola_valor','perola','valentina','viva_vida','jean_mermoz','refugio') and s~'(valor|preco|quanto|custa|reserv|alug|loca|dispon)' then 'boat' when kb_topic='hospedagem_valor' then 'lodging' when kb_topic='eventos' and s~'(valor|preco|quanto|custa|reserv|orcamento|dispon|quero|gostaria)' then 'events' when kb_topic='restaurante' and s~'(reserv|mesa)' then 'restaurant' else null end;
  -- Short follow-ups are meaningful only within a recent service context.
  if explicit_topic is not null then topic:=explicit_topic;
  elsif prev.topic in ('jetski','boat','lodging','events','restaurant') and (s~'^(hoje|amanha|depois de amanha|para hoje|pra hoje|para amanha|pra amanha|sim|isso|esse|essa|isso mesmo|quanto|qual o valor|qual valor|qual o preco|e o valor|e o preco|[0-9]{1,3}([ ]*(h|hora|horas|minutos?|pessoas?|convidados?))?)$' or s~'^([0-9]{1,2}/[0-9]{1,2}(/[0-9]{4})?)$') then topic:=prev.topic;
  elsif kb_topic is not null then return null;
  elsif s in ('e o valor','e o preco','quanto custa','qual o preco','qual o valor','quanto fica') then
   topic:='owner_support'; reply:='De qual serviço você quer saber o valor?';
  elsif s in ('obrigado','obrigada','valeu','muito obrigado','muito obrigada') then topic:='greeting'; reply:='Por nada! Se precisar, estou por aqui.';
  elsif s in ('ajuda','menu','opcoes','o que voce faz') and proguard_private.mary_owned_fleet(t.id) is not null then topic:='owner_support'; reply:=proguard_private.mary_customer_help(t.id); needs:=false;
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
  if topic in ('owner_support','greeting') then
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
 insert into proguard_private.mary_contextual_turns(inbox_id,thread_id,topic,service_date,duration_minutes,party,reply,needs_review,event_at,launch_vessel,launch_fingerprint,launch_page,launch_minutes,pending_service) values(i.id,t.id,topic,d,duration,party_size,reply,needs,i.provider_event_at,selected_vessel,fingerprint,case when menu is not null then page_no end,case when topic='launch' then launch_minutes end,case when menu is not null or pending='offer_fuel' or (topic='launch' and selected_vessel is not null) then pending end);
 return reply;
end;
$function$;
