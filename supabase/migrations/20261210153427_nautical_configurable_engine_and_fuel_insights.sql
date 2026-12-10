alter table proguard_private.nautical_vessels add column engine_interval_days integer check(engine_interval_days between 1 and 365), add column fuel_warning_percent integer check(fuel_warning_percent between 0 and 100);
CREATE OR REPLACE FUNCTION proguard_private.nautical_action(p_operation text, p_data jsonb, p_key uuid, p_source text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a uuid:=auth.uid(); v proguard_private.nautical_vessels%rowtype; c proguard_private.nautical_cycles%rowtype; d uuid; cid uuid; nxt text; prev text; evidence text; f text; old proguard_private.nautical_receipts%rowtype; result jsonb; p jsonb; own uuid; k text; inbound_id uuid; staff_thread uuid;
begin
 if p_source='whatsapp' then
  if auth.jwt()->>'role' is distinct from 'service_role' or p_operation not in ('advance','engine_turn','edit','request') then raise exception 'Channel action denied' using errcode='42501';end if;
  inbound_id:=(p_data->>'_inbox_id')::uuid;
  select t.id,vc.staff_user into staff_thread,a from proguard_private.channel_inbox i join proguard_private.mary_threads t on (t.channel,t.account_ref,t.recipient_ref,t.sender_ref,t.department_id)=(i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref,i.department_id) join proguard_private.mary_proactive_contacts vc on vc.thread_id=t.id and vc.active and vc.ops_access and vc.expires_at>now() where i.id=inbound_id and i.status='queued' and i.message_kind='text' and i.provider_event_at>now()-interval '5 minutes';
  if not found then raise exception 'Verified inbound required' using errcode='42501';end if;
  p_data:=p_data-'_inbox_id';
 end if;
 if a is null or p_key is null or p_source not in ('erp','mary','whatsapp') or jsonb_typeof(p_data) is distinct from 'object' or octet_length(p_data::text)>12000 then raise exception 'Invalid request' using errcode='42501';end if;
 if p_operation not in ('register','edit','request','advance','engine_turn','link_finance') then raise exception 'Tool not allowed' using errcode='22023';end if;
 if p_operation='register' then d:=(p_data->>'department_id')::uuid;
 else select * into v from proguard_private.nautical_vessels where id=(p_data->>'vessel_id')::uuid for update; if not found then raise exception 'Vessel unavailable' using errcode='42501';end if;d:=v.department_id;end if;
 if not proguard_private.nautical_dept(d) or (p_source='whatsapp' and not proguard_private.mary_staff_channel_allowed(a,staff_thread,d)) or (p_source<>'whatsapp' and not proguard_private.nautical_access(d)) then raise exception 'Department denied' using errcode='42501';end if;
 if p_operation='link_finance' and (not proguard_private.ops_is_admin() or p_source<>'erp') then raise exception 'Super admin MFA required for financial linkage' using errcode='42501';end if;
 f:=encode(sha256(convert_to(jsonb_build_array(p_operation,p_data,p_source)::text,'UTF8')),'hex');
 perform pg_advisory_xact_lock(hashtextextended('nautical:'||a::text||':'||p_key::text,0));
 select * into old from proguard_private.nautical_receipts where actor_id=a and request_key=p_key;
 if found then if old.fingerprint<>f then raise exception 'Reference conflict' using errcode='23505';end if;return old.result;end if;
 if (select count(*) from proguard_private.nautical_receipts where actor_id=a and created_at>now()-interval '1 minute')>=30 then raise exception 'Rate limit' using errcode='22023';end if;
 if p_operation='register' then
  if exists(select 1 from jsonb_object_keys(p_data) x where x not in ('department_id','owner_id','name','registration','capacity','fuel_liters','fuel_percent','trailer','notes','planned_departure','planned_return','occupancy','responsible','destination')) then raise exception 'Unknown field' using errcode='22023';end if;
  own:=(p_data->>'owner_id')::uuid;
  if not exists(select 1 from public.customers where id=own and department_id=d and archived_at is null) then raise exception 'Owner outside department' using errcode='42501';end if;
  insert into proguard_private.nautical_vessels(department_id,owner_id,name,registration,capacity,fuel_liters,fuel_percent,trailer,notes)
  values(d,own,trim(p_data->>'name'),upper(trim(p_data->>'registration')),(p_data->>'capacity')::int,(p_data->>'fuel_liters')::numeric,(p_data->>'fuel_percent')::int,coalesce(p_data->>'trailer','unknown'),coalesce(p_data->>'notes','')) returning * into v;
 elsif p_operation in ('edit','request','advance','engine_turn') then
  if (p_data->>'version')::bigint is distinct from v.version then raise exception 'Version conflict' using errcode='23514';end if;
 end if;
 if p_operation in ('register','request') then
  if p_operation='request' and exists(select 1 from jsonb_object_keys(p_data) x where x not in ('vessel_id','version','planned_departure','planned_return','occupancy','responsible','destination')) then raise exception 'Unknown field' using errcode='22023';end if;
  if exists(select 1 from proguard_private.nautical_cycles where vessel_id=v.id and stage<>'returned') then raise exception 'Open cycle exists' using errcode='23514';end if;
  if v.capacity is not null and (p_data->>'occupancy')::int>v.capacity then raise exception 'Capacity exceeded' using errcode='23514';end if;
  insert into proguard_private.nautical_cycles(vessel_id,planned_departure,planned_return,occupancy,responsible,destination)
  values(v.id,(p_data->>'planned_departure')::timestamptz,(p_data->>'planned_return')::timestamptz,(p_data->>'occupancy')::int,nullif(trim(p_data->>'responsible'),''),nullif(trim(p_data->>'destination'),'')) returning * into c;
  nxt:=c.stage;
 elsif p_operation='edit' then
  if exists(select 1 from jsonb_object_keys(p_data) x where x not in ('vessel_id','version','name','registration','capacity','fuel_liters','fuel_percent','trailer','notes','planned_departure','planned_return','occupancy','responsible','destination','owner_id','engine_interval_days','fuel_warning_percent')) then raise exception 'Unknown field' using errcode='22023';end if;
  if p_data ? 'owner_id' then own:=(p_data->>'owner_id')::uuid;if not exists(select 1 from public.customers where id=own and department_id=d and archived_at is null) then raise exception 'Owner invalid' using errcode='42501';end if;
   -- Ownership changes cannot silently transfer another owner's financial or contact linkage.
   if own<>v.owner_id and (exists(select 1 from proguard_private.nautical_finance_links where vessel_id=v.id) or exists(select 1 from proguard_private.nautical_cycles where vessel_id=v.id and stage<>'returned')) then raise exception 'Ownership change requires separate review' using errcode='23514';end if;
  end if;
  update proguard_private.nautical_vessels set
   name=case when p_data?'name' then trim(p_data->>'name') else name end,
   registration=case when p_data?'registration' then upper(trim(p_data->>'registration')) else registration end,
   owner_id=coalesce(own,owner_id),
   capacity=case when p_data?'capacity' then (p_data->>'capacity')::int else capacity end,
   fuel_liters=case when p_data?'fuel_liters' then (p_data->>'fuel_liters')::numeric else fuel_liters end,
   fuel_percent=case when p_data?'fuel_percent' then (p_data->>'fuel_percent')::int else fuel_percent end,
   trailer=case when p_data?'trailer' then p_data->>'trailer' else trailer end,
   notes=case when p_data?'notes' then coalesce(p_data->>'notes','') else notes end,
   engine_interval_days=case when p_data?'engine_interval_days' then (p_data->>'engine_interval_days')::int else engine_interval_days end,
   fuel_warning_percent=case when p_data?'fuel_warning_percent' then (p_data->>'fuel_warning_percent')::int else fuel_warning_percent end
   where id=v.id returning * into v;
  select * into c from proguard_private.nautical_cycles where vessel_id=v.id and stage<>'returned' for update;
  if found then
   if v.capacity is not null and (case when p_data?'occupancy' then (p_data->>'occupancy')::int else c.occupancy end)>v.capacity then raise exception 'Capacity exceeded' using errcode='23514';end if;
   update proguard_private.nautical_cycles set planned_departure=case when p_data?'planned_departure' then (p_data->>'planned_departure')::timestamptz else planned_departure end,planned_return=case when p_data?'planned_return' then (p_data->>'planned_return')::timestamptz else planned_return end,occupancy=case when p_data?'occupancy' then (p_data->>'occupancy')::int else occupancy end,responsible=case when p_data?'responsible' then nullif(trim(p_data->>'responsible'),'') else responsible end,destination=case when p_data?'destination' then nullif(trim(p_data->>'destination'),'') else destination end,version=version+1 where id=c.id returning * into c;
  elsif p_data ?| array['planned_departure','planned_return','occupancy','responsible','destination'] then raise exception 'No open cycle to edit' using errcode='23514';end if;
 elsif p_operation='advance' then
  if exists(select 1 from jsonb_object_keys(p_data) x where x not in ('vessel_id','version','event','evidence','confirmed')) or p_data->>'confirmed' is distinct from 'true' then raise exception 'Actual event confirmation required' using errcode='23514';end if;
  evidence:=trim(coalesce(p_data->>'evidence',''));if char_length(evidence) not between 3 and 500 then raise exception 'Evidence required' using errcode='22023';end if;
  select * into c from proguard_private.nautical_cycles where vessel_id=v.id and stage<>'returned' for update;
  if not found then raise exception 'No open cycle' using errcode='23514';end if;
  prev:=c.stage;nxt:=proguard_private.nautical_cycle_check(prev,p_data->>'event');
  if nxt is null then raise exception 'Invalid stage transition' using errcode='23514';end if;
  if nxt='navigating' and (c.responsible is null or c.occupancy is null or c.destination is null) then raise exception 'Responsible, occupancy and destination required' using errcode='23514';end if;
  if nxt='ready' then update proguard_private.nautical_vessels set last_launch=clock_timestamp() where id=v.id;end if;
  if nxt='returned' then update proguard_private.nautical_vessels set last_ascent=clock_timestamp() where id=v.id;end if;
  update proguard_private.nautical_cycles set stage=nxt,actual_departure=case when nxt='navigating' then clock_timestamp() else actual_departure end,actual_return=case when nxt='ascent' then clock_timestamp() else actual_return end,completed_at=case when nxt='returned' then clock_timestamp() else completed_at end,version=version+1 where id=c.id returning * into c;
 elsif p_operation='engine_turn' then
  if exists(select 1 from jsonb_object_keys(p_data) x where x not in ('vessel_id','version','evidence','confirmed')) or p_data->>'confirmed' is distinct from 'true' then raise exception 'Engine test confirmation required' using errcode='23514';end if;
  evidence:=trim(coalesce(p_data->>'evidence',''));if char_length(evidence) not between 3 and 500 then raise exception 'Evidence required' using errcode='22023';end if;
  update proguard_private.nautical_vessels set last_engine_turn=clock_timestamp() where id=v.id;
 elsif p_operation='link_finance' then
  if exists(select 1 from jsonb_object_keys(p_data) x where x not in ('vessel_id','obligation_id','evidence')) then raise exception 'Unknown field' using errcode='22023';end if;
  evidence:=trim(coalesce(p_data->>'evidence',''));
  if char_length(evidence) not between 3 and 500 or not exists(select 1 from public.finance_obligations where id=(p_data->>'obligation_id')::uuid and department_id=d and direction='receivable') then raise exception 'Obligation scope invalid' using errcode='23514';end if;
  insert into proguard_private.nautical_finance_links(vessel_id,obligation_id,linked_by,evidence) values(v.id,(p_data->>'obligation_id')::uuid,a,evidence);
 end if;
 update proguard_private.nautical_vessels set version=version+1,updated_at=clock_timestamp() where id=v.id returning * into v;
 insert into proguard_private.nautical_events(vessel_id,cycle_id,actor_id,source,operation,prior_stage,next_stage,evidence,detail)
 values(v.id,c.id,a,p_source,p_operation,prev,nxt,coalesce(evidence,''),jsonb_build_object('fields',(select coalesce(jsonb_agg(key),'[]'::jsonb) from jsonb_object_keys(p_data) key),'version',v.version));
 result:=jsonb_build_object('id',v.id,'version',v.version,'cycle_id',c.id,'stage',c.stage,'name',v.name);
 insert into proguard_private.nautical_receipts(actor_id,request_key,fingerprint,result) values(a,p_key,f,result);
 return result;
end;$function$
;
CREATE OR REPLACE FUNCTION proguard_private.nautical_board()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a uuid:=auth.uid();
begin
 if a is null or not exists(select 1 from public.memberships where user_id=a and active) then raise exception 'Staff required' using errcode='42501';end if;
 return jsonb_build_object('vessels',coalesce((select jsonb_agg(to_jsonb(x) order by x.updated_at desc) from (
 select v.id,v.department_id,d.name department,v.name,v.registration,v.owner_id,o.name owner_name,v.capacity,v.fuel_liters,v.fuel_percent,v.trailer,v.last_engine_turn,v.last_launch,v.last_ascent,v.notes,v.version,v.updated_at,v.engine_interval_days,v.fuel_warning_percent,
 (v.engine_interval_days is not null and (v.last_engine_turn is null or v.last_engine_turn+make_interval(days=>v.engine_interval_days)<=now())) engine_due,
 (v.fuel_warning_percent is not null and v.fuel_percent is not null and v.fuel_percent<=v.fuel_warning_percent) fuel_low,
 c.id cycle_id,c.stage,c.requested_at,c.planned_departure,c.planned_return,c.actual_departure,c.actual_return,c.completed_at,c.occupancy,c.responsible,c.destination,
 exists(select 1 from proguard_private.nautical_photos p where p.vessel_id=v.id) has_photo,
 (select count(*) from proguard_private.nautical_finance_links l where l.vessel_id=v.id) finance_link_count,
 (select count(*) from proguard_private.nautical_finance_links l join public.finance_obligations f on f.id=l.obligation_id where l.vessel_id=v.id and f.amount_minor>coalesce((select sum(m.amount_minor) from public.finance_cash_movements m where m.obligation_id=f.id),0)) finance_pending,
 (select count(*) from proguard_private.nautical_finance_links l join public.finance_obligations f on f.id=l.obligation_id where l.vessel_id=v.id and f.due_date<(now() at time zone 'America/Fortaleza')::date and f.amount_minor>coalesce((select sum(m.amount_minor) from public.finance_cash_movements m where m.obligation_id=f.id),0)) finance_overdue,
 case when public.can_access_finance(v.department_id) then (select coalesce(sum(greatest(f.amount_minor-coalesce((select sum(m.amount_minor) from public.finance_cash_movements m where m.obligation_id=f.id),0),0)),0) from proguard_private.nautical_finance_links l join public.finance_obligations f on f.id=l.obligation_id where l.vessel_id=v.id) else null end finance_remaining_minor,
 (select coalesce(jsonb_agg(to_jsonb(e) order by e.created_at desc),'[]'::jsonb) from (select operation,prior_stage,next_stage,source,evidence,created_at from proguard_private.nautical_events where vessel_id=v.id order by created_at desc limit 15)e) history
 from proguard_private.nautical_vessels v join public.departments d on d.id=v.department_id join public.customers o on o.id=v.owner_id
 left join lateral (select * from proguard_private.nautical_cycles c0 where c0.vessel_id=v.id order by c0.requested_at desc limit 1)c on true
 where proguard_private.nautical_access(v.department_id) order by v.updated_at desc limit 300)x),'[]'::jsonb),
 'departments',coalesce((select jsonb_agg(jsonb_build_object('id',d.id,'name',d.name) order by d.name) from public.departments d where proguard_private.nautical_access(d.id)),'[]'::jsonb),
 'owners',coalesce((select jsonb_agg(jsonb_build_object('id',x.id,'name',x.name,'department_id',x.department_id) order by x.name) from (select id,name,department_id from public.customers where archived_at is null and proguard_private.nautical_access(department_id) order by name limit 1000)x),'[]'::jsonb),
 'obligations',case when proguard_private.ops_is_admin() then coalesce((select jsonb_agg(to_jsonb(x)) from (select f.id,f.department_id,f.description,f.amount_minor,f.due_date from public.finance_obligations f where f.direction='receivable' and proguard_private.nautical_dept(f.department_id) and not exists(select 1 from proguard_private.nautical_finance_links l where l.obligation_id=f.id) order by f.created_at desc limit 300)x),'[]'::jsonb) else '[]'::jsonb end);
end;$function$
;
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
   select x.label,x.idx,count(c.id) n from (values ('requested','Solicitações',1),('preparing','Preparando',2),('ready','Prontas',3),('navigating','Navegando',4),('ascent','Subida',5),('returned','Retornadas',6)) x(stage,label,idx)
   left join (select v0.department_id,z.id,z.stage from proguard_private.nautical_vessels v0 cross join lateral (select c0.id,c0.stage from proguard_private.nautical_cycles c0 where c0.vessel_id=v0.id order by c0.requested_at desc limit 1) z where proguard_private.mary_staff_channel_allowed(p_staff,p_thread,v0.department_id)) c on c.stage=x.stage group by x.label,x.idx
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
end;$function$
;
