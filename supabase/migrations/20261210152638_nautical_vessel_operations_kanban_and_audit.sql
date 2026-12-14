
create table proguard_private.nautical_vessels(
 id uuid primary key default gen_random_uuid(),
 department_id uuid not null references public.departments(id),
 owner_id uuid not null references public.customers(id),
 name text not null check(char_length(trim(name)) between 2 and 160),
 registration text not null check(char_length(trim(registration)) between 2 and 80),
 capacity integer check(capacity between 1 and 500),
 fuel_liters numeric(10,2) check(fuel_liters between 0 and 100000),
 fuel_percent integer check(fuel_percent between 0 and 100),
 trailer text not null default 'unknown' check(trailer in ('own','proguard','none','unknown')),
 last_engine_turn timestamptz,
 last_launch timestamptz,
 last_ascent timestamptz,
 notes text not null default '' check(char_length(notes)<=2000),
 version bigint not null default 1,
 created_at timestamptz not null default clock_timestamp(),
 updated_at timestamptz not null default clock_timestamp()
);
create unique index nautical_registration_unique on proguard_private.nautical_vessels(upper(regexp_replace(registration,'[[:space:]-]','','g')));
create index nautical_vessel_scope on proguard_private.nautical_vessels(department_id,name);
create table proguard_private.nautical_cycles(
 id uuid primary key default gen_random_uuid(),
 vessel_id uuid not null references proguard_private.nautical_vessels(id),
 stage text not null default 'requested' check(stage in ('requested','preparing','ready','navigating','ascent','returned')),
 requested_at timestamptz not null default clock_timestamp(),
 planned_departure timestamptz, planned_return timestamptz,
 actual_departure timestamptz, actual_return timestamptz, completed_at timestamptz,
 occupancy integer check(occupancy between 0 and 500),
 responsible text check(char_length(responsible)<=160),
 destination text check(char_length(destination)<=240),
 version bigint not null default 1,
 check(planned_return is null or planned_departure is null or planned_return>=planned_departure)
);
create unique index nautical_one_open_cycle on proguard_private.nautical_cycles(vessel_id) where stage<>'returned';
create index nautical_cycles_recent on proguard_private.nautical_cycles(vessel_id,requested_at desc);
create table proguard_private.nautical_events(
 id uuid primary key default gen_random_uuid(), vessel_id uuid not null references proguard_private.nautical_vessels(id),
 cycle_id uuid references proguard_private.nautical_cycles(id),
 actor_id uuid, source text not null check(source in ('erp','mary','whatsapp','system')),
 operation text not null, prior_stage text, next_stage text, evidence text not null default '',
 detail jsonb not null default '{}'::jsonb, created_at timestamptz not null default clock_timestamp()
);
create index nautical_event_vessel on proguard_private.nautical_events(vessel_id,created_at desc);
create table proguard_private.nautical_receipts(
 actor_id uuid not null, request_key uuid not null, fingerprint text not null, result jsonb not null, created_at timestamptz not null default clock_timestamp(), primary key(actor_id,request_key)
);
create table proguard_private.nautical_finance_links(
 vessel_id uuid not null references proguard_private.nautical_vessels(id),
 obligation_id uuid not null unique references public.finance_obligations(id),
 linked_by uuid not null, evidence text not null check(char_length(trim(evidence)) between 3 and 500),
 linked_at timestamptz not null default clock_timestamp(), primary key(vessel_id,obligation_id)
);
create table proguard_private.nautical_photos(
 vessel_id uuid primary key references proguard_private.nautical_vessels(id),
 mime text not null check(mime in ('image/jpeg','image/png')),
 bytes bytea not null check(octet_length(bytes) between 16 and 350000),
 updated_at timestamptz not null default clock_timestamp()
);
alter table proguard_private.nautical_vessels enable row level security;
alter table proguard_private.nautical_cycles enable row level security;
alter table proguard_private.nautical_events enable row level security;
alter table proguard_private.nautical_receipts enable row level security;
alter table proguard_private.nautical_finance_links enable row level security;
alter table proguard_private.nautical_photos enable row level security;
revoke all on proguard_private.nautical_vessels,proguard_private.nautical_cycles,proguard_private.nautical_events,proguard_private.nautical_receipts,proguard_private.nautical_finance_links,proguard_private.nautical_photos from public,anon,authenticated;
create function proguard_private.nautical_dept(p_id uuid) returns boolean language sql stable set search_path='' as $$
 select exists(select 1 from public.departments where id=p_id and name in ('Marina','Garagem Náutica','Zeladoria Náutica','Aluguel de Embarcações','Venda de Embarcações'))
$$;
create function proguard_private.nautical_access(p_id uuid) returns boolean language sql stable set search_path='' as $$
 select proguard_private.nautical_dept(p_id) and public.can_access_crm(p_id)
$$;
create function proguard_private.nautical_cycle_check(p_stage text,p_event text) returns text language sql immutable set search_path='' as $$
 select case when p_stage='requested' and p_event='prepare' then 'preparing'
 when p_stage='preparing' and p_event='ready' then 'ready'
 when p_stage='ready' and p_event='depart' then 'navigating'
 when p_stage='navigating' and p_event='ascend' then 'ascent'
 when p_stage='ascent' and p_event='return' then 'returned' else null end
$$;
create function proguard_private.nautical_action(p_operation text,p_data jsonb,p_key uuid,p_source text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare a uuid:=auth.uid(); v proguard_private.nautical_vessels%rowtype; c proguard_private.nautical_cycles%rowtype; d uuid; cid uuid; nxt text; prev text; evidence text; f text; old proguard_private.nautical_receipts%rowtype; result jsonb; p jsonb; own uuid; k text;
begin
 if a is null or p_key is null or p_source not in ('erp','mary') or jsonb_typeof(p_data) is distinct from 'object' or octet_length(p_data::text)>12000 then raise exception 'Invalid request' using errcode='42501';end if;
 if p_operation not in ('register','edit','request','advance','engine_turn','link_finance') then raise exception 'Tool not allowed' using errcode='22023';end if;
 if p_operation='register' then d:=(p_data->>'department_id')::uuid;
 else select * into v from proguard_private.nautical_vessels where id=(p_data->>'vessel_id')::uuid for update; if not found then raise exception 'Vessel unavailable' using errcode='42501';end if;d:=v.department_id;end if;
 if not proguard_private.nautical_access(d) then raise exception 'Department denied' using errcode='42501';end if;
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
  if exists(select 1 from jsonb_object_keys(p_data) x where x not in ('vessel_id','version','name','registration','capacity','fuel_liters','fuel_percent','trailer','notes','planned_departure','planned_return','occupancy','responsible','destination','owner_id')) then raise exception 'Unknown field' using errcode='22023';end if;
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
   notes=case when p_data?'notes' then coalesce(p_data->>'notes','') else notes end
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
end;$$;
create function proguard_private.nautical_board() returns jsonb language plpgsql stable security definer set search_path='' as $$
declare a uuid:=auth.uid();
begin
 if a is null or not exists(select 1 from public.memberships where user_id=a and active) then raise exception 'Staff required' using errcode='42501';end if;
 return jsonb_build_object('vessels',coalesce((select jsonb_agg(to_jsonb(x) order by x.updated_at desc) from (
 select v.id,v.department_id,d.name department,v.name,v.registration,v.owner_id,o.name owner_name,v.capacity,v.fuel_liters,v.fuel_percent,v.trailer,v.last_engine_turn,v.last_launch,v.last_ascent,v.notes,v.version,v.updated_at,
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
end;$$;
create function proguard_private.nautical_photo_put(p_vessel uuid,p_mime text,p_base64 text,p_version bigint) returns boolean language plpgsql security definer set search_path='' as $$
declare v proguard_private.nautical_vessels%rowtype; b bytea;
begin
 select * into v from proguard_private.nautical_vessels where id=p_vessel for update;
 if auth.uid() is null or not found or not proguard_private.nautical_access(v.department_id) then raise exception 'Access denied' using errcode='42501';end if;
 if v.version<>p_version or p_base64 is null or char_length(p_base64)>470000 or p_mime not in ('image/jpeg','image/png') then raise exception 'Invalid photo/version' using errcode='22023';end if;
 b:=decode(p_base64,'base64');
 if octet_length(b) not between 16 and 350000 or (p_mime='image/jpeg' and substring(b from 1 for 3)<>decode('ffd8ff','hex')) or (p_mime='image/png' and substring(b from 1 for 8)<>decode('89504e470d0a1a0a','hex')) then raise exception 'Invalid image' using errcode='22023';end if;
 insert into proguard_private.nautical_photos(vessel_id,mime,bytes) values(v.id,p_mime,b) on conflict(vessel_id) do update set mime=excluded.mime,bytes=excluded.bytes,updated_at=clock_timestamp();
 update proguard_private.nautical_vessels set version=version+1,updated_at=clock_timestamp() where id=v.id;
 insert into proguard_private.nautical_events(vessel_id,actor_id,source,operation) values(v.id,auth.uid(),'erp','photo_updated');return true;
end;$$;
create function proguard_private.nautical_photo_read(p_vessel uuid) returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('mime',p.mime,'base64',encode(p.bytes,'base64')) from proguard_private.nautical_photos p join proguard_private.nautical_vessels v on v.id=p.vessel_id where p.vessel_id=p_vessel and auth.uid() is not null and proguard_private.nautical_access(v.department_id)
$$;
create function proguard_private.nautical_message(p_vessel uuid,p_body text,p_key uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare v proguard_private.nautical_vessels%rowtype; t uuid; n integer; o uuid;
begin
 select * into v from proguard_private.nautical_vessels where id=p_vessel;
 if auth.uid() is null or not found or not proguard_private.nautical_access(v.department_id) then raise exception 'Access denied' using errcode='42501';end if;
 select count(*),min(l.thread_id::text)::uuid into n,t from proguard_private.mary_customer_links l join proguard_private.mary_threads th on th.id=l.thread_id and th.channel='whatsapp' and th.department_id=v.department_id where l.customer_id=v.owner_id and l.state='verified' and l.expires_at>now() and not exists(select 1 from proguard_private.mary_privacy_requests r where r.customer_id=v.owner_id and r.kind in ('deletion','anonymization','restriction')) and proguard_private.meta_allowed(th.id,'text',null);
 if n<>1 then raise exception 'Exactly one verified owner conversation in open window required' using errcode='23514';end if;
 o:=proguard_private.create_meta_outbound(t,null,'text',p_body,null,p_key);
 if not exists(select 1 from proguard_private.nautical_events e where e.vessel_id=v.id and e.operation='message_proposed' and e.detail->>'outbound_id'=o::text) then insert into proguard_private.nautical_events(vessel_id,actor_id,source,operation,detail) values(v.id,auth.uid(),'erp','message_proposed',jsonb_build_object('outbound_id',o));end if;
 return o;
end;$$;
create function public.nautical_action(p_operation text,p_data jsonb,p_key uuid,p_source text) returns jsonb language sql security invoker set search_path='' as $$select proguard_private.nautical_action(p_operation,p_data,p_key,p_source)$$;
create function public.nautical_board() returns jsonb language sql stable security invoker set search_path='' as $$select proguard_private.nautical_board()$$;
create function public.nautical_photo_put(p_vessel uuid,p_mime text,p_base64 text,p_version bigint) returns boolean language sql security invoker set search_path='' as $$select proguard_private.nautical_photo_put(p_vessel,p_mime,p_base64,p_version)$$;
create function public.nautical_photo_read(p_vessel uuid) returns jsonb language sql stable security invoker set search_path='' as $$select proguard_private.nautical_photo_read(p_vessel)$$;
create function public.nautical_message(p_vessel uuid,p_body text,p_key uuid) returns uuid language sql security invoker set search_path='' as $$select proguard_private.nautical_message(p_vessel,p_body,p_key)$$;
revoke execute on function proguard_private.nautical_dept(uuid),proguard_private.nautical_access(uuid),proguard_private.nautical_cycle_check(text,text),proguard_private.nautical_action(text,jsonb,uuid,text),proguard_private.nautical_board(),proguard_private.nautical_photo_put(uuid,text,text,bigint),proguard_private.nautical_photo_read(uuid),proguard_private.nautical_message(uuid,text,uuid),public.nautical_action(text,jsonb,uuid,text),public.nautical_board(),public.nautical_photo_put(uuid,text,text,bigint),public.nautical_photo_read(uuid),public.nautical_message(uuid,text,uuid) from public,anon,authenticated;
grant execute on function proguard_private.nautical_action(text,jsonb,uuid,text),proguard_private.nautical_board(),proguard_private.nautical_photo_put(uuid,text,text,bigint),proguard_private.nautical_photo_read(uuid),proguard_private.nautical_message(uuid,text,uuid),public.nautical_action(text,jsonb,uuid,text),public.nautical_board(),public.nautical_photo_put(uuid,text,text,bigint),public.nautical_photo_read(uuid),public.nautical_message(uuid,text,uuid) to authenticated;

