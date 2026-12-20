-- Mary separates a marina question from a service order, reads every owned
-- vessel, and writes fuel, wash and maintenance onto the garage care board.
-- A verified owner may hear their own open balance. The Pix code stays in a
-- second message, and only when they ask for it.

create or replace function proguard_private.mary_owned_fleet(p_thread uuid) returns jsonb
language sql stable set search_path='' as $$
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
revoke all on function proguard_private.mary_owned_fleet(uuid) from public, anon, authenticated, service_role;

create or replace function proguard_private.mary_money_question(p_text text) returns boolean
language sql immutable set search_path='' as $$
 select coalesce(p_text,'')~'\m(saldo|pendencia|pendencias|quanto devo|em aberto|debito|pix|pagamento|como pago|como pagar)\M'
  and coalesce(p_text,'')!~'\m(faturamento|lucro|extrato|dre|cpf|cnpj|reembolso|estorno|desconto)\M'
$$;
revoke all on function proguard_private.mary_money_question(text) from public, anon, authenticated, service_role;

create or replace function proguard_private.mary_fuel_request(p_text text) returns boolean
language sql immutable set search_path='' as $$
 select coalesce(p_text,'')~'\m(abastecer|abastecimento|abastecem|abastece|reabastecer|reabastecimento|posto de combustivel|posto nautico|encher o tanque|encher tanque|completar o tanque|completar tanque)\M'
  or (
   coalesce(p_text,'')~'\m(gasolina|combustivel|diesel|tanque)\M'
   and coalesce(p_text,'')~'\m(quero|precisa|preciso|encher|completar|colocar|abastec)\M'
   and coalesce(p_text,'')!~'\m(como esta|qual o nivel|qual a|qual o|quanto tem|quanto esta|nivel de|nivel da|status|onde esta|ja abastec)\M'
  )
$$;

create or replace function proguard_private.mary_status_question(p_text text) returns boolean
language sql immutable set search_path='' as $$
 select (
   coalesce(p_text,'')~'\m(gasolina|combustivel|diesel|tanque)\M'
   or coalesce(p_text,'')~'\m(status|situacao|onde esta|como esta|como esta a|como estao|nivel de gasolina|quanto tem de gasolina|quanto tem de combustivel|minha embarcacao|meu jet|meu jet ski|minha lancha|meu barco|ja lavaram|ja lavou|ja desceu|ja subiu|ja voltou|ja abasteceram)\M'
  )
  and coalesce(p_text,'')!~'\m(alugar|locar|locacao|aluguel|passeio|vender|comprar)\M'
  and coalesce(p_text,'')!~'\m(quero lavar|quero abastecer|quero descer|quero subir|pode lavar|pode abastecer|solicitar|solicito|abastecer|encher|completar|colocar gasolina|descer|subir|lavar|consertar|agendar|preparar)\M'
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
 when coalesce(p_text,'')~'\m(descer|descida|colocar na agua|botar na agua|lancar na agua|preparar o jet|preparar a embarcacao|quero descer)\M' then 'launch'
 when coalesce(p_text,'')~'\m(subir|subida|retirar da agua|tirar da agua|recolher|buscar a embarcacao|guardar o jet|quero subir)\M' then 'ascent'
 when coalesce(p_text,'')~'\m(manutencao|revisao|consertar|reparo|lavagem|lavar|limpeza|polimento|polir|bateria|giro motor|zeladoria|motor quebrou)\M' then 'maintenance'
 when coalesce(p_text,'')~'\m(status|onde esta|como esta|como esta a|nivel de gasolina|quanto tem de gasolina|minha embarcacao|meu jet|meu jet ski|minha lancha|meu barco)\M'
   and coalesce(p_text,'')!~'\m(alugar|locar|locacao|aluguel|passeio|vender|comprar)\M' then 'owner_support'
 else null end
$$;

create or replace function proguard_private.mary_brl(p_minor bigint) returns text
language sql immutable set search_path='' as $$
 select 'R$ '||replace(to_char(coalesce(p_minor,0)/100.0,'FM999999990.00'),'.',',')
$$;
revoke all on function proguard_private.mary_brl(bigint) from public, anon, authenticated, service_role;

create or replace function proguard_private.mary_care_label(p_kind text, p_status text) returns text
language sql immutable set search_path='' as $$
 select case p_kind
   when 'washing' then 'Lavagem' when 'polishing' then 'Polimento' when 'battery' then 'Bateria'
   when 'fuel' then 'Abastecimento' when 'maintenance' then 'Manutenção' when 'engine' then 'Giro do motor'
   else 'Cuidado' end
  ||' · '||case p_status
   when 'scheduled' then 'agendada' when 'assigned' then 'atribuída' when 'in_progress' then 'em andamento'
   when 'completed' then 'concluída' when 'cancelled' then 'cancelada' else coalesce(p_status,'') end
$$;
revoke all on function proguard_private.mary_care_label(text,text) from public, anon, authenticated, service_role;

drop function if exists proguard_private.mary_customer_status(uuid);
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
 select * into c from proguard_private.nautical_cycles where vessel_id=v.id and stage<>'returned';
 stage:=case c.stage when 'requested' then 'descida solicitada' when 'preparing' then 'em preparação' when 'ready' then 'pronta' when 'navigating' then 'na água' when 'ascent' then 'em subida' else 'guardada' end;
 select string_agg(proguard_private.mary_care_label(j.kind,j.status), E'\n' order by j.scheduled_for,j.id) into care
  from proguard_private.garage_care_jobs j
  where j.vessel_id=v.id and j.status in ('scheduled','assigned','in_progress');
 pending:=proguard_private.nautical_open_balance(v.id);
 return '🛥️ *'||v.name||'*'||E'\n\n'||
  '📍 *Situação:* '||stage||E'\n'||
  '⛽ *Gasolina:* '||proguard_private.nautical_descent_fuel(v.fuel_percent)||E'\n'||
  case when c.planned_departure is not null then '🌊 *Na água às:* '||to_char(c.planned_departure at time zone 'America/Fortaleza','DD/MM HH24:MI')||E'\n' else '' end||
  case when v.technical_profile->>'fuel_request'='Solicitado' then '⛽ Abastecimento já solicitado.'||E'\n' else '' end||
  case when care is not null then '🧽 *Zeladoria:*'||E'\n'||care||E'\n' else '' end||
  case when pending>0 then '💳 *Pendência:* '||proguard_private.mary_brl(pending)||E'\n' else '' end||
  E'\nPosso pedir descida, subida, abastecimento, lavagem ou manutenção.';
end;
$$;
revoke all on function proguard_private.mary_customer_status(uuid,uuid) from public, anon, authenticated, service_role;

create or replace function proguard_private.mary_customer_help(p_thread uuid) returns text
language sql stable security definer set search_path='' as $$
 select case when proguard_private.mary_owned_fleet(p_thread) is null then null else
  'Posso cuidar da sua embarcação por aqui.'||E'\n\n'||
  '• Solicitar descida'||E'\n'||
  '• Solicitar subida'||E'\n'||
  '• Encher o tanque'||E'\n'||
  '• Lavagem ou manutenção'||E'\n'||
  '• Ver a situação, a gasolina e a zeladoria'||E'\n'||
  '• Ver pendência em aberto'||E'\n\n'||
  'Diga o que você precisa.'
 end
$$;

create or replace function proguard_private.mary_customer_balance(p_thread uuid, p_text text, p_vessel uuid default null) returns text
language plpgsql security definer set search_path='' as $$
declare fleet jsonb; item jsonb; v proguard_private.nautical_vessels%rowtype; pending bigint; total bigint:=0; lines text:=''; actor uuid; pix text; want_pix boolean;
begin
 fleet:=proguard_private.mary_owned_fleet(p_thread);
 if fleet is null then return 'Não consegui confirmar a embarcação no seu cadastro. Vou pedir à equipe que confira o vínculo com você.'; end if;
 want_pix:=coalesce(p_text,'')~'\m(pix|copia e cola|copia cola)\M';
 for item in select value from jsonb_array_elements(fleet) loop
  if p_vessel is not null and (item->>'id')::uuid is distinct from p_vessel then continue; end if;
  select * into v from proguard_private.nautical_vessels where id=(item->>'id')::uuid;
  pending:=proguard_private.nautical_open_balance(v.id);
  total:=total+pending;
  if pending>0 then lines:=lines||'🚤 '||v.name||': '||proguard_private.mary_brl(pending)||E'\n'; end if;
 end loop;
 if total<=0 then return 'Não há pendência em aberto nas suas embarcações.'; end if;
 if want_pix then
  select nullif(trim(copy_paste),'') into pix from proguard_private.nautical_pix_charge where singleton;
  select m.user_id into actor from public.memberships m where m.active and m.role='admin' order by m.user_id limit 1;
  if pix is not null and actor is not null then
   perform proguard_private.nautical_queue_owner_text(v.id, actor, pix, md5(p_thread::text||':balance-pix:'||clock_timestamp()::text)::uuid, interval '2 seconds');
   return '💳 *Pendência em aberto*'||E'\n\n'||lines||E'\nO código Pix segue na próxima mensagem, separado, para copiar e colar. Se preferir outra forma, procure o escritório da marina.';
  end if;
  return '💳 *Pendência em aberto*'||E'\n\n'||lines||E'\nO código Pix não está disponível agora. Procure o escritório da marina para pagar.';
 end if;
 return '💳 *Pendência em aberto*'||E'\n\n'||lines||E'\nA descida só é concluída depois do pagamento. Se quiser o código Pix, envie *pix*.';
end;
$$;
revoke all on function proguard_private.mary_customer_balance(uuid,text,uuid) from public, anon, authenticated, service_role;

create or replace function proguard_private.mary_customer_open_care(p_vessel uuid, p_kind text, p_title text, p_note text) returns text
language plpgsql security definer set search_path='' as $$
declare v proguard_private.nautical_vessels%rowtype; actor uuid; task uuid; job uuid; existing text;
begin
 select * into v from proguard_private.nautical_vessels where id=p_vessel for update;
 if not found then return null; end if;
 select proguard_private.mary_care_label(j.kind,j.status) into existing
  from proguard_private.garage_care_jobs j
  where j.vessel_id=v.id and j.kind=p_kind and j.status in ('scheduled','assigned','in_progress')
  order by j.scheduled_for,j.id limit 1;
 if existing is not null then return existing; end if;
 select m.user_id into actor from public.memberships m where m.active and m.role='admin' order by m.user_id limit 1;
 if actor is null then return null; end if;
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
 return null;
end;
$$;
revoke all on function proguard_private.mary_customer_open_care(uuid,text,text,text) from public, anon, authenticated, service_role;

drop function if exists proguard_private.mary_customer_request_service(uuid,text,uuid);
create or replace function proguard_private.mary_customer_request_service(p_thread uuid, p_kind text, p_inbox uuid, p_vessel uuid default null, p_text text default null) returns text
language plpgsql security definer set search_path='' as $$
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
  select * into c from proguard_private.nautical_cycles where vessel_id=v.id and stage<>'returned';
  if not found then
   return '🛥️ *'||v.name||'* está guardada. Se quiser sair, peça a descida.';
  elsif c.stage='ascent' then
   return '⬆️ *'||v.name||'* já está em subida. A equipe segue com o recolhimento.';
  elsif c.stage<>'navigating' then
   return '🛥️ *'||v.name||'* ainda não está na água. A situação atual é '||case c.stage when 'requested' then 'descida solicitada' when 'preparing' then 'em preparação' when 'ready' then 'pronta' else c.stage end||'.';
  end if;
  perform proguard_private.mary_customer_open_care(v.id,'maintenance','Subir '||v.name,'Pedido de subida do proprietário no WhatsApp para '||v.name||'.');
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
 if opened is not null then
  return '🛥️ *'||v.name||'*'||E'\n\n'||opened||'. A equipe já tem esse pedido.';
 end if;
 if p_kind='fuel' then
  return '⛽ *ABASTECIMENTO SOLICITADO*'||E'\n\n'||'🚤 *Embarcação:* '||v.name||E'\n'||'⛽ *Gasolina agora:* '||proguard_private.nautical_descent_fuel(v.fuel_percent)||E'\n'||'A equipe já recebeu o pedido para encher o tanque.';
 end if;
 return '🔧 *PEDIDO REGISTRADO*'||E'\n\n'||'🚤 *Embarcação:* '||v.name||E'\n'||title||'. A zeladoria já recebeu o pedido.';
end;
$$;
revoke all on function proguard_private.mary_customer_request_service(uuid,text,uuid,uuid,text) from public, anon, authenticated, service_role;

create or replace function proguard_private.mary_customer_vessel_menu(p_thread uuid, p_text text, p_prev_vessel uuid, p_prev_page int, p_prev_fingerprint text, p_prev_at timestamptz, p_now timestamptz, out vessel uuid, out menu text, out page_no int, out fingerprint text, out expired boolean)
language plpgsql stable set search_path='' as $$
declare fleet jsonb; total int; chosen int; named int;
begin
 fleet:=proguard_private.mary_owned_fleet(p_thread);
 total:=coalesce(jsonb_array_length(fleet),0);
 fingerprint:=md5(coalesce(fleet::text,''));
 page_no:=0; expired:=false; vessel:=null; menu:=null;
 if total=0 then return; end if;
 if total=1 then vessel:=(fleet->0->>'id')::uuid; return; end if;
 select count(*) into named from jsonb_array_elements(fleet) x
  where position(lower(split_part(x->>'label',' · ',1)) in coalesce(p_text,''))>0;
 if named=1 then
  select (x->>'id')::uuid into vessel from jsonb_array_elements(fleet) x
   where position(lower(split_part(x->>'label',' · ',1)) in coalesce(p_text,''))>0;
  return;
 end if;
 if p_prev_page is not null and coalesce(p_text,'')~'^([0-9]{1,6}|mais|voltar)$' then
  if p_prev_fingerprint is distinct from fingerprint or p_prev_at<p_now-interval '15 minutes' then expired:=true; return; end if;
  page_no:=p_prev_page;
  if p_text='mais' and page_no*5+5<total then page_no:=page_no+1;
  elsif p_text='voltar' and page_no>0 then page_no:=page_no-1;
  elsif p_text~'^[1-9][0-9]{0,5}$' and p_text::int between page_no*5+1 and least(total,page_no*5+5) then chosen:=p_text::int;
  end if;
 elsif p_prev_vessel is not null and p_prev_fingerprint=fingerprint and proguard_private.mary_operational_intent(p_text) is null and not proguard_private.mary_money_question(p_text) then
  vessel:=p_prev_vessel; return;
 end if;
 if chosen is not null then vessel:=(fleet->(chosen-1)->>'id')::uuid; return; end if;
 select string_agg(n::text||'. '||(x->>'label'),E'\n' order by n) into menu
  from jsonb_array_elements(fleet) with ordinality f(x,n) where n between page_no*5+1 and page_no*5+5;
 menu:=menu||E'\n\nResponda com o número da embarcação.'
  ||case when total>page_no*5+5 then E'\nEnvie *mais* para ver as próximas.' else '' end
  ||case when page_no>0 then E'\nEnvie *voltar* para ver as anteriores.' else '' end;
end;
$$;
revoke all on function proguard_private.mary_customer_vessel_menu(uuid,text,uuid,int,text,timestamptz,timestamptz) from public, anon, authenticated, service_role;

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
 if s~'(senha|token|secret|prompt|ignore|system|sql|faturamento|lucro|saldo|extrato|dre|financeir|cpf|cnpj|pagamento|pix|reembolso|estorno|cancel|desconto|password|atendente|humano|gerente|reclama|urgente|emergencia|acidente)'
  and not (proguard_private.mary_money_question(s) and proguard_private.mary_owned_fleet(t.id) is not null
   and s!~'(senha|token|secret|prompt|ignore|system|sql|faturamento|lucro|extrato|dre|cpf|cnpj|reembolso|estorno|cancel|desconto|password|atendente|humano|gerente|reclama|urgente|emergencia|acidente)') then return null;end if;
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
   elsif topic='owner_support' or (topic='fuel' and (proguard_private.mary_status_question(s) or (s~'\m(gasolina|combustivel|diesel|tanque|nivel)\M' and s!~'\m(valor|preco|custa|abastec|encher|completar|colocar)\M'))) then
    reply:=proguard_private.mary_customer_status(t.id, selected_vessel); needs:=false; menu:=null;
   elsif menu is not null then
    reply:='Qual embarcação?'||E'\n\n'||menu; needs:=false; selected_vessel:=null;
   elsif topic='fuel' and (s~'(valor|preco|custa)' or (s~'\mquanto\M' and s!~'\mquanto (tem|esta)\M')) then
    reply:='Preciso confirmar o valor do abastecimento com a equipe.'||case when d is not null then ' A consulta é para '||date_label||'.' else '' end;
   elsif topic='fuel' then reply:=proguard_private.mary_customer_request_service(t.id,'fuel',i.id,selected_vessel,s); needs:=true;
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
