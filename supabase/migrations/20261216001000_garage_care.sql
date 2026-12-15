-- Garage care, batch work and photographic inspections.
-- Direct table access is denied. Authenticated callers use the public wrappers.
-- Engine completion calls nautical_action. Fuel scheduling is retry-safe.
-- A maintenance row is a request, not an ERP maintenance order.
-- Inspection bytes are not the vessel cover.

create function proguard_private.garage_care_child_key(p_actor uuid, p_key uuid, p_salt text) returns uuid
language sql immutable set search_path='' as $$
  select (substr(h,1,8)||'-'||substr(h,9,4)||'-'||substr(h,13,4)||'-'||substr(h,17,4)||'-'||substr(h,21,12))::uuid
  from (select md5(p_actor::text||'/'||p_key::text||'/'||p_salt) as h) s;
$$;

create function proguard_private.garage_care_uuid(p_value text) returns uuid
language plpgsql security definer set search_path='' as $$
begin
  if coalesce(p_value,'') !~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$' then
    raise exception 'Invalid care request' using errcode='22023';
  end if;
  return p_value::uuid;
end $$;

create function proguard_private.garage_care_clean(p_value text, p_min integer, p_max integer, p_newlines boolean) returns text
language plpgsql security definer set search_path='' as $$
declare v_text text := trim(coalesce(p_value,'')); v_probe text;
begin
  if char_length(v_text) < p_min or char_length(v_text) > p_max then
    raise exception 'Invalid care request' using errcode='22023';
  end if;
  v_probe := case when p_newlines then translate(v_text, chr(9)||chr(10)||chr(13), '') else v_text end;
  if v_probe ~ '[[:cntrl:]]' then raise exception 'Invalid care request' using errcode='22023'; end if;
  return v_text;
end $$;

create function proguard_private.garage_care_eligible(p_user uuid, p_dept uuid) returns boolean
language sql stable security definer set search_path='' as $$
  select exists(
    select 1 from public.memberships m
    join auth.users u on u.id=m.user_id
    where m.user_id=p_user and m.active and m.role in ('admin','manager','operator')
      and u.deleted_at is null and u.email_confirmed_at is not null
      and (m.role='admin' or m.department_id=p_dept)
  );
$$;

create table proguard_private.garage_care_jobs(
 id uuid primary key default gen_random_uuid(),
 batch_id uuid not null,
 vessel_id uuid not null references proguard_private.nautical_vessels(id),
 department_id uuid not null references public.departments(id),
 kind text not null check (kind in ('washing','polishing','battery','cover','hull','rinse','engine','inspection','maintenance','work','fuel')),
 status text not null default 'scheduled' check (status in ('scheduled','assigned','in_progress','completed','cancelled')),
 title text not null check (char_length(trim(title)) between 2 and 160),
 note text not null default '' check (char_length(note)<=1000),
 scheduled_for timestamptz not null,
 due_at timestamptz,
 assignee_id uuid references auth.users(id),
 priority text not null default 'normal' check (priority in ('low','normal','high','critical')),
 category text,
 version bigint not null default 1 check (version>=1),
 work_order_id uuid references public.service_work_orders(id),
 task_id uuid references public.operational_tasks(id),
 created_by uuid not null references auth.users(id),
 created_at timestamptz not null default clock_timestamp(),
 updated_at timestamptz not null default clock_timestamp(),
 completed_at timestamptz,
 check (due_at is null or due_at>=scheduled_for),
 check (completed_at is null or status='completed'),
 check (assignee_id is null or status<>'scheduled'),
 check (category is null or (kind='inspection' and category in ('intake','pre_departure','return','maintenance','washing','damage'))),
 check ((kind='work')=(work_order_id is not null)),
 check ((kind='fuel')=(task_id is not null))
);
create index garage_care_jobs_vessel_idx on proguard_private.garage_care_jobs(vessel_id,status);
create index garage_care_jobs_open_idx on proguard_private.garage_care_jobs(vessel_id) where status in ('scheduled','assigned','in_progress');

create table proguard_private.garage_care_events(
 id uuid primary key default gen_random_uuid(),
 job_id uuid not null references proguard_private.garage_care_jobs(id),
 vessel_id uuid not null references proguard_private.nautical_vessels(id),
 department_id uuid not null references public.departments(id),
 event text not null check (event in ('scheduled','assigned','started','completed','cancelled')),
 note text not null default '' check (char_length(note)<=1000),
 actor_id uuid not null references auth.users(id),
 assignee_id uuid references auth.users(id),
 created_at timestamptz not null default clock_timestamp()
);
create index garage_care_events_job_idx on proguard_private.garage_care_events(job_id,created_at desc);

create table proguard_private.garage_care_receipts(
 actor_id uuid not null references auth.users(id),
 request_key uuid not null,
 fingerprint text not null check (fingerprint ~ '^[0-9a-f]{64}$'),
 result jsonb not null check (jsonb_typeof(result)='object'),
 created_at timestamptz not null default clock_timestamp(),
 primary key (actor_id,request_key)
);
create index garage_care_receipts_actor_idx on proguard_private.garage_care_receipts(actor_id,created_at desc);

create table proguard_private.garage_inspections(
 id uuid primary key default gen_random_uuid(),
 vessel_id uuid not null references proguard_private.nautical_vessels(id),
 department_id uuid not null references public.departments(id),
 category text not null check (category in ('intake','pre_departure','return','maintenance','washing','damage')),
 observation text not null default '' check (char_length(observation)<=500),
 author_id uuid not null references auth.users(id),
 recorded_at timestamptz not null default clock_timestamp(),
 request_key uuid not null,
 unique (author_id,request_key)
);
create index garage_inspections_vessel_idx on proguard_private.garage_inspections(vessel_id,recorded_at desc);

create table proguard_private.garage_inspection_photos(
 inspection_id uuid primary key references proguard_private.garage_inspections(id),
 mime text not null check (mime in ('image/jpeg','image/png')),
 bytes bytea not null check (octet_length(bytes) between 16 and 350000)
);

alter table proguard_private.garage_care_jobs enable row level security;
alter table proguard_private.garage_care_events enable row level security;
alter table proguard_private.garage_care_receipts enable row level security;
alter table proguard_private.garage_inspections enable row level security;
alter table proguard_private.garage_inspection_photos enable row level security;
revoke all on proguard_private.garage_care_jobs,proguard_private.garage_care_events,proguard_private.garage_care_receipts,proguard_private.garage_inspections,proguard_private.garage_inspection_photos from public,anon,authenticated,service_role;
create policy garage_care_jobs_deny_all on proguard_private.garage_care_jobs for all to authenticated using (false) with check (false);
create policy garage_care_events_deny_all on proguard_private.garage_care_events for all to authenticated using (false) with check (false);
create policy garage_care_receipts_deny_all on proguard_private.garage_care_receipts for all to authenticated using (false) with check (false);
create policy garage_inspections_deny_all on proguard_private.garage_inspections for all to authenticated using (false) with check (false);
create policy garage_inspection_photos_deny_all on proguard_private.garage_inspection_photos for all to authenticated using (false) with check (false);
create trigger garage_care_jobs_audit after insert or update on proguard_private.garage_care_jobs for each row execute function proguard_private.erp_record_audit();
create trigger garage_inspections_audit after insert on proguard_private.garage_inspections for each row execute function proguard_private.erp_record_audit();

create function proguard_private.garage_care_begin(p_key uuid, p_fingerprint text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); old proguard_private.garage_care_receipts%rowtype;
begin
  if actor is null or p_key is null or p_fingerprint is null or p_fingerprint !~ '^[0-9a-f]{64}$' then
    raise exception 'Invalid care request' using errcode='42501';
  end if;
  if not proguard_private.nautical_staff() then raise exception 'Access denied' using errcode='42501'; end if;
  perform pg_advisory_xact_lock(hashtextextended('garage-care:'||actor::text||':'||p_key::text,0));
  select * into old from proguard_private.garage_care_receipts where actor_id=actor and request_key=p_key;
  if found then
    if old.fingerprint<>p_fingerprint then raise exception 'Reference conflict' using errcode='23505'; end if;
    return old.result;
  end if;
  if (select count(*) from proguard_private.garage_care_receipts where actor_id=actor and created_at>now()-interval '1 minute')>=30 then
    raise exception 'Rate limit' using errcode='22023';
  end if;
  return null;
end $$;

create function proguard_private.garage_care_finish(p_key uuid, p_fingerprint text, p_result jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
begin
  if auth.uid() is null or p_result is null or jsonb_typeof(p_result) is distinct from 'object' then
    raise exception 'Invalid care request' using errcode='22023';
  end if;
  insert into proguard_private.garage_care_receipts(actor_id,request_key,fingerprint,result)
  values (auth.uid(),p_key,p_fingerprint,p_result);
  return p_result;
end $$;

create function proguard_private.garage_care_schedule(p_key uuid, p_data jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=auth.uid();
  v_kind text; v_vessels jsonb; v_ordered jsonb; v_item jsonb; v_when timestamptz; v_due timestamptz;
  v_assignee uuid; v_note text; v_priority text; v_title text; v_category text; v_fingerprint text; v_replay jsonb;
  v_batch uuid:=gen_random_uuid(); v_rows jsonb:='[]'::jsonb; vessel proguard_private.nautical_vessels%rowtype;
  v_customer uuid; v_work uuid; v_task uuid; v_job uuid; v_version bigint; v_status text; v_dept uuid; i integer;
begin
  if actor is null or not proguard_private.nautical_staff() then raise exception 'Access denied' using errcode='42501'; end if;
  if p_key is null or jsonb_typeof(p_data) is distinct from 'object' or octet_length(p_data::text)>24000 then
    raise exception 'Invalid care request' using errcode='22023';
  end if;
  if exists(select 1 from jsonb_object_keys(p_data) as object_key where object_key not in ('kind','vessels','scheduled_for','due_at','assignee_id','note','priority','title','category')) then
    raise exception 'Invalid care request' using errcode='22023';
  end if;
  v_kind:=p_data->>'kind';
  if v_kind not in ('washing','polishing','battery','cover','hull','rinse','engine','inspection','maintenance','work','fuel') then
    raise exception 'Invalid care request' using errcode='22023';
  end if;
  v_vessels:=p_data->'vessels';
  if jsonb_typeof(v_vessels) is distinct from 'array' or jsonb_array_length(v_vessels)<1 then
    raise exception 'Invalid care request' using errcode='22023';
  end if;
  if jsonb_array_length(v_vessels)>20 then raise exception 'Batch limit' using errcode='22023'; end if;
  if exists(
    select 1 from jsonb_array_elements(v_vessels) as vessel_row(vessel_item)
    where jsonb_typeof(vessel_item) is distinct from 'object'
      or exists(select 1 from jsonb_object_keys(vessel_item) as object_key where object_key not in ('id','department_id'))
      or coalesce(vessel_item->>'id','') !~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
      or coalesce(vessel_item->>'department_id','') !~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
  ) then raise exception 'Invalid care request' using errcode='22023'; end if;
  if exists(select 1 from jsonb_array_elements(v_vessels) as vessel_row(vessel_item) group by lower(vessel_item->>'id') having count(*)>1) then
    raise exception 'Duplicate vessel' using errcode='22023';
  end if;
  if coalesce(p_data->>'scheduled_for','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}(:[0-9]{2}(\.[0-9]{1,6})?)?(Z|[+-][0-9]{2}:[0-9]{2})$' then
    raise exception 'Invalid schedule' using errcode='22023';
  end if;
  begin
    v_when:=(p_data->>'scheduled_for')::timestamptz;
  exception when others then raise exception 'Invalid schedule' using errcode='22023'; end;
  if coalesce(p_data->>'due_at','')='' then v_due:=null;
  elsif p_data->>'due_at' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}(:[0-9]{2}(\.[0-9]{1,6})?)?(Z|[+-][0-9]{2}:[0-9]{2})$' then
    raise exception 'Invalid schedule' using errcode='22023';
  else
    begin v_due:=(p_data->>'due_at')::timestamptz; exception when others then raise exception 'Invalid schedule' using errcode='22023'; end;
  end if;
  if v_when<now()-interval '5 minutes' or v_when>now()+interval '366 days' or v_due is not null and (v_due<v_when or v_due>v_when+interval '366 days') then
    raise exception 'Invalid schedule' using errcode='22023';
  end if;
  v_note:=proguard_private.garage_care_clean(p_data->>'note',0,1000,true);
  if v_kind='work' and char_length(v_note)<2 then raise exception 'Work description required' using errcode='22023'; end if;
  v_priority:=coalesce(nullif(trim(coalesce(p_data->>'priority','')),''),'normal');
  if v_priority not in ('low','normal','high','critical') then raise exception 'Invalid care request' using errcode='22023'; end if;
  v_title:=nullif(trim(coalesce(p_data->>'title','')),'');
  if v_title is null then
    v_title:=case v_kind
      when 'washing' then 'Lavagem' when 'polishing' then 'Polimento' when 'battery' then 'Bateria' when 'cover' then 'Capa'
      when 'hull' then 'Casco' when 'rinse' then 'Enxágue pós-passeio' when 'engine' then 'Giro do motor' when 'inspection' then 'Inspeção'
      when 'maintenance' then 'Manutenção' when 'work' then 'Serviço' when 'fuel' then 'Abastecimento' end;
  end if;
  v_title:=proguard_private.garage_care_clean(v_title,2,160,false);
  v_category:=nullif(trim(coalesce(p_data->>'category','')),'');
  if v_category is not null and (v_kind<>'inspection' or v_category not in ('intake','pre_departure','return','maintenance','washing','damage')) then
    raise exception 'Invalid care request' using errcode='22023';
  end if;
  if coalesce(p_data->>'assignee_id','')='' then v_assignee:=null; else v_assignee:=proguard_private.garage_care_uuid(p_data->>'assignee_id'); end if;
  select coalesce(jsonb_agg(jsonb_build_object('id',lower(vessel_item->>'id'),'department_id',lower(vessel_item->>'department_id')) order by lower(vessel_item->>'id')),'[]'::jsonb)
    into v_ordered from jsonb_array_elements(v_vessels) as vessel_row(vessel_item);
  v_fingerprint:=encode(sha256(convert_to(jsonb_build_array('schedule',v_kind,v_title,v_note,v_priority,to_jsonb(v_category),v_when,v_due,coalesce(v_assignee::text,''),v_ordered)::text,'UTF8')),'hex');
  v_replay:=proguard_private.garage_care_begin(p_key,v_fingerprint);
  if v_replay is not null then return v_replay||jsonb_build_object('replayed',true); end if;
  i:=0;
  while i<jsonb_array_length(v_ordered) loop
    v_item:=v_ordered->i; v_work:=null; v_task:=null; v_customer:=null;
    select * into vessel from proguard_private.nautical_vessels where id=proguard_private.garage_care_uuid(v_item->>'id') for update;
    if not found or not proguard_private.nautical_can_vessel(vessel.department_id,vessel.department_ids) then
      raise exception 'Access denied' using errcode='42501';
    end if;
    v_dept:=proguard_private.garage_care_uuid(v_item->>'department_id');
    if vessel.department_id is distinct from v_dept then raise exception 'Department mismatch' using errcode='23514'; end if;
    if v_assignee is not null and not proguard_private.garage_care_eligible(v_assignee,vessel.department_id) then
      raise exception 'Assignee ineligible' using errcode='42501';
    end if;
    v_status:=case when v_assignee is null then 'scheduled' else 'assigned' end;
    if v_kind='work' then
      select c.id into v_customer from public.customers c where c.id=vessel.owner_id and c.department_id=vessel.department_id and c.archived_at is null;
      v_work:=proguard_private.create_work_order(vessel.department_id,v_customer,null,left(v_title||' · '||vessel.name,160),v_note,v_priority,v_due,proguard_private.garage_care_child_key(actor,p_key,'work:'||vessel.id::text));
    elsif v_kind='fuel' then
      insert into public.operational_tasks(department_id,title,description,due_at,created_by)
      values (vessel.department_id,left('Abastecer '||vessel.name,200),left('Solicitação de abastecimento registrada na garagem para '||vessel.name,4000),coalesce(v_due,v_when),actor)
      returning id into v_task;
      perform proguard_private.nautical_action('edit',jsonb_build_object('vessel_id',vessel.id,'version',vessel.version,'technical_profile',jsonb_build_object('fuel_request','Solicitado')),proguard_private.garage_care_child_key(actor,p_key,'fuel:'||vessel.id::text),'erp');
    end if;
    insert into proguard_private.garage_care_jobs(batch_id,vessel_id,department_id,kind,status,title,note,scheduled_for,due_at,assignee_id,priority,category,work_order_id,task_id,created_by)
    values (v_batch,vessel.id,vessel.department_id,v_kind,v_status,v_title,v_note,v_when,v_due,v_assignee,v_priority,v_category,v_work,v_task,actor)
    returning id,version into v_job,v_version;
    insert into proguard_private.garage_care_events(job_id,vessel_id,department_id,event,note,actor_id) values (v_job,vessel.id,vessel.department_id,'scheduled',v_note,actor);
    if v_assignee is not null then
      insert into proguard_private.garage_care_events(job_id,vessel_id,department_id,event,note,actor_id,assignee_id) values (v_job,vessel.id,vessel.department_id,'assigned','',actor,v_assignee);
    end if;
    v_rows:=v_rows||jsonb_build_array(jsonb_build_object('id',v_job,'vessel_id',vessel.id,'status',v_status,'version',v_version,'work_order_id',v_work,'task_id',v_task));
    i:=i+1;
  end loop;
  return proguard_private.garage_care_finish(p_key,v_fingerprint,jsonb_build_object('batch_id',v_batch,'count',jsonb_array_length(v_rows),'kind',v_kind,'jobs',v_rows));
end $$;

create function proguard_private.garage_care_assign(p_key uuid, p_data jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=auth.uid(); v_jobs jsonb; v_ordered jsonb; v_item jsonb; v_assignee uuid; v_fingerprint text; v_replay jsonb;
  job proguard_private.garage_care_jobs%rowtype; vessel proguard_private.nautical_vessels%rowtype;
  v_rows jsonb:='[]'::jsonb; v_status text; v_version bigint; i integer; v_ids uuid[];
begin
  if actor is null or not proguard_private.nautical_staff() then raise exception 'Access denied' using errcode='42501'; end if;
  if p_key is null or jsonb_typeof(p_data) is distinct from 'object' or octet_length(p_data::text)>24000 then raise exception 'Invalid care request' using errcode='22023'; end if;
  if exists(select 1 from jsonb_object_keys(p_data) as object_key where object_key not in ('assignee_id','jobs')) then raise exception 'Invalid care request' using errcode='22023'; end if;
  v_assignee:=proguard_private.garage_care_uuid(p_data->>'assignee_id');
  v_jobs:=p_data->'jobs';
  if jsonb_typeof(v_jobs) is distinct from 'array' or jsonb_array_length(v_jobs)<1 then raise exception 'Invalid care request' using errcode='22023'; end if;
  if jsonb_array_length(v_jobs)>20 then raise exception 'Batch limit' using errcode='22023'; end if;
  if exists(
    select 1 from jsonb_array_elements(v_jobs) as job_row(job_item)
    where jsonb_typeof(job_item) is distinct from 'object'
      or exists(select 1 from jsonb_object_keys(job_item) as object_key where object_key not in ('id','version'))
      or coalesce(job_item->>'id','') !~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
      or jsonb_typeof(job_item->'version') is distinct from 'number' or coalesce(job_item->>'version','') !~ '^[0-9]+$' or (job_item->>'version')::bigint<1
  ) then raise exception 'Invalid care request' using errcode='22023'; end if;
  if exists(select 1 from jsonb_array_elements(v_jobs) as job_row(job_item) group by lower(job_item->>'id') having count(*)>1) then
    raise exception 'Invalid care request' using errcode='22023';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('id',lower(job_item->>'id'),'version',(job_item->>'version')::bigint) order by lower(job_item->>'id')),'[]'::jsonb)
    into v_ordered from jsonb_array_elements(v_jobs) as job_row(job_item);
  v_fingerprint:=encode(sha256(convert_to(jsonb_build_array('assign',v_assignee,v_ordered)::text,'UTF8')),'hex');
  v_replay:=proguard_private.garage_care_begin(p_key,v_fingerprint);
  if v_replay is not null then return v_replay||jsonb_build_object('replayed',true); end if;
  select coalesce(array_agg(proguard_private.garage_care_uuid(job_item->>'id') order by proguard_private.garage_care_uuid(job_item->>'id')),'{}'::uuid[])
    into v_ids from jsonb_array_elements(v_ordered) as job_row(job_item);
  i:=0;
  while i<cardinality(v_ids) loop
    select * into job from proguard_private.garage_care_jobs where id=v_ids[i+1] for update;
    if not found then raise exception 'Access denied' using errcode='42501'; end if;
    i:=i+1;
  end loop;
  i:=0;
  while i<jsonb_array_length(v_ordered) loop
    v_item:=v_ordered->i;
    select * into job from proguard_private.garage_care_jobs where id=proguard_private.garage_care_uuid(v_item->>'id') for update;
    if job.version is distinct from (v_item->>'version')::bigint then raise exception 'Version conflict' using errcode='23514'; end if;
    if job.status not in ('scheduled','assigned','in_progress') then raise exception 'Invalid transition' using errcode='23514'; end if;
    select * into vessel from proguard_private.nautical_vessels where id=job.vessel_id for update;
    if not found or not proguard_private.nautical_can_vessel(vessel.department_id,vessel.department_ids) then raise exception 'Access denied' using errcode='42501'; end if;
    if not proguard_private.garage_care_eligible(v_assignee,vessel.department_id) then raise exception 'Assignee ineligible' using errcode='42501'; end if;
    v_status:=case when job.status='scheduled' then 'assigned' else job.status end;
    update proguard_private.garage_care_jobs set assignee_id=v_assignee,status=v_status,version=version+1,updated_at=clock_timestamp() where id=job.id returning version into v_version;
    insert into proguard_private.garage_care_events(job_id,vessel_id,department_id,event,note,actor_id,assignee_id) values (job.id,job.vessel_id,job.department_id,'assigned','',actor,v_assignee);
    v_rows:=v_rows||jsonb_build_array(jsonb_build_object('id',job.id,'vessel_id',job.vessel_id,'status',v_status,'version',v_version));
    i:=i+1;
  end loop;
  return proguard_private.garage_care_finish(p_key,v_fingerprint,jsonb_build_object('count',jsonb_array_length(v_rows),'jobs',v_rows));
end $$;

create function proguard_private.garage_care_transition(p_key uuid, p_data jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=auth.uid(); v_event text; v_note text; v_confirmed boolean; v_jobs jsonb; v_ordered jsonb; v_item jsonb;
  v_fingerprint text; v_replay jsonb; job proguard_private.garage_care_jobs%rowtype; vessel proguard_private.nautical_vessels%rowtype;
  work_order public.service_work_orders%rowtype; v_rows jsonb:='[]'::jsonb; v_effect text; v_version bigint; v_status text;
  i integer; v_ids uuid[]; v_vessels uuid[]; v_engine boolean;
begin
  if actor is null or not proguard_private.nautical_staff() then raise exception 'Access denied' using errcode='42501'; end if;
  if p_key is null or jsonb_typeof(p_data) is distinct from 'object' or octet_length(p_data::text)>24000 then raise exception 'Invalid care request' using errcode='22023'; end if;
  if exists(select 1 from jsonb_object_keys(p_data) as object_key where object_key not in ('event','note','confirmed','jobs')) then raise exception 'Invalid care request' using errcode='22023'; end if;
  v_event:=p_data->>'event';
  if v_event not in ('start','complete','cancel') then raise exception 'Invalid transition' using errcode='23514'; end if;
  if p_data ? 'confirmed' and jsonb_typeof(p_data->'confirmed') is distinct from 'boolean' then raise exception 'Invalid care request' using errcode='22023'; end if;
  v_confirmed:=coalesce((p_data->>'confirmed')::boolean,false);
  v_note:=proguard_private.garage_care_clean(p_data->>'note',0,1000,true);
  v_jobs:=p_data->'jobs';
  if jsonb_typeof(v_jobs) is distinct from 'array' or jsonb_array_length(v_jobs)<1 then raise exception 'Invalid care request' using errcode='22023'; end if;
  if jsonb_array_length(v_jobs)>20 then raise exception 'Batch limit' using errcode='22023'; end if;
  if exists(
    select 1 from jsonb_array_elements(v_jobs) as job_row(job_item)
    where jsonb_typeof(job_item) is distinct from 'object'
      or exists(select 1 from jsonb_object_keys(job_item) as object_key where object_key not in ('id','version','vessel_version'))
      or coalesce(job_item->>'id','') !~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
      or jsonb_typeof(job_item->'version') is distinct from 'number' or coalesce(job_item->>'version','') !~ '^[0-9]+$' or (job_item->>'version')::bigint<1
      or jsonb_typeof(job_item->'vessel_version') is distinct from 'number' or coalesce(job_item->>'vessel_version','') !~ '^[0-9]+$' or (job_item->>'vessel_version')::bigint<1
  ) then raise exception 'Invalid care request' using errcode='22023'; end if;
  if exists(select 1 from jsonb_array_elements(v_jobs) as job_row(job_item) group by lower(job_item->>'id') having count(*)>1) then
    raise exception 'Invalid care request' using errcode='22023';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('id',lower(job_item->>'id'),'version',(job_item->>'version')::bigint,'vessel_version',(job_item->>'vessel_version')::bigint) order by lower(job_item->>'id')),'[]'::jsonb)
    into v_ordered from jsonb_array_elements(v_jobs) as job_row(job_item);
  v_fingerprint:=encode(sha256(convert_to(jsonb_build_array('transition',v_event,v_note,v_confirmed,v_ordered)::text,'UTF8')),'hex');
  v_replay:=proguard_private.garage_care_begin(p_key,v_fingerprint);
  if v_replay is not null then return v_replay||jsonb_build_object('replayed',true); end if;
  select coalesce(array_agg((job_item->>'id')::uuid order by (job_item->>'id')::uuid),'{}'::uuid[]) into v_ids from jsonb_array_elements(v_ordered) as job_row(job_item);
  i:=0;
  while i<cardinality(v_ids) loop
    select * into job from proguard_private.garage_care_jobs where id=v_ids[i+1] for update;
    if not found then raise exception 'Access denied' using errcode='42501'; end if;
    if v_event='start' and job.status not in ('scheduled','assigned') then raise exception 'Invalid transition' using errcode='23514'; end if;
    if v_event in ('complete','cancel') and job.status not in ('scheduled','assigned','in_progress') then raise exception 'Invalid transition' using errcode='23514'; end if;
    if job.kind='work' and v_event='cancel' and not public.can_manage_catalog(job.department_id) then raise exception 'Catalog access denied' using errcode='42501'; end if;
    i:=i+1;
  end loop;
  select coalesce(array_agg(distinct vessel_id order by vessel_id),'{}'::uuid[]) into v_vessels from proguard_private.garage_care_jobs where id=any(v_ids);
  i:=0;
  while i<cardinality(v_vessels) loop
    select * into vessel from proguard_private.nautical_vessels where id=v_vessels[i+1] for update;
    if not found then raise exception 'Access denied' using errcode='42501'; end if;
    i:=i+1;
  end loop;
  if exists(
    select 1 from proguard_private.garage_care_jobs j
    join jsonb_array_elements(v_ordered) as job_row(job_item) on (job_item->>'id')::uuid=j.id
    group by j.vessel_id having count(distinct (job_item->>'vessel_version')::bigint)>1
  ) then raise exception 'Version conflict' using errcode='23514'; end if;
  i:=0;
  while i<jsonb_array_length(v_ordered) loop
    v_item:=v_ordered->i;
    select * into job from proguard_private.garage_care_jobs where id=(v_item->>'id')::uuid;
    select * into vessel from proguard_private.nautical_vessels where id=job.vessel_id;
    if not proguard_private.nautical_can_vessel(vessel.department_id,vessel.department_ids) then raise exception 'Access denied' using errcode='42501'; end if;
    if job.version is distinct from (v_item->>'version')::bigint or vessel.version is distinct from (v_item->>'vessel_version')::bigint then
      raise exception 'Version conflict' using errcode='23514';
    end if;
    i:=i+1;
  end loop;
  if v_event in ('complete','cancel') and exists(
    select 1 from proguard_private.garage_care_jobs j
    where j.id=any(v_ids) and ((j.kind='engine' and v_event='complete') or (j.kind='fuel' and v_event in ('complete','cancel')))
    group by j.vessel_id having count(*)>1
  ) then raise exception 'One nautical change per vessel' using errcode='23514'; end if;
  select exists(select 1 from proguard_private.garage_care_jobs j where j.id=any(v_ids) and j.kind='engine') into v_engine;
  if v_event='complete' and v_engine then
    if v_confirmed is distinct from true then raise exception 'Engine test confirmation required' using errcode='23514'; end if;
    if char_length(v_note)<3 or char_length(v_note)>500 then raise exception 'Evidence required' using errcode='22023'; end if;
  elsif v_event in ('complete','cancel') and char_length(v_note)<2 then
    raise exception 'Invalid care request' using errcode='22023';
  end if;
  v_effect:=case when char_length(v_note)>=2 then v_note when v_event='start' then 'Início registrado na garagem.' else v_note end;
  i:=0;
  while i<jsonb_array_length(v_ordered) loop
    v_item:=v_ordered->i;
    select * into job from proguard_private.garage_care_jobs where id=(v_item->>'id')::uuid for update;
    select * into vessel from proguard_private.nautical_vessels where id=job.vessel_id for update;
    if job.kind='work' then
      select * into work_order from public.service_work_orders where id=job.work_order_id for update;
      if not found then raise exception 'Invalid transition' using errcode='23514'; end if;
      if v_event='start' then
        if work_order.status='open' then perform proguard_private.advance_work_order(work_order.id,work_order.version,'started',v_effect);
        elsif work_order.status<>'in_progress' then raise exception 'Invalid transition' using errcode='23514'; end if;
      elsif v_event='complete' then
        if work_order.status='open' then
          perform proguard_private.advance_work_order(work_order.id,work_order.version,'started',v_effect);
          select version,status into work_order.version,work_order.status from public.service_work_orders where id=work_order.id;
        end if;
        if work_order.status<>'in_progress' then raise exception 'Invalid transition' using errcode='23514'; end if;
        perform proguard_private.advance_work_order(work_order.id,work_order.version,'completed',v_effect);
      elsif work_order.status in ('open','in_progress') then
        perform proguard_private.advance_work_order(work_order.id,work_order.version,'cancelled',v_effect);
      elsif work_order.status<>'cancelled' then raise exception 'Invalid transition' using errcode='23514'; end if;
    end if;
    if job.kind='fuel' and v_event in ('complete','cancel') and vessel.technical_profile->>'fuel_request'='Solicitado' then
      perform proguard_private.nautical_action('edit',jsonb_build_object('vessel_id',vessel.id,'version',vessel.version,'technical_profile',jsonb_build_object('fuel_request','Não')),proguard_private.garage_care_child_key(actor,p_key,'fuel-clear:'||job.id::text),'erp');
    end if;
    if job.kind='engine' and v_event='complete' then
      perform proguard_private.nautical_action('engine_turn',jsonb_build_object('vessel_id',vessel.id,'version',vessel.version,'evidence',v_note,'confirmed',true),proguard_private.garage_care_child_key(actor,p_key,'engine:'||job.id::text),'erp');
    end if;
    if job.task_id is not null then
      update public.operational_tasks set status=case v_event when 'start' then 'in_progress' when 'complete' then 'done' else 'cancelled' end
      where id=job.task_id and status in ('open','in_progress');
    end if;
    v_status:=case v_event when 'start' then 'in_progress' when 'complete' then 'completed' else 'cancelled' end;
    update proguard_private.garage_care_jobs
      set status=v_status,version=version+1,updated_at=clock_timestamp(),completed_at=case when v_event='complete' then clock_timestamp() else completed_at end
      where id=job.id returning version into v_version;
    insert into proguard_private.garage_care_events(job_id,vessel_id,department_id,event,note,actor_id,assignee_id)
    values (job.id,job.vessel_id,job.department_id,case v_event when 'start' then 'started' when 'complete' then 'completed' else 'cancelled' end,v_effect,actor,job.assignee_id);
    v_rows:=v_rows||jsonb_build_array(jsonb_build_object('id',job.id,'vessel_id',job.vessel_id,'status',v_status,'version',v_version));
    i:=i+1;
  end loop;
  return proguard_private.garage_care_finish(p_key,v_fingerprint,jsonb_build_object('count',jsonb_array_length(v_rows),'jobs',v_rows));
end $$;

create function proguard_private.garage_inspection_save(p_key uuid, p_vessel uuid, p_category text, p_observation text, p_mime text, p_base64 text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=auth.uid(); vessel proguard_private.nautical_vessels%rowtype; v_observation text; v_bytes bytea;
  v_fingerprint text; v_replay jsonb; v_id uuid; v_at timestamptz;
begin
  if actor is null or not proguard_private.nautical_staff() then raise exception 'Access denied' using errcode='42501'; end if;
  if p_key is null or p_vessel is null or p_category not in ('intake','pre_departure','return','maintenance','washing','damage') or p_mime not in ('image/jpeg','image/png') then
    raise exception 'Invalid care request' using errcode='22023';
  end if;
  if p_base64 is null or char_length(p_base64)<16 or char_length(p_base64)>480000 or p_base64 ~ '[[:space:]]' then
    raise exception 'Inspection photo rejected' using errcode='22023';
  end if;
  v_observation:=proguard_private.garage_care_clean(p_observation,0,500,true);
  select * into vessel from proguard_private.nautical_vessels where id=p_vessel;
  if not found or not proguard_private.nautical_can_vessel(vessel.department_id,vessel.department_ids) then raise exception 'Access denied' using errcode='42501'; end if;
  begin
    v_bytes:=decode(p_base64,'base64');
  exception when invalid_text_representation then raise exception 'Inspection photo rejected' using errcode='22023'; end;
  if octet_length(v_bytes)<16 or octet_length(v_bytes)>350000 then raise exception 'Inspection photo rejected' using errcode='22023'; end if;
  if p_mime='image/jpeg' and substring(v_bytes from 1 for 3)<>'\xffd8ff'::bytea then raise exception 'Inspection photo rejected' using errcode='22023'; end if;
  if p_mime='image/png' and substring(v_bytes from 1 for 8)<>'\x89504e470d0a1a0a'::bytea then raise exception 'Inspection photo rejected' using errcode='22023'; end if;
  v_fingerprint:=encode(sha256(convert_to(jsonb_build_array('inspect',p_vessel,p_category,v_observation,p_mime,encode(sha256(v_bytes),'hex'))::text,'UTF8')),'hex');
  v_replay:=proguard_private.garage_care_begin(p_key,v_fingerprint);
  if v_replay is not null then return v_replay||jsonb_build_object('replayed',true); end if;
  insert into proguard_private.garage_inspections(vessel_id,department_id,category,observation,author_id,request_key)
  values (vessel.id,vessel.department_id,p_category,v_observation,actor,p_key) returning id,recorded_at into v_id,v_at;
  insert into proguard_private.garage_inspection_photos(inspection_id,mime,bytes) values (v_id,p_mime,v_bytes);
  return proguard_private.garage_care_finish(p_key,v_fingerprint,jsonb_build_object('id',v_id,'vessel_id',vessel.id,'category',p_category,'recorded_at',v_at));
end $$;

create function proguard_private.garage_inspection_read(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare v_mime text; v_bytes bytea;
begin
  if auth.uid() is null or not proguard_private.nautical_staff() or p_id is null then raise exception 'Access denied' using errcode='42501'; end if;
  select photo.mime,photo.bytes into v_mime,v_bytes
  from proguard_private.garage_inspection_photos photo
  join proguard_private.garage_inspections inspection on inspection.id=photo.inspection_id
  join proguard_private.nautical_vessels vessel on vessel.id=inspection.vessel_id
  where photo.inspection_id=p_id and proguard_private.nautical_can_vessel(vessel.department_id,vessel.department_ids);
  if not found or v_mime not in ('image/jpeg','image/png') or octet_length(v_bytes)>350000 or octet_length(v_bytes)<16 then
    raise exception 'Access denied' using errcode='42501';
  end if;
  return jsonb_build_object('mime',v_mime,'base64',encode(v_bytes,'base64'));
end $$;

create function proguard_private.garage_care_read(p_vessels uuid[]) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare
  actor uuid:=auth.uid(); v_requested integer; v_ids uuid[]; v_depts uuid[]; v_open integer;
  v_vessels jsonb; v_jobs jsonb; v_events jsonb; v_inspections jsonb; v_staff jsonb; v_chosen uuid[];
begin
  if actor is null or not proguard_private.nautical_staff() then raise exception 'Access denied' using errcode='42501'; end if;
  if p_vessels is null or cardinality(p_vessels)<1 then raise exception 'Invalid care request' using errcode='22023'; end if;
  if cardinality(p_vessels)>20 then raise exception 'Batch limit' using errcode='22023'; end if;
  select count(distinct vessel)::integer into v_requested from unnest(p_vessels) as vessel;
  select coalesce(array_agg(v.id order by v.name,v.id),'{}'::uuid[]) into v_ids
  from proguard_private.nautical_vessels v
  where v.id=any(p_vessels) and proguard_private.nautical_can_vessel(v.department_id,v.department_ids);
  select coalesce(jsonb_agg(jsonb_build_object('id',v.id,'name',v.name,'department_id',v.department_id,'version',v.version) order by v.name,v.id),'[]'::jsonb)
    into v_vessels from proguard_private.nautical_vessels v where v.id=any(v_ids);
  select count(*)::integer into v_open from proguard_private.garage_care_jobs where vessel_id=any(v_ids) and status in ('scheduled','assigned','in_progress');
  select coalesce(array_agg(id),'{}'::uuid[]) into v_chosen from (
    (select id from proguard_private.garage_care_jobs where vessel_id=any(v_ids) and status in ('scheduled','assigned','in_progress') order by scheduled_for,id limit 200)
    union all
    (select id from proguard_private.garage_care_jobs where vessel_id=any(v_ids) and status in ('completed','cancelled') order by coalesce(completed_at,updated_at) desc limit 30)
  ) chosen;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',j.id,'vessel_id',j.vessel_id,'vessel_name',v.name,'department_id',j.department_id,'kind',j.kind,'status',j.status,
    'title',j.title,'note',j.note,'scheduled_for',j.scheduled_for,'due_at',j.due_at,'assignee_id',j.assignee_id,'priority',j.priority,
    'version',j.version,'category',j.category,'work_order_id',j.work_order_id,'task_id',j.task_id
  ) order by j.scheduled_for,v.name,j.id),'[]'::jsonb) into v_jobs
  from proguard_private.garage_care_jobs j join proguard_private.nautical_vessels v on v.id=j.vessel_id where j.id=any(v_chosen);
  select coalesce(jsonb_agg(jsonb_build_object('id',e.id,'job_id',e.job_id,'vessel_id',e.vessel_id,'event',e.event,'note',e.note,'actor_id',e.actor_id,'assignee_id',e.assignee_id,'created_at',e.created_at) order by e.created_at desc),'[]'::jsonb)
    into v_events from (select * from proguard_private.garage_care_events where job_id=any(v_chosen) order by created_at desc limit 50) e;
  select coalesce(jsonb_agg(jsonb_build_object('id',i.id,'vessel_id',i.vessel_id,'category',i.category,'observation',i.observation,'author_id',i.author_id,'recorded_at',i.recorded_at) order by i.recorded_at desc),'[]'::jsonb)
    into v_inspections from (select id,vessel_id,category,observation,author_id,recorded_at from proguard_private.garage_inspections where vessel_id=any(v_ids) order by recorded_at desc limit 40) i;
  if cardinality(v_ids)=0 then v_staff:='[]'::jsonb;
  else
    select coalesce(array_agg(distinct department_id),'{}'::uuid[]) into v_depts from proguard_private.nautical_vessels where id=any(v_ids);
    select coalesce(jsonb_agg(jsonb_build_object('id',people.id,'role',people.role,'department_id',people.department_id,'label',people.label) order by people.label,people.id),'[]'::jsonb) into v_staff
    from (
      select m.user_id as id,m.role,m.department_id,u.email as label
      from public.memberships m join auth.users u on u.id=m.user_id
      where m.active and m.role in ('admin','manager','operator') and u.deleted_at is null and u.email_confirmed_at is not null and u.email is not null
        and (m.role='admin' or m.department_id=any(v_depts))
      order by u.email,m.user_id limit 100
    ) people;
  end if;
  return jsonb_build_object('self',actor,'requested',v_requested,'authorized',cardinality(v_ids),'jobs_truncated',v_open>200,'vessels',v_vessels,'jobs',v_jobs,'events',v_events,'inspections',v_inspections,'staff',v_staff);
end $$;

create function proguard_private.garage_care_checklist(p_vessels uuid[]) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=auth.uid(); v_requested integer; v_ids uuid[]; v_items jsonb;
begin
  if actor is null or not proguard_private.nautical_staff() then raise exception 'Access denied' using errcode='42501'; end if;
  if p_vessels is null or cardinality(p_vessels)<1 then raise exception 'Invalid care request' using errcode='22023'; end if;
  if cardinality(p_vessels)>20 then raise exception 'Batch limit' using errcode='22023'; end if;
  select count(distinct vessel)::integer into v_requested from unnest(p_vessels) as vessel;
  select coalesce(array_agg(v.id),'{}'::uuid[]) into v_ids from proguard_private.nautical_vessels v
  where v.id=any(p_vessels) and proguard_private.nautical_can_vessel(v.department_id,v.department_ids);
  select coalesce(jsonb_agg(jsonb_build_object(
    'vessel_id',j.vessel_id,'vessel_name',v.name,'kind',j.kind,'title',j.title,'status',j.status,'scheduled_for',j.scheduled_for,
    'due_at',j.due_at,'assignee_id',j.assignee_id,'assignee_email',u.email,'priority',j.priority,'note',j.note,
    'overdue',j.due_at is not null and j.due_at<now()
  ) order by j.scheduled_for,v.name,j.id),'[]'::jsonb) into v_items
  from proguard_private.garage_care_jobs j
  join proguard_private.nautical_vessels v on v.id=j.vessel_id
  left join auth.users u on u.id=j.assignee_id and u.deleted_at is null
  where j.vessel_id=any(v_ids) and j.status in ('scheduled','assigned','in_progress');
  return jsonb_build_object('generated_at',now(),'requested',v_requested,'authorized',cardinality(v_ids),'items',v_items);
end $$;

create function proguard_private.garage_care_summary() returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare v_result jsonb;
begin
  if auth.uid() is null or not proguard_private.nautical_staff() then raise exception 'Access denied' using errcode='42501'; end if;
  select coalesce(jsonb_object_agg(row.vessel_id::text,jsonb_build_object('pending',row.pending,'maintenance',row.maintenance,'overdue',row.overdue)),'{}'::jsonb) into v_result
  from (
    select j.vessel_id,
      cast(count(*) filter (where j.kind<>'maintenance' and (j.due_at is null or j.due_at>=now())) as int) as pending,
      cast(count(*) filter (where j.kind='maintenance') as int) as maintenance,
      cast(count(*) filter (where j.due_at is not null and j.due_at<now()) as int) as overdue
    from proguard_private.garage_care_jobs j
    join proguard_private.nautical_vessels v on v.id=j.vessel_id
    where j.status in ('scheduled','assigned','in_progress') and proguard_private.nautical_can_vessel(v.department_id,v.department_ids)
    group by j.vessel_id
  ) row;
  return v_result;
end $$;

revoke all on function proguard_private.garage_care_child_key(uuid,uuid,text),proguard_private.garage_care_uuid(text),proguard_private.garage_care_clean(text,integer,integer,boolean),proguard_private.garage_care_eligible(uuid,uuid),proguard_private.garage_care_begin(uuid,text),proguard_private.garage_care_finish(uuid,text,jsonb),proguard_private.garage_care_schedule(uuid,jsonb),proguard_private.garage_care_assign(uuid,jsonb),proguard_private.garage_care_transition(uuid,jsonb),proguard_private.garage_inspection_save(uuid,uuid,text,text,text,text),proguard_private.garage_inspection_read(uuid),proguard_private.garage_care_read(uuid[]),proguard_private.garage_care_checklist(uuid[]),proguard_private.garage_care_summary() from public,anon,authenticated,service_role;

create function public.garage_care_summary() returns jsonb language sql stable security invoker set search_path='' as $$ select proguard_private.garage_care_summary() $$;
create function public.garage_care_read(p_vessels uuid[]) returns jsonb language sql stable security invoker set search_path='' as $$ select proguard_private.garage_care_read(p_vessels) $$;
create function public.garage_care_schedule(p_key uuid, p_data jsonb) returns jsonb language sql security invoker set search_path='' as $$ select proguard_private.garage_care_schedule(p_key,p_data) $$;
create function public.garage_care_assign(p_key uuid, p_data jsonb) returns jsonb language sql security invoker set search_path='' as $$ select proguard_private.garage_care_assign(p_key,p_data) $$;
create function public.garage_care_transition(p_key uuid, p_data jsonb) returns jsonb language sql security invoker set search_path='' as $$ select proguard_private.garage_care_transition(p_key,p_data) $$;
create function public.garage_inspection_save(p_key uuid, p_vessel uuid, p_category text, p_observation text, p_mime text, p_base64 text) returns jsonb language sql security invoker set search_path='' as $$ select proguard_private.garage_inspection_save(p_key,p_vessel,p_category,p_observation,p_mime,p_base64) $$;
create function public.garage_inspection_read(p_id uuid) returns jsonb language sql stable security invoker set search_path='' as $$ select proguard_private.garage_inspection_read(p_id) $$;
create function public.garage_care_checklist(p_vessels uuid[]) returns jsonb language sql stable security invoker set search_path='' as $$ select proguard_private.garage_care_checklist(p_vessels) $$;

revoke all on function public.garage_care_summary(),public.garage_care_read(uuid[]),public.garage_care_schedule(uuid,jsonb),public.garage_care_assign(uuid,jsonb),public.garage_care_transition(uuid,jsonb),public.garage_inspection_save(uuid,uuid,text,text,text,text),public.garage_inspection_read(uuid),public.garage_care_checklist(uuid[]) from public,anon,authenticated,service_role;
grant execute on function public.garage_care_summary(),public.garage_care_read(uuid[]),public.garage_care_schedule(uuid,jsonb),public.garage_care_assign(uuid,jsonb),public.garage_care_transition(uuid,jsonb),public.garage_inspection_save(uuid,uuid,text,text,text,text),public.garage_inspection_read(uuid),public.garage_care_checklist(uuid[]) to authenticated;
grant execute on function proguard_private.garage_care_summary(),proguard_private.garage_care_read(uuid[]),proguard_private.garage_care_schedule(uuid,jsonb),proguard_private.garage_care_assign(uuid,jsonb),proguard_private.garage_care_transition(uuid,jsonb),proguard_private.garage_inspection_save(uuid,uuid,text,text,text,text),proguard_private.garage_inspection_read(uuid),proguard_private.garage_care_checklist(uuid[]) to authenticated;

comment on function public.garage_care_summary() is 'JSON object keyed by vessel uuid. Values are pending, maintenance and overdue counts for open jobs the caller can access. A missing key means zeros.';
