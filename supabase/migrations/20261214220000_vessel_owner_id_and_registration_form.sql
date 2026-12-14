-- The nautical form retries owner creation with a client id. Column privileges omitted id, so every save failed.
grant insert (id) on public.customers to authenticated;

alter table proguard_private.nautical_vessels
 add column department_ids uuid[] not null default '{}';
update proguard_private.nautical_vessels set department_ids=array[department_id] where cardinality(department_ids)=0;
alter table proguard_private.nautical_vessels
 add constraint nautical_department_ids_shape check (cardinality(department_ids) between 1 and 8 and department_id = any(department_ids));
alter table proguard_private.nautical_vessels alter column department_ids drop default;

create function proguard_private.nautical_can_vessel(p_primary uuid, p_ids uuid[]) returns boolean
language sql stable set search_path='' as $$
 select proguard_private.nautical_access(p_primary) or exists(select 1 from unnest(coalesce(p_ids,'{}'::uuid[])) x where proguard_private.nautical_access(x));
$$;
revoke execute on function proguard_private.nautical_can_vessel(uuid,uuid[]) from public,anon,authenticated;

create function proguard_private.nautical_department_set(p_primary uuid, p_ids jsonb) returns uuid[]
language plpgsql stable set search_path='' as $$
declare item jsonb; out_ids uuid[]:=array[]::uuid[]; x uuid;
begin
 if p_ids is null or jsonb_typeof(p_ids)<>'array' or jsonb_array_length(p_ids) not between 1 and 8 then raise exception 'Invalid departments' using errcode='22023';end if;
 for item in select value from jsonb_array_elements(p_ids) loop
  if jsonb_typeof(item)<>'string' or (item#>>'{}') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then raise exception 'Invalid departments' using errcode='22023';end if;
  x:=(item#>>'{}')::uuid;
  if not proguard_private.nautical_dept(x) or not proguard_private.nautical_access(x) then raise exception 'Department denied' using errcode='42501';end if;
  if not x = any(out_ids) then out_ids:=out_ids||x;end if;
 end loop;
 if cardinality(out_ids)<1 or not p_primary = any(out_ids) then raise exception 'Primary department required' using errcode='22023';end if;
 return out_ids;
end $$;
revoke execute on function proguard_private.nautical_department_set(uuid,jsonb) from public,anon,authenticated;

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
 select v.id,v.department_id,v.department_ids,d.name department,v.name,v.registration,v.owner_id,o.name owner_name,v.capacity,v.fuel_liters,v.fuel_percent,v.trailer,v.last_engine_turn,v.last_launch,v.last_ascent,v.notes,v.version,v.updated_at,v.engine_interval_days,v.fuel_warning_percent,v.technical_profile,
 (select count(*) from jsonb_each_text(v.technical_profile) kv where case when kv.key in ('title_expiry','csn_expiry','crew_certificate_expiry','radio_expiry','insurance_expiry','dpem_expiry','extinguishers_expiry','signals_expiry','next_survey') then kv.value::date < (now() at time zone 'America/Fortaleza')::date else false end) recorded_expired_dates,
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
 where proguard_private.nautical_can_vessel(v.department_id, v.department_ids) order by v.updated_at desc limit 300)x),'[]'::jsonb),
 'departments',coalesce((select jsonb_agg(jsonb_build_object('id',d.id,'name',d.name) order by d.name) from public.departments d where proguard_private.nautical_access(d.id)),'[]'::jsonb),
 'owners',coalesce((select jsonb_agg(jsonb_build_object('id',x.id,'name',x.name,'department_id',x.department_id) order by x.name) from (select id,name,department_id from public.customers where archived_at is null and (proguard_private.nautical_access(department_id) or (proguard_private.ops_is_admin() and department_id in (select id from public.departments where name='Comercial'))) order by name limit 1000)x),'[]'::jsonb),
 'obligations',case when proguard_private.ops_is_admin() then coalesce((select jsonb_agg(to_jsonb(x)) from (select f.id,f.department_id,f.description,f.amount_minor,f.due_date from public.finance_obligations f where f.direction='receivable' and proguard_private.nautical_dept(f.department_id) and not exists(select 1 from proguard_private.nautical_finance_links l where l.obligation_id=f.id) order by f.created_at desc limit 300)x),'[]'::jsonb) else '[]'::jsonb end);
end;$function$
;
CREATE OR REPLACE FUNCTION proguard_private.nautical_action(p_operation text, p_data jsonb, p_key uuid, p_source text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a uuid:=auth.uid(); v proguard_private.nautical_vessels%rowtype; c proguard_private.nautical_cycles%rowtype; d uuid; cid uuid; nxt text; prev text; evidence text; f text; old proguard_private.nautical_receipts%rowtype; result jsonb; p jsonb; own uuid; k text; inbound_id uuid; staff_thread uuid; deps uuid[];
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
 result:=jsonb_build_object('id',v.id,'version',v.version,'cycle_id',c.id,'stage',c.stage,'name',v.name);
 insert into proguard_private.nautical_receipts(actor_id,request_key,fingerprint,result) values(a,p_key,f,result);
 return result;
end;$function$
;

create or replace function proguard_private.nautical_photo_put(p_vessel uuid,p_mime text,p_base64 text,p_version bigint) returns boolean language plpgsql security definer set search_path='' as $$
declare v proguard_private.nautical_vessels%rowtype; b bytea;
begin
 select * into v from proguard_private.nautical_vessels where id=p_vessel for update;
 if auth.uid() is null or not found or not proguard_private.nautical_can_vessel(v.department_id, v.department_ids) then raise exception 'Access denied' using errcode='42501';end if;
 if v.version<>p_version or p_base64 is null or char_length(p_base64)>470000 or p_mime not in ('image/jpeg','image/png') then raise exception 'Invalid photo/version' using errcode='22023';end if;
 b:=decode(p_base64,'base64');
 if octet_length(b) not between 16 and 350000 or (p_mime='image/jpeg' and substring(b from 1 for 3)<>decode('ffd8ff','hex')) or (p_mime='image/png' and substring(b from 1 for 8)<>decode('89504e470d0a1a0a','hex')) then raise exception 'Invalid image' using errcode='22023';end if;
 insert into proguard_private.nautical_photos(vessel_id,mime,bytes) values(v.id,p_mime,b) on conflict(vessel_id) do update set mime=excluded.mime,bytes=excluded.bytes,updated_at=clock_timestamp();
 update proguard_private.nautical_vessels set version=version+1,updated_at=clock_timestamp() where id=v.id;
 insert into proguard_private.nautical_events(vessel_id,actor_id,source,operation) values(v.id,auth.uid(),'erp','photo_updated');return true;
end;$$;

create or replace function proguard_private.nautical_photo_read(p_vessel uuid) returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('mime',p.mime,'base64',encode(p.bytes,'base64')) from proguard_private.nautical_photos p join proguard_private.nautical_vessels v on v.id=p.vessel_id where p.vessel_id=p_vessel and auth.uid() is not null and proguard_private.nautical_can_vessel(v.department_id, v.department_ids)
$$;

create table proguard_private.nautical_files(
 id uuid primary key default gen_random_uuid(),
 vessel_id uuid not null references proguard_private.nautical_vessels(id),
 kind text not null check(kind in ('document','photo')),
 filename text not null check(char_length(filename) between 1 and 120),
 mime text not null check(mime in ('image/jpeg','image/png','application/pdf')),
 bytes bytea not null check(octet_length(bytes) between 16 and 700000),
 created_by uuid not null,
 created_at timestamptz not null default clock_timestamp()
);
create index nautical_files_vessel on proguard_private.nautical_files(vessel_id,created_at desc);
alter table proguard_private.nautical_files enable row level security;
revoke all on proguard_private.nautical_files from public,anon,authenticated;

create function proguard_private.nautical_file_put(p_vessel uuid,p_kind text,p_name text,p_mime text,p_base64 text) returns uuid
language plpgsql security definer set search_path='' as $$
declare v proguard_private.nautical_vessels%rowtype; b bytea; id uuid;
begin
 select * into v from proguard_private.nautical_vessels where id=p_vessel for update;
 if auth.uid() is null or not found or not proguard_private.nautical_can_vessel(v.department_id, v.department_ids) then raise exception 'Access denied' using errcode='42501';end if;
 if p_kind not in ('document','photo') or p_mime not in ('image/jpeg','image/png','application/pdf') or p_base64 is null or char_length(p_base64)>950000 or char_length(trim(p_name)) not between 1 and 120 or p_name ~ '[[:cntrl:]]' then raise exception 'Invalid file' using errcode='22023';end if;
 if (select count(*) from proguard_private.nautical_files where vessel_id=v.id)>=6 then raise exception 'File limit' using errcode='23514';end if;
 b:=decode(p_base64,'base64');
 if octet_length(b) not between 16 and 700000 then raise exception 'Invalid file' using errcode='22023';end if;
 if (p_mime='image/jpeg' and substring(b from 1 for 3)<>decode('ffd8ff','hex')) or (p_mime='image/png' and substring(b from 1 for 8)<>decode('89504e470d0a1a0a','hex')) or (p_mime='application/pdf' and substring(b from 1 for 5)<>'%PDF-'::bytea) then raise exception 'Invalid file' using errcode='22023';end if;
 insert into proguard_private.nautical_files(vessel_id,kind,filename,mime,bytes,created_by) values(v.id,p_kind,trim(p_name),p_mime,b,auth.uid()) returning nautical_files.id into id;
 insert into proguard_private.nautical_events(vessel_id,actor_id,source,operation,detail) values(v.id,auth.uid(),'erp','file_stored',jsonb_build_object('kind',p_kind,'file_id',id));
 return id;
end $$;
revoke execute on function proguard_private.nautical_file_put(uuid,text,text,text,text) from public,anon,authenticated;
create function public.nautical_file_put(p_vessel uuid,p_kind text,p_name text,p_mime text,p_base64 text) returns uuid
language sql security invoker set search_path='' as $$ select proguard_private.nautical_file_put(p_vessel,p_kind,p_name,p_mime,p_base64) $$;
revoke execute on function public.nautical_file_put(uuid,text,text,text,text) from public,anon;
grant execute on function proguard_private.nautical_file_put(uuid,text,text,text,text), public.nautical_file_put(uuid,text,text,text,text) to authenticated;
