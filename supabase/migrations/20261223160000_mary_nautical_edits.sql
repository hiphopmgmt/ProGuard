-- Mirror the single-field authenticated Mary editor. The ERP and staff WhatsApp
-- have separate existing workflows. Preserve their validation and replay keys.
create function proguard_private.nautical_mary_edit_payload(p_data jsonb,p_current jsonb)
returns jsonb language plpgsql immutable set search_path='' as $$
declare changes jsonb; field text; value jsonb;
begin
 if jsonb_typeof(p_data) is distinct from 'object' or
    p_data->>'vessel_id' is distinct from p_current->>'id' or
    p_data->'version' is distinct from p_current->'version' or
    not (p_data ?& array['version','vessel_id']) then
  raise exception 'Invalid edit context' using errcode='22023';
 end if;
 changes:=p_data-'vessel_id'-'version';
 if (select count(*) from jsonb_object_keys(changes))<>1 then
  raise exception 'Specify exactly one field' using errcode='22023';
 end if;
 select key,changes->key into field,value from jsonb_object_keys(changes) as k(key);
 if field='technical_profile' then
  if jsonb_typeof(value)<>'object' then raise exception 'Invalid technical profile' using errcode='22023'; end if;
  if (select count(*) from jsonb_object_keys(value))<>1 then
   raise exception 'Specify exactly one technical field' using errcode='22023';
  end if;
 elsif field in ('capacity','fuel_liters','fuel_percent','occupancy','engine_interval_days','fuel_warning_percent') then
  if jsonb_typeof(value) not in ('number','null') then raise exception 'Expected a number' using errcode='22023'; end if;
 elsif field in ('name','registration','trailer','notes','planned_departure','planned_return','responsible','destination') then
  if jsonb_typeof(value) not in ('string','null') then raise exception 'Expected text' using errcode='22023'; end if;
 else
  raise exception 'Field unavailable in Mary' using errcode='22023';
 end if;
 return p_data;
end $$;
revoke all on function proguard_private.nautical_mary_edit_payload(jsonb,jsonb) from public,anon,authenticated,service_role;

-- Preserve the existing action and grants. Validate only after authorization,
-- idempotent replay and version checks, before any profile or vessel mutation.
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
 if a is null or p_key is null or p_source is null or p_operation is null or p_source not in ('erp','mary','whatsapp') or jsonb_typeof(p_data) is distinct from 'object' or octet_length(p_data::text)>40000 then raise exception 'Invalid request' using errcode='42501';end if;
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
 if p_source='mary' and p_operation='edit' then
  p_data:=proguard_private.nautical_mary_edit_payload(p_data,jsonb_build_object('id',v.id,'version',v.version));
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
