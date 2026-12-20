-- Descent WhatsApp notices for the vessel owner.
-- A pending balance holds the launch and sends the payment note plus a separate Pix code.

create table if not exists proguard_private.nautical_pix_charge(
 singleton boolean primary key default true check (singleton),
 copy_paste text check (copy_paste is null or char_length(copy_paste) between 20 and 1000),
 updated_at timestamptz not null default clock_timestamp()
);
alter table proguard_private.nautical_pix_charge enable row level security;
revoke all on proguard_private.nautical_pix_charge from public, anon, authenticated, service_role;
insert into proguard_private.nautical_pix_charge(singleton) values (true) on conflict (singleton) do nothing;

create or replace function proguard_private.nautical_open_balance(p_vessel uuid) returns bigint
language sql stable set search_path='' as $$
 select coalesce(sum(greatest(f.amount_minor-coalesce((select sum(m.amount_minor) from public.finance_cash_movements m where m.obligation_id=f.id),0),0)),0)
 from proguard_private.nautical_finance_links l
 join public.finance_obligations f on f.id=l.obligation_id
 where l.vessel_id=p_vessel
$$;
revoke all on function proguard_private.nautical_open_balance(uuid) from public, anon, authenticated, service_role;

create or replace function proguard_private.nautical_descent_clean(p_value text, p_fallback text) returns text
language sql immutable set search_path='' as $$
 select coalesce(nullif(left(btrim(regexp_replace(regexp_replace(regexp_replace(coalesce(p_value,''),'[[:cntrl:]]','','g'),'[*_~`]','','g'),'[[:space:]]+',' ','g')),80),''), p_fallback)
$$;
revoke all on function proguard_private.nautical_descent_clean(text,text) from public, anon, authenticated, service_role;

create or replace function proguard_private.nautical_descent_fuel(p_percent integer) returns text
language sql immutable set search_path='' as $$
 select case
  when p_percent is null then 'não informado'
  when abs(p_percent-0) <= abs(p_percent-25) and abs(p_percent-0) <= abs(p_percent-50) then 'Sem combustível'
  when abs(p_percent-25) <= abs(p_percent-50) and abs(p_percent-25) <= abs(p_percent-75) then 'Reserva'
  when abs(p_percent-50) <= abs(p_percent-75) and abs(p_percent-50) <= abs(p_percent-100) then 'Meio tanque'
  when abs(p_percent-75) <= abs(p_percent-100) then 'Quase cheio'
  else 'Cheio'
 end
$$;
revoke all on function proguard_private.nautical_descent_fuel(integer) from public, anon, authenticated, service_role;

create or replace function proguard_private.nautical_descent_money(p_minor bigint) returns text
language sql immutable set search_path='' as $$
 select 'R$ '||replace(to_char(greatest(coalesce(p_minor,0),0)/100.0,'FM999999990.00'),'.',',')
$$;
revoke all on function proguard_private.nautical_descent_money(bigint) from public, anon, authenticated, service_role;

create or replace function proguard_private.nautical_descent_request_text(p_vessel text, p_requester text, p_date text, p_requested text, p_water text, p_fuel integer, p_pending bigint, p_pix boolean) returns text
language sql immutable set search_path='' as $$
 select case when coalesce(p_pending,0) > 0 then
  '🟡 *DESCIDA SOLICITADA*'||E'\n\n'||
  '🚤 *Embarcação:* '||proguard_private.nautical_descent_clean(p_vessel,'Embarcação')||E'\n'||
  '👤 *Solicitante:* '||proguard_private.nautical_descent_clean(p_requester,'Cliente')||E'\n\n'||
  '📅 *Data:* '||proguard_private.nautical_descent_clean(p_date,'a confirmar')||E'\n'||
  '🕒 *Pedido às:* '||proguard_private.nautical_descent_clean(p_requested,'a confirmar')||E'\n'||
  '🌊 *Na água às:* '||proguard_private.nautical_descent_clean(p_water,'a confirmar')||E'\n'||
  '⛽ *Gasolina:* '||proguard_private.nautical_descent_fuel(p_fuel)||E'\n\n'||
  '💳 *Pendência financeira:* '||proguard_private.nautical_descent_money(p_pending)||E'\n\n'||
  'A descida foi solicitada. Estamos aguardando o pagamento para concluí-la.'||E'\n\n'||
  case when p_pix then 'Use o código Pix abaixo, copie e cole no aplicativo do seu banco. Caso prefira efetuar o pagamento de outra forma, procure nosso escritório dentro da Marina.'
   else 'Procure nosso escritório dentro da Marina para efetuar o pagamento.' end
 else
  '🟢 *DESCIDA SOLICITADA*'||E'\n\n'||
  '🚤 *Embarcação:* '||proguard_private.nautical_descent_clean(p_vessel,'Embarcação')||E'\n'||
  '👤 *Solicitante:* '||proguard_private.nautical_descent_clean(p_requester,'Cliente')||E'\n\n'||
  '📅 *Data:* '||proguard_private.nautical_descent_clean(p_date,'a confirmar')||E'\n'||
  '🕒 *Pedido às:* '||proguard_private.nautical_descent_clean(p_requested,'a confirmar')||E'\n'||
  '🌊 *Na água às:* '||proguard_private.nautical_descent_clean(p_water,'a confirmar')||E'\n'||
  '⛽ *Gasolina:* '||proguard_private.nautical_descent_fuel(p_fuel)||E'\n\n'||
  'A equipe já pode separar a embarcação e confirmar a descida.'
 end
$$;
revoke all on function proguard_private.nautical_descent_request_text(text,text,text,text,text,integer,bigint,boolean) from public, anon, authenticated, service_role;

create or replace function proguard_private.nautical_descent_completed_text(p_vessel text, p_requester text, p_date text, p_water text, p_fuel integer) returns text
language sql immutable set search_path='' as $$
 select '🟢 *DESCIDA CONCLUÍDA*'||E'\n\n'||
  '🚤 *Embarcação:* '||proguard_private.nautical_descent_clean(p_vessel,'Embarcação')||E'\n'||
  '👤 *Solicitante:* '||proguard_private.nautical_descent_clean(p_requester,'Cliente')||E'\n\n'||
  '📅 *Data:* '||proguard_private.nautical_descent_clean(p_date,'a confirmar')||E'\n'||
  '🌊 *Na água às:* '||proguard_private.nautical_descent_clean(p_water,'a confirmar')||E'\n'||
  '⛽ *Gasolina:* '||proguard_private.nautical_descent_fuel(p_fuel)||E'\n\n'||
  'A embarcação já está na água. A vaga continua reservada até a subida.'
$$;
revoke all on function proguard_private.nautical_descent_completed_text(text,text,text,text,integer) from public, anon, authenticated, service_role;

create or replace function proguard_private.nautical_queue_owner_text(p_vessel uuid, p_actor uuid, p_body text, p_key uuid, p_delay interval) returns uuid
language plpgsql security definer set search_path='' as $$
declare v proguard_private.nautical_vessels%rowtype; o uuid; n integer; t uuid; prev proguard_private.meta_outbound%rowtype;
begin
 if p_actor is null or p_key is null or char_length(trim(coalesce(p_body,''))) not between 1 and 1000 then return null; end if;
 select * into v from proguard_private.nautical_vessels where id=p_vessel;
 if not found then return null; end if;
 select * into prev from proguard_private.meta_outbound where created_by=p_actor and request_key=p_key;
 if found then return prev.id; end if;
 select count(distinct th.id), min(th.id::text)::uuid into n, t
 from proguard_private.mary_customer_links l
 join public.customers cu on cu.id=l.customer_id and cu.archived_at is null
 join proguard_private.mary_threads th on th.id=l.thread_id and th.channel='whatsapp' and th.department_id=cu.department_id and th.account_ref='1172289471849809' and th.recipient_ref='1418409091364984'
 where l.customer_id=v.owner_id and l.state='verified' and l.expires_at>now() and proguard_private.meta_allowed(th.id,'text',null);
 if n<>1 then return null; end if;
 insert into proguard_private.meta_outbound(thread_id,department_id,channel,account_ref,recipient_ref,sender_ref,kind,body,status,request_key,created_by,nautical_direct_vessel_id,expires_at,next_at)
 select th.id, th.department_id, th.channel, th.account_ref, th.recipient_ref, th.sender_ref, 'text', trim(p_body), 'queued', p_key, p_actor, v.id, clock_timestamp()+interval '5 minutes', clock_timestamp()+coalesce(p_delay, interval '0')
 from proguard_private.mary_threads th where th.id=t
 returning id into o;
 if o is null or not proguard_private.nautical_direct_eligible(o) then
  if o is not null then delete from proguard_private.meta_outbound where id=o and status='queued'; end if;
  return null;
 end if;
 insert into proguard_private.meta_send_audit(outbound_id,operation,actor_id) values(o,'nautical_customer_queued',p_actor);
 insert into proguard_private.nautical_events(vessel_id,actor_id,source,operation,detail) values(v.id,p_actor,'erp','message_queued',jsonb_build_object('outbound_id',o));
 return o;
end;
$$;
revoke all on function proguard_private.nautical_queue_owner_text(uuid,uuid,text,uuid,interval) from public, anon, authenticated, service_role;

create or replace function proguard_private.nautical_notify_descent(p_vessel uuid, p_cycle uuid, p_actor uuid, p_key uuid, p_kind text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare v proguard_private.nautical_vessels%rowtype; c proguard_private.nautical_cycles%rowtype; owner text; pending bigint; pix text; body text; first uuid; second uuid; stamp timestamptz;
begin
 select * into v from proguard_private.nautical_vessels where id=p_vessel;
 select * into c from proguard_private.nautical_cycles where id=p_cycle;
 if v.id is null or c.id is null then return jsonb_build_object('queued',false); end if;
 select name into owner from public.customers where id=v.owner_id;
 pending:=proguard_private.nautical_open_balance(v.id);
 select nullif(trim(copy_paste),'') into pix from proguard_private.nautical_pix_charge where singleton;
 if p_kind='completed' then
  stamp:=coalesce(v.last_launch, clock_timestamp());
  body:=proguard_private.nautical_descent_completed_text(v.name, owner, to_char(stamp at time zone 'America/Fortaleza','DD/MM'), to_char(stamp at time zone 'America/Fortaleza','HH24:MI'), v.fuel_percent);
  first:=proguard_private.nautical_queue_owner_text(v.id, p_actor, body, md5(p_key::text||':descent-done')::uuid, interval '0');
  return jsonb_build_object('queued', first is not null, 'pix', false);
 end if;
 stamp:=coalesce(c.requested_at, clock_timestamp());
 body:=proguard_private.nautical_descent_request_text(
  v.name, owner,
  to_char(coalesce(c.planned_departure, stamp) at time zone 'America/Fortaleza','DD/MM'),
  to_char(stamp at time zone 'America/Fortaleza','HH24:MI'),
  case when c.planned_departure is null then 'a confirmar' else to_char(c.planned_departure at time zone 'America/Fortaleza','HH24:MI') end,
  v.fuel_percent, pending, pix is not null
 );
 first:=proguard_private.nautical_queue_owner_text(v.id, p_actor, body, md5(p_key::text||':descent-request')::uuid, interval '0');
 if pending>0 and pix is not null and first is not null then
  second:=proguard_private.nautical_queue_owner_text(v.id, p_actor, pix, md5(p_key::text||':descent-pix')::uuid, interval '2 seconds');
 end if;
 return jsonb_build_object('queued', first is not null, 'pix', second is not null, 'pending', pending>0);
end;
$$;
revoke all on function proguard_private.nautical_notify_descent(uuid,uuid,uuid,uuid,text) from public, anon, authenticated, service_role;


CREATE OR REPLACE FUNCTION proguard_private.nautical_action(p_operation text, p_data jsonb, p_key uuid, p_source text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a uuid:=auth.uid(); v proguard_private.nautical_vessels%rowtype; c proguard_private.nautical_cycles%rowtype; d uuid; cid uuid; nxt text; prev text; evidence text; f text; old proguard_private.nautical_receipts%rowtype; result jsonb; p jsonb; own uuid; k text; inbound_id uuid; staff_thread uuid; deps uuid[]; notice jsonb;
begin
 if p_source='whatsapp' then
  if auth.jwt()->>'role' is distinct from 'service_role' or p_operation not in ('advance','engine_turn','edit','request') then raise exception 'Channel action denied' using errcode='42501';end if;
  inbound_id:=(p_data->>'_inbox_id')::uuid;
  select t.id,vc.staff_user into staff_thread,a from proguard_private.channel_inbox i join proguard_private.mary_threads t on (t.channel,t.account_ref,t.recipient_ref,t.sender_ref,t.department_id)=(i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref,i.department_id) join proguard_private.mary_proactive_contacts vc on vc.thread_id=t.id and vc.active and vc.ops_access and vc.expires_at>now() where i.id=inbound_id and i.status='queued' and i.message_kind='text' and i.provider_event_at>now()-interval '5 minutes';
  if not found then raise exception 'Verified inbound required' using errcode='42501';end if;
  p_data:=p_data-'_inbox_id';
 end if;
 if a is null or p_key is null or p_source not in ('erp','mary','whatsapp') or jsonb_typeof(p_data) is distinct from 'object' or octet_length(p_data::text)>40000 then raise exception 'Invalid request' using errcode='42501';end if;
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
  if exists(select 1 from jsonb_object_keys(p_data) x where x not in ('department_id','department_ids','owner_id','name','registration','capacity','fuel_liters','fuel_percent','trailer','notes','planned_departure','planned_return','occupancy','responsible','destination','technical_profile')) then raise exception 'Unknown field' using errcode='22023';end if;
  own:=(p_data->>'owner_id')::uuid;
  if not exists(select 1 from public.customers where id=own and archived_at is null and (department_id=d or (p_source<>'whatsapp' and proguard_private.ops_is_admin() and department_id in (select id from public.departments where name='Comercial')))) then raise exception 'Owner outside department' using errcode='42501';end if;
  deps:=case when p_data ? 'department_ids' then proguard_private.nautical_department_set(d, p_data->'department_ids') else array[d] end;
  insert into proguard_private.nautical_vessels(department_id,owner_id,name,registration,capacity,fuel_liters,fuel_percent,trailer,notes,department_ids)
  values(d,own,trim(p_data->>'name'),upper(trim(p_data->>'registration')),(p_data->>'capacity')::int,(p_data->>'fuel_liters')::numeric,(p_data->>'fuel_percent')::int,coalesce(p_data->>'trailer','unknown'),coalesce(p_data->>'notes',''),deps) returning * into v;
 elsif p_operation in ('edit','request','advance','engine_turn') then
  if (p_data->>'version')::bigint is distinct from v.version then raise exception 'Version conflict' using errcode='23514';end if;
 end if;
 if p_operation in ('register','edit') and p_data?'technical_profile' then
  if p_source='whatsapp' then raise exception 'Technical records require authenticated ERP session' using errcode='42501';end if;
  update proguard_private.nautical_vessels set technical_profile=proguard_private.nautical_profile_merge(technical_profile,p_data->'technical_profile') where id=v.id returning * into v;
 end if;
 if p_operation in ('register','request') then
  if p_operation='request' and exists(select 1 from jsonb_object_keys(p_data) x where x not in ('vessel_id','version','planned_departure','planned_return','occupancy','responsible','destination')) then raise exception 'Unknown field' using errcode='22023';end if;
  if exists(select 1 from proguard_private.nautical_cycles where vessel_id=v.id and stage<>'returned') then raise exception 'Open cycle exists' using errcode='23514';end if;
  if v.capacity is not null and (p_data->>'occupancy')::int>v.capacity then raise exception 'Capacity exceeded' using errcode='23514';end if;
  insert into proguard_private.nautical_cycles(vessel_id,planned_departure,planned_return,occupancy,responsible,destination)
  values(v.id,(p_data->>'planned_departure')::timestamptz,(p_data->>'planned_return')::timestamptz,(p_data->>'occupancy')::int,nullif(trim(p_data->>'responsible'),''),nullif(trim(p_data->>'destination'),'')) returning * into c;
  nxt:=c.stage;
 elsif p_operation='edit' then
  if exists(select 1 from jsonb_object_keys(p_data) x where x not in ('vessel_id','version','name','registration','capacity','fuel_liters','fuel_percent','trailer','notes','planned_departure','planned_return','occupancy','responsible','destination','owner_id','engine_interval_days','fuel_warning_percent','technical_profile','department_ids')) then raise exception 'Unknown field' using errcode='22023';end if;
  if p_data ? 'owner_id' then own:=(p_data->>'owner_id')::uuid;if not exists(select 1 from public.customers where id=own and archived_at is null and (department_id=d or (p_source<>'whatsapp' and proguard_private.ops_is_admin() and department_id in (select id from public.departments where name='Comercial')))) then raise exception 'Owner invalid' using errcode='42501';end if;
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
   fuel_warning_percent=case when p_data?'fuel_warning_percent' then (p_data->>'fuel_warning_percent')::int else fuel_warning_percent end,
   department_ids=case when p_source<>'whatsapp' and p_data?'department_ids' then proguard_private.nautical_department_set(d, p_data->'department_ids') else department_ids end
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
  if nxt='ready' and proguard_private.nautical_open_balance(v.id)>0 then raise exception 'Pagamento pendente' using errcode='23514';end if;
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
 values(v.id,c.id,a,p_source,p_operation,prev,nxt,coalesce(evidence,''),jsonb_build_object('fields',(select coalesce(jsonb_agg(key),'[]'::jsonb) from jsonb_object_keys(p_data) key),'version',v.version,'technical_fields',case when p_data?'technical_profile' then (select coalesce(jsonb_agg(key),'[]'::jsonb) from jsonb_object_keys(p_data->'technical_profile') key) else '[]'::jsonb end));
 if p_operation in ('register','request') or (p_operation='advance' and nxt='ready') then
  notice:=proguard_private.nautical_notify_descent(v.id,c.id,a,p_key,case when p_operation='advance' then 'completed' else 'request' end);
 end if;
 result:=jsonb_build_object('id',v.id,'version',v.version,'cycle_id',c.id,'stage',c.stage,'name',v.name,'notice',notice);
 insert into proguard_private.nautical_receipts(actor_id,request_key,fingerprint,result) values(a,p_key,f,result);
 return result;
end;$function$;

CREATE OR REPLACE FUNCTION proguard_private.mary_admin_nautical(p_inbox uuid, p_thread uuid, p_staff uuid, p_text text, p_kind text, p_default uuid, OUT dept uuid, OUT reply text)
 RETURNS record
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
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
   reply:=case when SQLERRM like '%Pagamento pendente%' then 'A descida só pode ser concluída depois do pagamento.' else 'Não consegui registrar. Confira a etapa, a versão e as permissões no ERP.' end||link;return;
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
end $function$;
