-- Disambiguate the summary join from the local cycle record.
CREATE OR REPLACE FUNCTION proguard_private.nautical_staff_dispatch(p_inbox uuid, p_thread uuid, p_staff uuid, p_text text)
 RETURNS TABLE(dept uuid, reply text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare pieces text[]; op text; target text; v proguard_private.nautical_vessels%rowtype; c proguard_private.nautical_cycles%rowtype; d uuid; matches integer; payload jsonb; operation text; ev text; field text; raw text; result jsonb; fallback uuid; summary text; n bigint;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Worker only' using errcode='42501';end if;
 pieces:=regexp_split_to_array(trim(p_text),'[[:space:]]*[|][[:space:]]*');op:=proguard_private.mary_public_question_normalize(pieces[1]);
 if op not in ('embarcacoes','operacao nautica','embarcacao','iniciar preparacao','iniciar descida','marcar pronta','marcar navegando','iniciar subida','marcar retornada','giro motor','registrar giro motor','atualizar embarcacao','nova solicitacao nautica') then return;end if;
 select coalesce(m.department_id,t.department_id) into fallback from public.memberships m join proguard_private.mary_proactive_contacts x on x.staff_user=m.user_id and x.thread_id=p_thread join proguard_private.mary_threads t on t.id=x.thread_id where m.user_id=p_staff and m.active;
 if fallback is null or not proguard_private.mary_staff_channel_allowed(p_staff,p_thread,fallback) then return;end if;
 if op in ('embarcacoes','operacao nautica') then
  select string_agg(s.label||': '||s.n::text,E'\n' order by s.idx) into summary from (
   select x.label,x.idx,count(latest.id) n from (values ('requested','Solicitações',1),('preparing','Preparando',2),('ready','Prontas',3),('navigating','Navegando',4),('ascent','Subida',5),('returned','Retornadas',6)) x(stage,label,idx)
   left join (select v0.department_id,z.id,z.stage from proguard_private.nautical_vessels v0 cross join lateral (select c0.id,c0.stage from proguard_private.nautical_cycles c0 where c0.vessel_id=v0.id order by c0.requested_at desc limit 1) z where proguard_private.mary_staff_channel_allowed(p_staff,p_thread,v0.department_id)) latest on latest.stage=x.stage group by x.label,x.idx
  ) s;
  return query select fallback,'Operação náutica — ERP'||E'\n\n'||coalesce(summary,'Sem registros')||E'\n\nUse /mary embarcação | nome ou registro. Detalhes: https://proguard-erp.vercel.app/erp/embarcacoes';return;
 end if;
 if cardinality(pieces)<2 then return query select fallback,'Informe nome exato ou registro: /mary embarcação | nome ou registro.';return;end if;
 target:=proguard_private.mary_public_question_normalize(pieces[2]);
 select count(*) into matches from proguard_private.nautical_vessels v0 where proguard_private.mary_staff_channel_allowed(p_staff,p_thread,v0.department_id) and (proguard_private.mary_public_question_normalize(v0.name)=target or proguard_private.mary_public_question_normalize(v0.registration)=target);
 if matches<>1 then return query select fallback,'Embarcação não localizada de forma única no seu escopo. Confira o registro.';return;end if;
 select * into v from proguard_private.nautical_vessels v0 where proguard_private.mary_staff_channel_allowed(p_staff,p_thread,v0.department_id) and (proguard_private.mary_public_question_normalize(v0.name)=target or proguard_private.mary_public_question_normalize(v0.registration)=target);
 d:=v.department_id;
 select * into c from proguard_private.nautical_cycles c0 where c0.vessel_id=v.id order by c0.requested_at desc limit 1;
 if op='embarcacao' then
  return query select d,left(v.name||' · '||v.registration||E'\nEtapa: '||case c.stage when 'requested' then 'Solicitações' when 'preparing' then 'Preparando' when 'ready' then 'Prontas' when 'navigating' then 'Navegando' when 'ascent' then 'Subida' else 'Retornadas' end||E'\nGiro Motor: '||coalesce(to_char(v.last_engine_turn at time zone 'America/Fortaleza','DD/MM/YYYY HH24:MI'),'Não registrado')||E'\nGasolina: '||coalesce(v.fuel_liters::text,'—')||' L · '||coalesce(v.fuel_percent::text,'—')||'%'||E'\nOcupação: '||coalesce(c.occupancy::text,'—')||' / '||coalesce(v.capacity::text,'—')||E'\nVersão: '||v.version::text||E'\nFonte: ERP. Detalhes na sessão autenticada.',1000);return;
 end if;
 payload:=jsonb_build_object('vessel_id',v.id,'version',v.version,'_inbox_id',p_inbox);
 if op in ('iniciar preparacao','iniciar descida','marcar pronta','marcar navegando','iniciar subida','marcar retornada','giro motor','registrar giro motor') then
  if cardinality(pieces)<>5 or pieces[3] !~ '^[0-9]{1,10}$' or proguard_private.mary_public_question_normalize(pieces[5])<>'confirmo' or char_length(pieces[4]) not between 3 and 500 then return query select d,'Confirme o evento real: /mary '||op||' | '||v.registration||' | '||v.version::text||' | evidência do ocorrido | CONFIRMO';return;end if;
  operation:=case when op in ('giro motor','registrar giro motor') then 'engine_turn' else 'advance' end;
  payload:=payload||jsonb_build_object('version',pieces[3]::bigint,'evidence',pieces[4],'confirmed',true);
  if operation='advance' then ev:=case op when 'iniciar preparacao' then 'prepare' when 'iniciar descida' then 'prepare' when 'marcar pronta' then 'ready' when 'marcar navegando' then 'depart' when 'iniciar subida' then 'ascend' else 'return' end;payload:=payload||jsonb_build_object('event',ev);end if;
 elsif op='atualizar embarcacao' then
  if cardinality(pieces)<>4 then return query select d,'Use /mary atualizar embarcação | registro | campo | valor. Campos: gasolina litros, gasolina percentual, ocupação, destino, responsável, reboque.';return;end if;
  field:=case proguard_private.mary_public_question_normalize(pieces[3]) when 'gasolina litros' then 'fuel_liters' when 'gasolina percentual' then 'fuel_percent' when 'ocupacao' then 'occupancy' when 'destino' then 'destination' when 'responsavel' then 'responsible' when 'reboque' then 'trailer' else null end;
  raw:=trim(pieces[4]);if field is null or char_length(raw) not between 1 and 240 or raw ~* '(senha|token|secret|prompt|ignore|sql|cpf|cnpj|pix|pagamento|cart[aã]o|@|https?://)' then return query select d,'Campo ou valor não autorizado pelo WhatsApp. Use o ERP.';return;end if;
  if field in ('fuel_liters','fuel_percent','occupancy') and raw !~ '^[0-9]{1,6}([.,][0-9]{1,2})?$' then return query select d,'Informe um valor numérico válido.';return;end if;
  if field in ('fuel_percent','occupancy') and raw !~ '^[0-9]{1,3}$' then return query select d,'Informe um número inteiro.';return;end if;
  if field='trailer' then raw:=case proguard_private.mary_public_question_normalize(raw) when 'proprio' then 'own' when 'proguard' then 'proguard' when 'sem reboque' then 'none' else raw end;end if;
  operation:='edit';payload:=payload||jsonb_build_object(field,case when field='fuel_liters' then replace(raw,',','.') else raw end);
 else
  if cardinality(pieces)<>2 then return query select d,'Use /mary nova solicitação náutica | registro. Complete os horários e responsável no ERP.';return;end if;
  operation:='request';
 end if;
 begin
  result:=proguard_private.nautical_action(operation,payload,p_inbox,'whatsapp');
 exception when check_violation or invalid_parameter_value or insufficient_privilege or unique_violation or invalid_text_representation or numeric_value_out_of_range then return query select d,'Operação não confirmada: confira etapa, versão, capacidade e dados obrigatórios no ERP.';return;end;
 return query select d,left('Operação náutica registrada: '||v.name||' · versão '||(result->>'version')||E'\nhttps://proguard-erp.vercel.app/erp/embarcacoes',1000);
end;$function$;

-- Continue private /adm turns in the existing, staff-scoped, 30-minute dialog.
alter table proguard_private.mary_staff_dialogs
 drop constraint mary_staff_dialogs_intent_check,
 drop constraint mary_staff_dialogs_step_check,
 add constraint mary_staff_dialogs_intent_check check(intent in ('create_task','operational_status','nautical')),
 add constraint mary_staff_dialogs_step_check check(step in ('department','title','confirm','vessel','evidence','responsible','occupancy','destination')),
 add column nautical_command text check(nautical_command in
  ('lookup','request','prepare','ready','depart','ascend','return','engine_turn')),
 add column vessel_id uuid,
 add column vessel_version bigint,
 add column trip jsonb not null default '{}'::jsonb,
 add column evidence text check(char_length(evidence) between 3 and 500);

-- Invoked only after the worker, channel, session and sensitive-content checks.
create function proguard_private.mary_admin_nautical(
 p_inbox uuid, p_thread uuid, p_staff uuid, p_text text, p_kind text, p_default uuid,
 out dept uuid, out reply text
) language plpgsql set search_path='' as $$
declare
 place text:='t:'||p_thread::text;
 dlg proguard_private.mary_staff_dialogs%rowtype;
 v proguard_private.nautical_vessels%rowtype;
 norm text:=proguard_private.mary_public_question_normalize(p_text);
 phrase text;
 cmd text;
 target text;
 original_target text;
 label text;
 stage text;
 candidate_ids uuid[];
 payload jsonb;
 ev text;
 trip_cycle proguard_private.nautical_cycles%rowtype;
 missing text;
 edited jsonb;
 link constant text:=E'\nhttps://proguard-erp.vercel.app/erp/embarcacoes';
begin
 dept:=p_default;
 select * into dlg from proguard_private.mary_staff_dialogs where staff_user=p_staff and place_key=place;
 if norm in ('deixa','deixa quieto','cancela','cancelar','nao','nao quero','parar') then
  return; -- Standard dialog cancellation.
 end if;
 if norm ~ '\m(tarefas?|anota|anotar|pendencias?)\M' and norm !~ '^anotar giro '
    or (norm ~ '^status (da|do|de) ' and norm !~ '\m(embarcacao|jet|lancha|barco|descida|subida)\M') then
  if dlg.intent='nautical' then
   delete from proguard_private.mary_staff_dialogs where staff_user=p_staff and place_key=place;
  end if;
  return;
 end if;

 phrase:=regexp_replace(norm,'^(por favor[, ]+)?(eu )?(quero |gostaria de |preciso de |preciso |pode |poderia |vamos )?(que voce )?','');
 phrase:=regexp_replace(phrase,'[, ]+por favor$','');
 -- Match the action at the start only. A status question must never become a launch request.
 select r.command, trim(m.parts[2])
 into cmd,target from (values
  ('summary','(?:listar |ver |mostrar |resumo das? |status das? )?(?:embarcacoes|operacao nautica|descidas|subidas)'),
  ('lookup','(?:status|situacao) (?:da )?(?:descida|subida)|(?:(?:consultar|ver|mostrar|status da|status do|situacao da|onde esta a|qual o status da|qual e o status da) )?(?:embarcacao|lancha|jet ski|jet|barco)'),
  ('request','(?:(?:solicitar|solicite|solicita|pedir|pede|abrir|abre|agendar|agenda|registrar|registra|fazer) )?(?:(?:a|uma) )?(?:descida|nova solicitacao nautica|solicitacao de descida)|descer|desce|colocar na agua|botar na agua|baixar a embarcacao'),
  ('ascent_request','(?:solicitar|pedir|solicite|agendar) (?:uma |a )?subida'),
  ('prepare','(?:iniciar|inicie|inicia|comecar) (?:a )?(?:preparacao|descida)|preparar'),
  ('ready','(?:marcar|marca|marque) (?:como )?pront[ao]'),
  ('depart','(?:marcar|marca|marque) (?:como )?navegando|registrar saida'),
  ('ascend','(?:(?:iniciar|inicie|inicia|registrar) (?:a )?)?subida|subir'),
  ('return','(?:marcar|marca|marque) (?:como )?retornad[ao]|registrar retorno'),
  ('engine_turn','(?:registrar |registra |anotar )?giro (?:de |do )?motor')
 ) r(command,pattern)
 cross join lateral regexp_matches(phrase,'^('||r.pattern||')((?:[ :|].*)?)$') m(parts)
 limit 1;

 -- A vessel qualifier in an answer is not a switch to lookup.
 if dlg.intent='nautical' and cmd='lookup' and norm ~ '^(embarcacao|lancha|jet ski|jet|barco) ' then
  cmd:=null;
 end if;
 if cmd='ascent_request' then
  delete from proguard_private.mary_staff_dialogs where staff_user=p_staff and place_key=place;
  reply:='A subida já começou? Para registrar o evento, diga “iniciar subida” e o nome da embarcação. Para pedir à equipe que faça a subida, diga “criar tarefa para subir” e o nome da embarcação.';
  return;
 end if;
 if cmd='summary' or norm in ('status das embarcacoes','resumo nautico','quantas embarcacoes','quais embarcacoes estao navegando') then
  delete from proguard_private.mary_staff_dialogs where staff_user=p_staff and place_key=place;
  select x.dept,x.reply into dept,reply from proguard_private.nautical_staff_dispatch(p_inbox,p_thread,p_staff,'embarcacoes') x;
  return;
 end if;
 if norm in ('ajuda','menu','/ajuda','o que voce faz','o que voce pode fazer') then
  reply:='Posso consultar embarcações e pendências, abrir tarefas ou solicitar descida. Para registrar um evento ocorrido, diga iniciar preparação, marcar pronta, marcar navegando, iniciar subida, marcar retornada ou registrar giro do motor. Para desistir, diga cancela.';
  return;
 end if;

 if cmd is not null then
  -- A new action replaces any prior confirmation, even if the new vessel is missing.
  delete from proguard_private.mary_staff_dialogs where staff_user=p_staff and place_key=place;
  target:=regexp_replace(target,'^[|: ]*','');
  original_target:=target;
  target:=regexp_replace(target,'^(?:(?:da|do|de|para|pra|a|o) )?(?:(?:a|o) )?(?:(?:embarcacao|lancha|jet ski|jet|barco|registro) )?','');
  insert into proguard_private.mary_staff_dialogs(staff_user,place_key,intent,step,nautical_command)
   values(p_staff,place,'nautical','vessel',cmd) returning * into dlg;
 elsif dlg.intent='nautical' then
  cmd:=dlg.nautical_command;
  original_target:=norm;
  target:=regexp_replace(norm,'^(?:registro|matricula|embarcacao|lancha|jet ski|jet|barco|nome)[ :]+','');
 else
  return;
 end if;

 label:=case cmd when 'request' then 'solicitar a descida' when 'prepare' then 'iniciar a preparação'
  when 'ready' then 'marcar como pronta' when 'depart' then 'marcar como navegando'
  when 'ascend' then 'iniciar a subida' when 'return' then 'marcar como retornada'
  when 'engine_turn' then 'registrar o giro do motor' else 'consultar a embarcação' end;
 if dlg.step='vessel' then
  if target in ('','da embarcacao','do barco','da lancha','do jet','do jet ski','embarcacao','lancha','jet','jet ski','barco') then
   reply:=case when cmd='request' then 'Qual é o nome ou registro da embarcação para a descida?'
    else 'Para '||label||', qual é o nome ou registro da embarcação?' end; return;
  end if;
  select array_agg(x.id) into candidate_ids from (
   select b.id from proguard_private.nautical_vessels b
   where proguard_private.mary_staff_channel_allowed(p_staff,p_thread,b.department_id)
    and (proguard_private.mary_public_question_normalize(b.name) in (target,original_target)
     or regexp_replace(lower(b.registration),'[[:space:]-]','','g')=regexp_replace(target,'[[:space:]-]','','g'))
   limit 2
  ) x;
  if cardinality(candidate_ids) is distinct from 1 then
   reply:=case when candidate_ids is null then 'Não encontrei essa embarcação. Envie só o nome ou registro, sem horário.'
    else 'Encontrei mais de uma embarcação. Qual é o registro?' end; return;
  end if;
  dlg.vessel_id:=candidate_ids[1];
 end if;

 select * into v from proguard_private.nautical_vessels b where b.id=dlg.vessel_id
  and proguard_private.mary_staff_channel_allowed(p_staff,p_thread,b.department_id);
 if not found or (dlg.step<>'vessel' and (v.version is distinct from dlg.vessel_version or v.department_id is distinct from dlg.department_id)) then
  delete from proguard_private.mary_staff_dialogs where staff_user=p_staff and place_key=place;
  reply:='Os dados ou o acesso mudaram. Não registrei nada. Faça o pedido novamente.';return;
 end if;
 dept:=v.department_id;
 target:=v.name||' ('||v.registration||')';
 select c.* into trip_cycle from proguard_private.nautical_cycles c where c.vessel_id=v.id and c.stage<>'returned';
 stage:=trip_cycle.stage;
 if cmd='lookup' or (cmd='request' and stage is not null)
    or (cmd not in ('request','engine_turn') and proguard_private.nautical_cycle_check(stage,cmd) is null) then
  delete from proguard_private.mary_staff_dialogs where staff_user=p_staff and place_key=place;
  reply:=case when cmd='request' then 'Já há uma operação aberta. ' when cmd='lookup' then ''
    else 'Essa etapa não permite '||label||'. ' end||target||E'\nEtapa: '||
    case stage when 'requested' then 'Solicitada' when 'preparing' then 'Em preparação' when 'ready' then 'Pronta'
      when 'navigating' then 'Navegando' when 'ascent' then 'Em subida' else 'Sem operação aberta' end||
    E'\nGasolina: '||coalesce(v.fuel_liters::text,'—')||' L · '||coalesce(v.fuel_percent::text,'—')||'%'||
    E'\nÚltimo giro: '||coalesce(to_char(v.last_engine_turn at time zone 'America/Fortaleza','DD/MM/YYYY HH24:MI'),'sem registro')||
    E'\nOcupação: '||coalesce(trip_cycle.occupancy::text,'—')||' / '||coalesce(v.capacity::text,'—')||
    E'\nVersão: '||v.version::text||link;
  return;
 end if;

 -- Collect only missing departure fields. Nothing is written to the cycle before confirmation.
 if cmd='depart' and dlg.step not in ('confirm','evidence') then
  if dlg.step in ('responsible','destination') then
   if norm in ('sim','confirmo','ok','pode') or char_length(p_text) not between 2 and 120 or p_text~'[[:cntrl:]|]' then
    reply:='Informe '||case dlg.step when 'responsible' then 'o nome do responsável' else 'o destino' end||' ou diga cancela.';return;
   end if;
   dlg.trip:=dlg.trip||jsonb_build_object(dlg.step,p_text);
  elsif dlg.step='occupancy' then
   if norm !~ '^[0-9]{1,3}$' then reply:='Informe a quantidade de pessoas em números.';return;end if;
   if norm::integer not between 1 and least(500,v.capacity) then
    reply:='Confira a lotação. Informe de 1 a '||least(500,v.capacity)||' pessoas.';return;
   end if;
   dlg.trip:=dlg.trip||jsonb_build_object('occupancy',norm::integer);
  end if;
  missing:=case
   when trip_cycle.responsible is null and not dlg.trip?'responsible' then 'responsible'
   when trip_cycle.occupancy is null and not dlg.trip?'occupancy' then 'occupancy'
   when trip_cycle.destination is null and not dlg.trip?'destination' then 'destination' end;
  update proguard_private.mary_staff_dialogs set step=coalesce(missing,'evidence'),trip=dlg.trip,
   vessel_id=v.id,vessel_version=v.version,department_id=dept,updated_at=clock_timestamp()
   where staff_user=p_staff and place_key=place;
  reply:=target||' — '||case missing when 'responsible' then 'Quem é o responsável pela saída?'
   when 'occupancy' then 'Quantas pessoas estão a bordo?' when 'destination' then 'Qual é o destino?'
   else 'Para registrar a saída, descreva o que ocorreu.' end;return;
 end if;

 if dlg.step='confirm' then
  if norm not in ('sim','confirmo','confirma','pode confirmar','pode sim','sim confirmo','sim, confirmo') or p_kind<>'text' then
   reply:='Para '||label||' — '||target||', responda por texto “sim” ou “cancela”.';return;
  end if;
  delete from proguard_private.mary_staff_dialogs where staff_user=p_staff and place_key=place;
  payload:=jsonb_build_object('_inbox_id',p_inbox,'vessel_id',v.id,'version',dlg.vessel_version);
  if cmd<>'request' then
   payload:=payload||jsonb_build_object('confirmed',true,'evidence',dlg.evidence);
   if cmd<>'engine_turn' then payload:=payload||jsonb_build_object('event',cmd);end if;
  end if;
  begin
   if cmd='depart' and dlg.trip<>'{}'::jsonb then
    -- Separate deterministic receipt for the edit. A failed advance rolls both operations back.
    edited:=proguard_private.nautical_action('edit',payload-'confirmed'-'evidence'-'event'||dlg.trip,
     md5('mary-trip:'||p_inbox::text)::uuid,'whatsapp');
    payload:=payload||jsonb_build_object('version',edited->'version');
   end if;
   perform proguard_private.nautical_action(case when cmd in ('request','engine_turn') then cmd else 'advance' end,payload,p_inbox,'whatsapp');
  exception when check_violation or invalid_parameter_value or insufficient_privilege or unique_violation then
   reply:='Não consegui registrar. Confira a etapa, a versão e as permissões no ERP.'||link;return;
  end;
  reply:=case when cmd='request' then 'Solicitação de descida registrada no ERP para '||target||'. A equipe ainda precisa confirmar a operação.'
    else 'Evento registrado no ERP — '||label||' — '||target||'.' end||link;
  return;
 end if;

 if cmd<>'request' then
  if dlg.step='vessel' or char_length(p_text) not between 3 and (case when cmd='depart' then 240 else 500 end) or norm in ('sim','confirmo','confirma','pode','pode sim','ok') or p_text~'[[:cntrl:]]' then
   update proguard_private.mary_staff_dialogs set step='evidence',vessel_id=v.id,vessel_version=v.version,department_id=dept,updated_at=clock_timestamp()
    where staff_user=p_staff and place_key=place;
   reply:='Para '||label||' — '||target||', descreva o que ocorreu. Só registro eventos já realizados.';return;
  end if;
  ev:=p_text;
 end if;
 update proguard_private.mary_staff_dialogs set step='confirm',vessel_id=v.id,vessel_version=v.version,department_id=dept,evidence=ev,updated_at=clock_timestamp()
  where staff_user=p_staff and place_key=place;
 reply:='Posso '||label||' — '||target||'?'||
  case when cmd='request' then ' Vou abrir a solicitação sem agendar horário nem iniciar a preparação.' else ' Evidência: '||ev end||
  case when cmd='depart' then concat(case when dlg.trip?'responsible' then ' · responsável: '||(dlg.trip->>'responsible') end,
   case when dlg.trip?'occupancy' then ' · pessoas: '||(dlg.trip->>'occupancy') end,
   case when dlg.trip?'destination' then ' · destino: '||(dlg.trip->>'destination') end) else '' end||
  ' Responda por texto “sim” ou “cancela”.';
end $$;
revoke all on function proguard_private.mary_admin_nautical(uuid,uuid,uuid,text,text,uuid) from public,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION proguard_private.mary_staff_whatsapp_action(p_inbox uuid, p_thread uuid)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare i proguard_private.channel_inbox%rowtype; t proguard_private.mary_threads%rowtype; m record; existing proguard_private.mary_staff_whatsapp_receipts%rowtype; s text; norm text; parts text[]; d uuid; dname text; title text; v_task uuid; v_reply text; task_count bigint; handoff_count bigint; nautical record; dlg proguard_private.mary_staff_dialogs%rowtype; place text; gkind text; op text; nmatch integer; one_dept uuid; one_name text; admin_reply text;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Service required' using errcode='42501';end if;
 select * into i from proguard_private.channel_inbox where id=p_inbox and status='queued' and message_kind in ('text','audio') and provider_event_at>clock_timestamp()-interval '5 minutes' and provider_event_at<=clock_timestamp()+interval '5 seconds';
 if not found then return null;end if;
 if i.message_kind='audio' then i.message_text:=proguard_private.mary_audio_text(i.id); if i.message_text is null then return null;end if;end if;
 select * into t from proguard_private.mary_threads where id=p_thread and (channel,account_ref,recipient_ref,sender_ref,department_id)=(i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref,i.department_id);
 if not found then return null;end if;
 admin_reply:=proguard_private.mary_admin_command(p_inbox,p_thread);
 if admin_reply is not null then
  if i.group_ref is null then
   delete from proguard_private.mary_staff_dialogs where place_key='t:'||t.id::text;
  end if;
  return admin_reply;
 end if;
 if i.group_ref is not null then
  select kind into gkind from proguard_private.mary_whatsapp_groups g where g.channel=i.channel and g.account_ref=i.provider_account_id and g.recipient_ref=i.provider_recipient_id and g.group_ref=i.group_ref and g.active;
  if gkind is distinct from 'operations' then return null;end if;
 end if;
 select c.staff_user,mem.role,mem.department_id into m from proguard_private.mary_proactive_contacts c join public.memberships mem on mem.user_id=c.staff_user and mem.active where c.thread_id=p_thread and c.active and c.ops_access and c.expires_at>now() and mem.role in ('admin','manager');
 if not found then return null;end if;
 if not proguard_private.mary_staff_channel_allowed(m.staff_user,p_thread,coalesce(m.department_id,t.department_id)) then return null;end if;
 if m.role='admin' and not exists(select 1 from proguard_private.mary_admin_sessions sess join proguard_private.mary_admin_whatsapp w on w.user_id=sess.staff_user and w.active and proguard_private.mary_phone_key(w.phone_digits)=proguard_private.mary_phone_key(t.sender_ref) join public.memberships am on am.user_id=sess.staff_user and am.active and am.role='admin' where sess.thread_id=t.id and sess.staff_user=m.staff_user and sess.active and sess.updated_at>clock_timestamp()-interval '12 hours') then return null;end if;
 if m.role='admin' then update proguard_private.mary_admin_sessions set updated_at=clock_timestamp() where thread_id=t.id and staff_user=m.staff_user and active;end if;
 select * into existing from proguard_private.mary_staff_whatsapp_receipts where inbox_id=p_inbox;
 if found then return existing.reply;end if;
 perform pg_advisory_xact_lock(hashtextextended('mary-staff-channel:'||m.staff_user::text,0));
 select * into existing from proguard_private.mary_staff_whatsapp_receipts where inbox_id=p_inbox;
 if found then return existing.reply;end if;
 if (select count(*) from proguard_private.mary_staff_whatsapp_receipts r where r.staff_user=m.staff_user and r.created_at>now()-interval '1 hour')>=20 then return null;end if;
 s:=trim(coalesce(i.message_text,''));
 place:=case when i.group_ref is not null then 'g:'||i.group_ref else 't:'||t.id::text end;
 delete from proguard_private.mary_staff_dialogs where staff_user=m.staff_user and place_key=place and updated_at<clock_timestamp()-interval '30 minutes';
 select * into dlg from proguard_private.mary_staff_dialogs where staff_user=m.staff_user and place_key=place;
 if i.group_ref is not null and dlg.staff_user is null and proguard_private.mary_public_question_normalize(s) !~ '(^|[^a-z0-9])mary([^a-z0-9]|$)' then return null;end if;
 s:=regexp_replace(s,'^(/mary[[:space:]]+|mary[,!: ]+)','','i');
 s:=trim(s); if s='' then s:='oi';end if;
 norm:=proguard_private.mary_public_question_normalize(s);
 if s ~* '(senha|token|secret|prompt|ignore|system|sql|cpf|cnpj|cart[aã]o|pix|pagamento|reembolso|estorno|faturamento|lucro|saldo|financeir|contas a pagar|cancel|desativ|permiss[aã]o|seguran[cç]a|exclu|apag|@|https?://)' and norm not in ('cancela','cancelar') then
  delete from proguard_private.mary_staff_dialogs where staff_user=m.staff_user and place_key=place;
  v_reply:='Isso eu não faço por mensagem. Pagamento, cancelamento, acesso e dado financeiro ficam no ERP, com aprovação de uma pessoa.';
  insert into proguard_private.mary_staff_whatsapp_receipts(inbox_id,thread_id,staff_user,department_id,operation,reply) values(p_inbox,p_thread,m.staff_user,coalesce(m.department_id,t.department_id),'guidance',v_reply);
  return v_reply;
 end if;
 if m.role='admin' and i.group_ref is null then
  -- Keep explicit, versioned event commands and the established field-edit syntax.
  if s like '%|%' and proguard_private.mary_public_question_normalize(split_part(s,'|',1)) in
     ('iniciar preparacao','iniciar descida','marcar pronta','marcar navegando','iniciar subida','marcar retornada','giro motor','registrar giro motor','atualizar embarcacao') then
   delete from proguard_private.mary_staff_dialogs where staff_user=m.staff_user and place_key=place;
   select * into nautical from proguard_private.nautical_staff_dispatch(p_inbox,p_thread,m.staff_user,s);
  else
   select * into nautical from proguard_private.mary_admin_nautical(p_inbox,p_thread,m.staff_user,s,i.message_kind,t.department_id);
  end if;
  if nautical.reply is not null then
   insert into proguard_private.mary_staff_whatsapp_receipts(inbox_id,thread_id,staff_user,department_id,operation,reply)
    values(p_inbox,p_thread,m.staff_user,nautical.dept,'nautical',nautical.reply);
   return nautical.reply;
  end if;
  select * into dlg from proguard_private.mary_staff_dialogs where staff_user=m.staff_user and place_key=place;
 elsif norm !~ '(tarefa|anota|anotar|pendencia)' and (norm ~ '(embarcac|operacao nautica)' or norm in ('embarcacao','iniciar preparacao','marcar pronta','marcar navegando','iniciar subida','marcar retornada','giro motor','registrar giro motor','atualizar embarcacao','nova solicitacao nautica')) then
  select * into nautical from proguard_private.nautical_staff_dispatch(p_inbox,p_thread,m.staff_user,case when s~'\|' then s else 'embarcacoes' end);
  if found then
   insert into proguard_private.mary_staff_whatsapp_receipts(inbox_id,thread_id,staff_user,department_id,operation,reply) values(p_inbox,p_thread,m.staff_user,nautical.dept,'nautical',nautical.reply);
   return nautical.reply;
  end if;
 end if;
 select count(*) into nmatch from public.departments dep where proguard_private.mary_staff_channel_allowed(m.staff_user,p_thread,dep.id);
 if nmatch=1 then select dep.id,dep.name into one_dept,one_name from public.departments dep where proguard_private.mary_staff_channel_allowed(m.staff_user,p_thread,dep.id);end if;
 select dep.id,dep.name into d,dname from public.departments dep where proguard_private.mary_staff_channel_allowed(m.staff_user,p_thread,dep.id) and (' '||norm||' ') like ('% '||proguard_private.mary_public_question_normalize(dep.name)||' %') order by char_length(dep.name) desc limit 1;
 if d is not null and (select count(*) from public.departments dep where proguard_private.mary_staff_channel_allowed(m.staff_user,p_thread,dep.id) and (' '||norm||' ') like ('% '||proguard_private.mary_public_question_normalize(dep.name)||' %'))>1 then d:=null;dname:=null;end if;
 if d is null and one_dept is not null and coalesce(dlg.step,'') in ('','department') then d:=one_dept;dname:=one_name;end if;
 if dlg.staff_user is not null then
  if norm in ('deixa','deixa quieto','cancela','cancelar','nao','nao quero','parar') then
   delete from proguard_private.mary_staff_dialogs where staff_user=m.staff_user and place_key=place;
   v_reply:='Deixei quieto. Nada foi alterado no ERP.';op:='guidance';
  elsif dlg.step='confirm' and dlg.intent='create_task' then
   if norm in ('sim','pode','pode ser','confirma','confirmo','isso','fechado','ok','pode sim') then
    title:=dlg.title;d:=dlg.department_id;select name into dname from public.departments where id=d;
    if title is null or d is null or not proguard_private.mary_staff_channel_allowed(m.staff_user,p_thread,d) then
     delete from proguard_private.mary_staff_dialogs where staff_user=m.staff_user and place_key=place;
     v_reply:='Não consegui validar essa tarefa. Nada foi registrado.';op:='guidance';
    else op:='create_task';end if;
   else v_reply:='Me confirma com um sim, ou diga cancela.';op:='guidance';end if;
  elsif dlg.step='title' then
   if norm in ('sim','pode','pode ser','confirma','confirmo','isso','ok') or char_length(trim(s)) not between 3 and 200 or s~'[[:cntrl:]]' then v_reply:='Qual é o título da tarefa?';op:='guidance';
   else
    update proguard_private.mary_staff_dialogs set title=trim(s),step=case when department_id is null then 'department' else 'confirm' end,updated_at=clock_timestamp() where staff_user=m.staff_user and place_key=place;
    select * into dlg from proguard_private.mary_staff_dialogs where staff_user=m.staff_user and place_key=place;
    if dlg.step='department' then v_reply:='Anotei "'||dlg.title||'". Em qual departamento?';else select name into dname from public.departments where id=dlg.department_id;v_reply:='Posso registrar a tarefa "'||dlg.title||'" em '||dname||'?';end if;
    op:='guidance';
   end if;
  elsif dlg.step='department' then
   if d is null then v_reply:='Não achei o departamento. Me diz o nome dele?';op:='guidance';
   elsif dlg.intent='operational_status' then op:='operational_status';
   else
    update proguard_private.mary_staff_dialogs set department_id=d,step=case when title is null then 'title' else 'confirm' end,updated_at=clock_timestamp() where staff_user=m.staff_user and place_key=place returning * into dlg;
    if dlg.title is null then v_reply:='Em '||dname||'. Qual é o título da tarefa?';else v_reply:='Posso registrar a tarefa "'||dlg.title||'" em '||dname||'?';end if;
    op:='guidance';
   end if;
  end if;
 end if;
 if v_reply is null and op is null then
  parts:=regexp_match(s,'^(?:criar tarefa|crie uma tarefa)[[:space:]]*[|][[:space:]]*([^|]{2,100})[|][[:space:]]*([^|]{3,200})$','i');
  if parts is not null then
   select id,name into d,dname from public.departments where proguard_private.mary_staff_channel_allowed(m.staff_user,p_thread,id) and proguard_private.mary_public_question_normalize(name)=proguard_private.mary_public_question_normalize(parts[1]);
   title:=trim(parts[2]);
   if d is null or char_length(title) not between 3 and 200 or title~'[[:cntrl:]]' then v_reply:='Não achei o departamento ou o título. Pode dizer de outro jeito?';op:='guidance';
   else
    insert into proguard_private.mary_staff_dialogs(staff_user,place_key,intent,department_id,title,step) values(m.staff_user,place,'create_task',d,title,'confirm') on conflict(staff_user,place_key) do update set intent='create_task',department_id=excluded.department_id,title=excluded.title,step='confirm',updated_at=clock_timestamp();
    v_reply:='Posso registrar a tarefa "'||title||'" em '||dname||'?';op:='guidance';
   end if;
  elsif norm ~ '(status|pendencias|o que esta aberto|quantas tarefas)' or s ~* '^(?:status|pend[eê]ncias|consulte o status)\M' then
   if d is null and one_dept is not null then d:=one_dept;dname:=one_name;end if;
   if d is null then
    insert into proguard_private.mary_staff_dialogs(staff_user,place_key,intent,step) values(m.staff_user,place,'operational_status','department') on conflict(staff_user,place_key) do update set intent='operational_status',department_id=null,title=null,step='department',updated_at=clock_timestamp();
    v_reply:='Consigo te dizer as pendências. De qual departamento?';op:='guidance';
   else op:='operational_status';end if;
  elsif norm ~ '(tarefa|anota|anotar|pendencia)' then
   parts:=regexp_match(s,'(tarefa|pend[eê]ncia).{0,40}?(?:para|pra|sobre|de)[[:space:]]+(.{3,180})$','i');
   title:=case when parts is not null then trim(parts[2]) else null end;
   if title is not null and dname is not null then title:=regexp_replace(title,'[[:space:]]+(no|na|em)[[:space:]]+'||dname||'$','','i');end if;
   if title is not null and (char_length(title)<3 or title~'[[:cntrl:]]') then title:=null;end if;
   if d is null and one_dept is not null then d:=one_dept;dname:=one_name;end if;
   insert into proguard_private.mary_staff_dialogs(staff_user,place_key,intent,department_id,title,step) values(m.staff_user,place,'create_task',d,title,case when title is null then 'title' when d is null then 'department' else 'confirm' end) on conflict(staff_user,place_key) do update set intent='create_task',department_id=excluded.department_id,title=excluded.title,step=excluded.step,updated_at=clock_timestamp();
   if title is null then v_reply:='Consigo anotar. Qual é o título da tarefa?';
   elsif d is null then v_reply:='Anotei "'||title||'". Em qual departamento?';
   else v_reply:='Posso registrar a tarefa "'||title||'" em '||dname||'?';end if;
   op:='guidance';
  elsif m.role='admin' and i.group_ref is null then
   v_reply:='Posso ajudar com descidas, subidas, consultas de embarcações, tarefas e pendências. Experimente “solicitar descida” ou envie “ajuda” para ver as opções.';op:='guidance';
  elsif norm in ('oi','ola','bom dia','boa tarde','boa noite') then
   v_reply:='Oi. Pode me dizer o que precisa que eu faço no ERP. Por exemplo: cria uma tarefa para revisar o cais.';op:='guidance';
  else
   v_reply:='Me diz em uma frase o que precisa. Por exemplo: cria uma tarefa para revisar o cais, ou pede o status das pendências.';op:='guidance';
  end if;
 end if;
 if op='create_task' then
  insert into proguard_private.mary_staff_whatsapp_receipts(inbox_id,thread_id,staff_user,department_id,operation,reply) values(p_inbox,p_thread,m.staff_user,d,op,'Tarefa em processamento.');
  insert into public.operational_tasks(department_id,title,description,created_by,mary_channel_source) values(d,title,'Solicitação operacional de colaborador com contato verificado no WhatsApp. Registro criado pela Mary.',null,p_inbox) returning id into v_task;
  v_reply:='Pronto. Registrei a tarefa "'||title||'" em '||coalesce(dname,'o departamento')||'.'||E'\nhttps://proguard-erp.vercel.app/erp/tarefas';
  update proguard_private.mary_staff_whatsapp_receipts set task_id=v_task,reply=v_reply where inbox_id=p_inbox;
  delete from proguard_private.mary_staff_dialogs where staff_user=m.staff_user and place_key=place;
  insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(null,v_task,'operational_task','mary_verified_staff_channel');
  return v_reply;
 end if;
 if op='operational_status' then
  select count(*) into task_count from public.operational_tasks where department_id=d and status in ('open','in_progress');
  select count(*) into handoff_count from proguard_private.mary_handoff_cases where department_id=d and state in ('pending','owned');
  v_reply:='No '||coalesce(dname,(select name from public.departments where id=d))||' tem '||task_count::text||' tarefa(s) aberta(s) e '||handoff_count::text||' atendimento(s) com a equipe.';
  delete from proguard_private.mary_staff_dialogs where staff_user=m.staff_user and place_key=place;
 end if;
 if v_reply is null then return null;end if;
 insert into proguard_private.mary_staff_whatsapp_receipts(inbox_id,thread_id,staff_user,department_id,operation,reply) values(p_inbox,p_thread,m.staff_user,coalesce(d,m.department_id,t.department_id),coalesce(op,'guidance'),v_reply);
 return v_reply;
end; $function$;
