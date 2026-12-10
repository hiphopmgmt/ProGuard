
alter table proguard_private.nautical_vessels add column technical_profile jsonb not null default '{}'::jsonb check(jsonb_typeof(technical_profile)='object' and octet_length(technical_profile::text)<=35000);
create table proguard_private.nautical_technical_fields(field_key text primary key,kind text not null check(kind in ('text','date','year','decimal','integer','select')), options jsonb not null default '[]'::jsonb);
alter table proguard_private.nautical_technical_fields enable row level security;
revoke all on proguard_private.nautical_technical_fields from public,anon,authenticated;
insert into proguard_private.nautical_technical_fields(field_key,kind,options) values
('vessel_type','text','[]'::jsonb),
('manufacturer','text','[]'::jsonb),
('model','text','[]'::jsonb),
('build_year','year','[]'::jsonb),
('model_year','year','[]'::jsonb),
('hull_number','text','[]'::jsonb),
('hull_color','text','[]'::jsonb),
('flag','text','[]'::jsonb),
('regulatory_regime','select','["NORMAM-211 — Esporte e recreio","NORMAM-212 — Moto aquática","NORMAM-202 — Navegação interior comercial","NORMAM-201 — Mar aberto comercial","Outro / a confirmar"]'::jsonb),
('navigation_area','text','[]'::jsonb),
('activity','text','[]'::jsonb),
('official_status','select','["A confirmar","Inscrita","Em processo de inscrição","Desativada","Cancelada","Dispensada conforme norma aplicável"]'::jsonb),
('jurisdiction','text','[]'::jsonb),
('registration_date','date','[]'::jsonb),
('tm_number','text','[]'::jsonb),
('imo_number','text','[]'::jsonb),
('call_sign','text','[]'::jsonb),
('mmsi','text','[]'::jsonb),
('keel_date','date','[]'::jsonb),
('construction_launch','date','[]'::jsonb),
('construction_country','text','[]'::jsonb),
('length_m','decimal','[]'::jsonb),
('beam_m','decimal','[]'::jsonb),
('depth_m','decimal','[]'::jsonb),
('draft_m','decimal','[]'::jsonb),
('hull_material','text','[]'::jsonb),
('superstructure_material','text','[]'::jsonb),
('hull_shape','text','[]'::jsonb),
('gross_tonnage','decimal','[]'::jsonb),
('net_tonnage','decimal','[]'::jsonb),
('tonnage_method','text','[]'::jsonb),
('displacement_kg','decimal','[]'::jsonb),
('max_load_kg','decimal','[]'::jsonb),
('passenger_limit','integer','[]'::jsonb),
('crew_limit','integer','[]'::jsonb),
('cabins','integer','[]'::jsonb),
('water_tank_l','decimal','[]'::jsonb),
('fuel_tank_l','decimal','[]'::jsonb),
('secondary_fuel','text','[]'::jsonb),
('secondary_tank_l','decimal','[]'::jsonb),
('propulsion','text','[]'::jsonb),
('engine_count','integer','[]'::jsonb),
('total_power_kw','decimal','[]'::jsonb),
('primary_fuel','text','[]'::jsonb),
('max_power_hp','decimal','[]'::jsonb),
('bow_thrusters','integer','[]'::jsonb),
('mid_thrusters','integer','[]'::jsonb),
('stern_thrusters','integer','[]'::jsonb),
('static_pull_t','decimal','[]'::jsonb),
('transmission','text','[]'::jsonb),
('battery','text','[]'::jsonb),
('generator','text','[]'::jsonb),
('motor_1_type','text','[]'::jsonb),
('motor_1_brand','text','[]'::jsonb),
('motor_1_model','text','[]'::jsonb),
('motor_1_serial','text','[]'::jsonb),
('motor_1_year','year','[]'::jsonb),
('motor_1_power_hp','decimal','[]'::jsonb),
('motor_1_power_kw','decimal','[]'::jsonb),
('motor_1_fuel','text','[]'::jsonb),
('motor_1_hours','decimal','[]'::jsonb),
('motor_1_last_service','date','[]'::jsonb),
('motor_1_next_service','date','[]'::jsonb),
('motor_1_next_hours','decimal','[]'::jsonb),
('motor_1_ownership','text','[]'::jsonb),
('motor_2_type','text','[]'::jsonb),
('motor_2_brand','text','[]'::jsonb),
('motor_2_model','text','[]'::jsonb),
('motor_2_serial','text','[]'::jsonb),
('motor_2_year','year','[]'::jsonb),
('motor_2_power_hp','decimal','[]'::jsonb),
('motor_2_power_kw','decimal','[]'::jsonb),
('motor_2_fuel','text','[]'::jsonb),
('motor_2_hours','decimal','[]'::jsonb),
('motor_2_last_service','date','[]'::jsonb),
('motor_2_next_service','date','[]'::jsonb),
('motor_2_next_hours','decimal','[]'::jsonb),
('motor_2_ownership','text','[]'::jsonb),
('motor_3_type','text','[]'::jsonb),
('motor_3_brand','text','[]'::jsonb),
('motor_3_model','text','[]'::jsonb),
('motor_3_serial','text','[]'::jsonb),
('motor_3_year','year','[]'::jsonb),
('motor_3_power_hp','decimal','[]'::jsonb),
('motor_3_power_kw','decimal','[]'::jsonb),
('motor_3_fuel','text','[]'::jsonb),
('motor_3_hours','decimal','[]'::jsonb),
('motor_3_last_service','date','[]'::jsonb),
('motor_3_next_service','date','[]'::jsonb),
('motor_3_next_hours','decimal','[]'::jsonb),
('motor_3_ownership','text','[]'::jsonb),
('motor_4_type','text','[]'::jsonb),
('motor_4_brand','text','[]'::jsonb),
('motor_4_model','text','[]'::jsonb),
('motor_4_serial','text','[]'::jsonb),
('motor_4_year','year','[]'::jsonb),
('motor_4_power_hp','decimal','[]'::jsonb),
('motor_4_power_kw','decimal','[]'::jsonb),
('motor_4_fuel','text','[]'::jsonb),
('motor_4_hours','decimal','[]'::jsonb),
('motor_4_last_service','date','[]'::jsonb),
('motor_4_next_service','date','[]'::jsonb),
('motor_4_next_hours','decimal','[]'::jsonb),
('motor_4_ownership','text','[]'::jsonb),
('title_kind','select','["TIE","TIEM (documento anterior)","PRPM","Outro / a confirmar"]'::jsonb),
('title_number','text','[]'::jsonb),
('title_issue','date','[]'::jsonb),
('title_expiry','date','[]'::jsonb),
('bade_reference','text','[]'::jsonb),
('ownership_evidence','text','[]'::jsonb),
('purchase_date','date','[]'::jsonb),
('construction_license','text','[]'::jsonb),
('construction_responsibility','text','[]'::jsonb),
('classification_society','text','[]'::jsonb),
('csn_number','text','[]'::jsonb),
('csn_expiry','date','[]'::jsonb),
('crew_certificate','text','[]'::jsonb),
('crew_certificate_expiry','date','[]'::jsonb),
('radio_license','text','[]'::jsonb),
('radio_expiry','date','[]'::jsonb),
('insurance_company','text','[]'::jsonb),
('insurance_policy','text','[]'::jsonb),
('insurance_expiry','date','[]'::jsonb),
('dpem_reference','text','[]'::jsonb),
('dpem_expiry','date','[]'::jsonb),
('mortgage','select','["Sim","Não","A confirmar"]'::jsonb),
('last_survey','date','[]'::jsonb),
('next_survey','date','[]'::jsonb),
('document_reference','text','[]'::jsonb),
('local_restrictions','text','[]'::jsonb),
('lifejackets_adult','integer','[]'::jsonb),
('lifejackets_child','integer','[]'::jsonb),
('lifejackets_class','text','[]'::jsonb),
('lifebuoys','integer','[]'::jsonb),
('liferafts','text','[]'::jsonb),
('extinguishers','text','[]'::jsonb),
('extinguishers_expiry','date','[]'::jsonb),
('bilge_pump','text','[]'::jsonb),
('anchor_gear','text','[]'::jsonb),
('navigation_lights','text','[]'::jsonb),
('sound_signals','text','[]'::jsonb),
('visual_signals','text','[]'::jsonb),
('signals_expiry','date','[]'::jsonb),
('gps','text','[]'::jsonb),
('radar','text','[]'::jsonb),
('depth_sounder','text','[]'::jsonb),
('ais','text','[]'::jsonb),
('radio','text','[]'::jsonb),
('gmdss','text','[]'::jsonb),
('epirb','text','[]'::jsonb),
('first_aid','text','[]'::jsonb),
('safety_check_date','date','[]'::jsonb),
('storage_slot','text','[]'::jsonb),
('storage_type','text','[]'::jsonb),
('trailer_plate','text','[]'::jsonb),
('trailer_capacity_kg','decimal','[]'::jsonb),
('trailer_document','text','[]'::jsonb),
('lifting_points','text','[]'::jsonb),
('handling_notes','text','[]'::jsonb),
('last_maintenance','date','[]'::jsonb),
('next_maintenance','date','[]'::jsonb),
('last_wash','date','[]'::jsonb),
('last_hull_check','date','[]'::jsonb),
('last_battery_check','date','[]'::jsonb),
('warranty_expiry','date','[]'::jsonb),
('technical_assistance','text','[]'::jsonb),
('equipment_notes','text','[]'::jsonb);
create function proguard_private.nautical_profile_merge(p_old jsonb,p_patch jsonb) returns jsonb language plpgsql stable set search_path='' as $$
declare item record; spec proguard_private.nautical_technical_fields%rowtype; result jsonb:=p_old; raw text; n numeric;
begin
 if jsonb_typeof(p_patch) is distinct from 'object' or octet_length(p_patch::text)>35000 then raise exception 'Invalid technical profile' using errcode='22023';end if;
 for item in select key,value from jsonb_each(p_patch) loop
  select * into spec from proguard_private.nautical_technical_fields where field_key=item.key;
  if not found then raise exception 'Unknown technical field' using errcode='22023';end if;
  if item.value='null'::jsonb then result:=result-item.key;continue;end if;
  if jsonb_typeof(item.value) not in ('string','number') then raise exception 'Invalid technical field' using errcode='22023';end if;
  raw:=trim(item.value#>>'{}');
  if raw='' then result:=result-item.key;continue;end if;
  if char_length(raw)>500 or raw ~ '[[:cntrl:]]' then raise exception 'Invalid technical value' using errcode='22023';end if;
  if spec.kind='select' and not spec.options ? raw then raise exception 'Invalid option' using errcode='22023';end if;
  if spec.kind='date' then
   if raw !~ '^\d{4}-\d{2}-\d{2}$' or to_char(raw::date,'YYYY-MM-DD')<>raw then raise exception 'Invalid date' using errcode='22023';end if;
   result:=result||jsonb_build_object(item.key,raw);
  elsif spec.kind in ('year','integer','decimal') then
   if raw !~ '^[0-9]{1,9}(\.[0-9]{1,3})?$' then raise exception 'Invalid number' using errcode='22023';end if;
   n:=raw::numeric;
   if spec.kind in ('year','integer') and n<>trunc(n) or spec.kind='year' and (n<1800 or n>extract(year from current_date)+2) or n>100000000 then raise exception 'Invalid numeric range' using errcode='22023';end if;
   result:=result||jsonb_build_object(item.key,n);
  else result:=result||jsonb_build_object(item.key,raw);end if;
 end loop;
 if octet_length(result::text)>35000 then raise exception 'Technical profile too large' using errcode='22023';end if;
 return result;
end;$$;
revoke execute on function proguard_private.nautical_profile_merge(jsonb,jsonb) from public,anon,authenticated;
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
  if exists(select 1 from jsonb_object_keys(p_data) x where x not in ('department_id','owner_id','name','registration','capacity','fuel_liters','fuel_percent','trailer','notes','planned_departure','planned_return','occupancy','responsible','destination','technical_profile')) then raise exception 'Unknown field' using errcode='22023';end if;
  own:=(p_data->>'owner_id')::uuid;
  if not exists(select 1 from public.customers where id=own and archived_at is null and (department_id=d or (p_source<>'whatsapp' and proguard_private.ops_is_admin() and department_id in (select id from public.departments where name='Comercial')))) then raise exception 'Owner outside department' using errcode='42501';end if;
  insert into proguard_private.nautical_vessels(department_id,owner_id,name,registration,capacity,fuel_liters,fuel_percent,trailer,notes)
  values(d,own,trim(p_data->>'name'),upper(trim(p_data->>'registration')),(p_data->>'capacity')::int,(p_data->>'fuel_liters')::numeric,(p_data->>'fuel_percent')::int,coalesce(p_data->>'trailer','unknown'),coalesce(p_data->>'notes','')) returning * into v;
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
  if exists(select 1 from jsonb_object_keys(p_data) x where x not in ('vessel_id','version','name','registration','capacity','fuel_liters','fuel_percent','trailer','notes','planned_departure','planned_return','occupancy','responsible','destination','owner_id','engine_interval_days','fuel_warning_percent','technical_profile')) then raise exception 'Unknown field' using errcode='22023';end if;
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
 select v.id,v.department_id,d.name department,v.name,v.registration,v.owner_id,o.name owner_name,v.capacity,v.fuel_liters,v.fuel_percent,v.trailer,v.last_engine_turn,v.last_launch,v.last_ascent,v.notes,v.version,v.updated_at,v.engine_interval_days,v.fuel_warning_percent,v.technical_profile,
 (select count(*) from jsonb_each_text(v.technical_profile) kv where kv.key in ('title_expiry','csn_expiry','crew_certificate_expiry','radio_expiry','insurance_expiry','dpem_expiry','extinguishers_expiry','signals_expiry','next_survey') and kv.value::date < (now() at time zone 'America/Fortaleza')::date) recorded_expired_dates,
 (v.engine_interval_days is not null and (v.last_engine_turn is null or v.last_engine_turn+make_interval(days=>v.engine_interval_days)<=now())) engine_due,
 (v.fuel_warning_percent is not null and v.fuel_percent is not null and v.fuel_percent<=v.fuel_warning_percent) fuel_low,
 c.id cycle_id,c.stage,c.requested_at,c.planned_departure,c.planned_return,c.actual_departure,c.actual_return,c.completed_at,c.occupancy,c.responsible,c.destination,
 exists(select 1 from proguard_private.nautical_photos p where p.vessel_id=v.id) has_photo,
 (select count(*) from proguard_private.nautical_finance_links l where l.vessel_id=v.id) finance_link_count,
 (select count(*) from proguard_private.nautical_finance_links l join public.finance_obligations f on f.id=l.obligation_id where l.vessel_id=v.id and f.amount_minor>coalesce((select sum(m.amount_minor) from public.finance_cash_movements m where m.obligation_id=f.id),0)) finance_pending,
 (select count(*) from proguard_private.nautical_finance_links l join public.finance_obligations f on f.id=l.obligation_id where l.vessel_id=v.id and f.due_date<(now() at time zone 'America/Fortaleza')::date and f.amount_minor>coalesce((select sum(m.amount_minor) from public.finance_cash_movements m where m.obligation_id=f.id),0)) finance_overdue,
 (select coalesce(sum(greatest(f.amount_minor-coalesce((select sum(m.amount_minor) from public.finance_cash_movements m where m.obligation_id=f.id),0),0)),0) from proguard_private.nautical_finance_links l join public.finance_obligations f on f.id=l.obligation_id where l.vessel_id=v.id) finance_remaining_minor,
 (select coalesce(jsonb_agg(to_jsonb(e) order by e.created_at desc),'[]'::jsonb) from (select operation,prior_stage,next_stage,source,evidence,created_at from proguard_private.nautical_events where vessel_id=v.id order by created_at desc limit 15)e) history
 from proguard_private.nautical_vessels v join public.departments d on d.id=v.department_id join public.customers o on o.id=v.owner_id
 left join lateral (select * from proguard_private.nautical_cycles c0 where c0.vessel_id=v.id order by c0.requested_at desc limit 1)c on true
 where proguard_private.nautical_access(v.department_id) order by v.updated_at desc limit 300)x),'[]'::jsonb),
 'departments',coalesce((select jsonb_agg(jsonb_build_object('id',d.id,'name',d.name) order by d.name) from public.departments d where proguard_private.nautical_access(d.id)),'[]'::jsonb),
 'owners',coalesce((select jsonb_agg(jsonb_build_object('id',x.id,'name',x.name,'department_id',x.department_id) order by x.name) from (select id,name,department_id from public.customers where archived_at is null and (proguard_private.nautical_access(department_id) or (proguard_private.ops_is_admin() and department_id in (select id from public.departments where name='Comercial'))) order by name limit 1000)x),'[]'::jsonb),
 'obligations',case when proguard_private.ops_is_admin() then coalesce((select jsonb_agg(to_jsonb(x)) from (select f.id,f.department_id,f.description,f.amount_minor,f.due_date from public.finance_obligations f where f.direction='receivable' and proguard_private.nautical_dept(f.department_id) and not exists(select 1 from proguard_private.nautical_finance_links l where l.obligation_id=f.id) order by f.created_at desc limit 300)x),'[]'::jsonb) else '[]'::jsonb end);
end;$function$
;

