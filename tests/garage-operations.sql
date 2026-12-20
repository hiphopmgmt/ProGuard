-- Run with psql -v ON_ERROR_STOP=1 on an isolated, migrated Supabase test database.
-- The transaction never commits fixtures or modifies any real berth.
begin;
insert into auth.users(id,email,email_confirmed_at) values
 ('00000000-0011-4000-8000-000000000001','garage-admin@example.invalid',now()),
 ('00000000-0011-4000-8000-000000000002','garage-operator@example.invalid',now());
insert into public.memberships(user_id,role) values ('00000000-0011-4000-8000-000000000001','admin');
insert into public.memberships(user_id,role,department_id)
 select '00000000-0011-4000-8000-000000000002','operator',id from public.departments where name='Garagem Náutica';
insert into public.customers(id,department_id,name)
 select '00000000-0011-4000-8000-000000000003',id,'Test owner' from public.departments where name='Garagem Náutica'
 union all select '00000000-0011-4000-8000-000000000004'::uuid,id,'Other owner' from public.departments where name='Marina';
insert into proguard_private.nautical_vessels(id,department_id,department_ids,name,owner_id,registration,technical_profile)
 select id,department_id,array[department_id],name,id,'QA-'||right(id::text,3),
   jsonb_build_object('vessel_type',case when name='Test owner' then 'Moto aquática' else 'Lancha' end,
     'hull_color','Verde','length_m','3.2','manufacturer','Yamaha')
 from public.customers where id in ('00000000-0011-4000-8000-000000000003','00000000-0011-4000-8000-000000000004');
insert into proguard_private.nautical_slips(code,block_code) values ('A995','A'),('B995','B'),('C995','C'),('C996','C');
insert into proguard_private.nautical_cycles(vessel_id,stage,planned_return,actual_departure)
 values ('00000000-0011-4000-8000-000000000003','navigating',now()-interval '1 minute',now()-interval '1 hour');

set local role authenticated;
set local request.jwt.claims='{"aal":"aal2","sub":"00000000-0011-4000-8000-000000000001"}';
do $$
declare
  jet uuid:='00000000-0011-4000-8000-000000000003';
  boat uuid:='00000000-0011-4000-8000-000000000004';
  k uuid:=gen_random_uuid();
  rev uuid:=(select revision from public.garage_revision);
  destination text;
begin
  foreach destination in array array['A995','B995'] loop
    begin
      perform public.nautical_slip_assign(boat,left(destination,1),destination);
      raise exception 'Non-jet accepted via the existing assignment RPC';
    exception when check_violation or invalid_parameter_value then null;
    end;
  end loop;
  perform public.garage_configure('C995','{"height_m":3}',gen_random_uuid());
  begin
    perform public.garage_move(boat,'C995',1,gen_random_uuid());
    raise exception 'Missing measurements accepted';
  exception when check_violation or invalid_parameter_value then null;
  end;
  perform public.garage_move(boat,'C996',1,gen_random_uuid());
  perform public.garage_move(jet,'A995',1,k);
  perform public.garage_move(jet,'A995',1,k);
  begin
    perform public.garage_move(jet,'B995',1,gen_random_uuid());
    raise exception 'Stale version accepted';
  exception when check_violation then null;
  end;
  begin
    perform public.garage_move(jet,'C996',2,gen_random_uuid());
    raise exception 'Accepted occupied berth';
  exception when unique_violation then null;
  end;
  begin
    perform public.nautical_action('edit', jsonb_build_object('vessel_id',jet,'version',2,
      'technical_profile',jsonb_build_object('vessel_type','Lancha')),gen_random_uuid(),'erp');
    raise exception 'Incompatible type accepted via vessel sheet';
  exception when invalid_parameter_value then
    if sqlerrm not like 'Incompatible berth:%' then raise; end if;
  end;
  begin
    perform public.nautical_action('edit', jsonb_build_object('vessel_id',boat,'version',2,
      'technical_profile',jsonb_build_object('berth_block','B','storage_slot','B994')),gen_random_uuid(),'erp');
    raise exception 'Boat placed via profile';
  exception when invalid_parameter_value then
    if sqlerrm not like 'Incompatible berth:%' then raise; end if;
  end;
  if exists(select 1 from jsonb_array_elements(public.garage_snapshot()->'slips') s where s->>'code'='B994') then
    raise exception 'Failed placement left orphan space';
  end if;
  perform public.nautical_action('edit', jsonb_build_object('vessel_id',jet,'version',2,
    'technical_profile',jsonb_build_object('berth_block','B','storage_slot','B994')),gen_random_uuid(),'erp');
  if not exists(select 1 from jsonb_array_elements(public.garage_snapshot()->'slips') s
    where s->>'code'='B994' and s->>'vessel_id'=jet::text) then raise exception 'Profile not synchronized'; end if;
  if rev is not distinct from (select revision from public.garage_revision) then
    raise exception 'Missing invalidation';
  end if;
  if pg_get_functiondef('proguard_private.garage_invalidate()'::regprocedure) not like '%where singleton%' then
    raise exception 'Garage invalidation updates every revision row';
  end if;
  if not exists(select 1 from jsonb_array_elements(public.garage_snapshot()->'schedule') e
    where e->>'vessel_id'=jet::text and (e->>'late')::boolean) then raise exception 'Late return missing'; end if;
  if (public.garage_detail(jet)->'technical_profile'->>'hull_color') is distinct from 'Verde' then
    raise exception 'Hull color missing';
  end if;
end $$;
do $$
declare
  jet uuid:='00000000-0011-4000-8000-000000000003';
  boat uuid:='00000000-0011-4000-8000-000000000004';
  actor uuid:=auth.uid();
  k uuid:=gen_random_uuid();
  job jsonb;
  payload jsonb;
  photo uuid;
  service text;
  step text;
  png text:='iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII=';
begin
  select jsonb_build_object('kind','washing','scheduled_for',now()+interval '1 hour','priority','normal',
    'note','QA','vessels',jsonb_agg(jsonb_build_object('id',v->>'vessel_id','department_id',v->>'department_id')))
    into payload from jsonb_array_elements(public.garage_snapshot()->'vessels') v
    where v->>'vessel_id' in (jet::text,boat::text);
  perform public.garage_care_schedule(k,payload);
  perform public.garage_care_schedule(k,payload);
  if jsonb_array_length(public.garage_care_checklist(array[jet,boat])->'items') is distinct from 2
    or public.garage_care_summary()->(jet::text)->>'pending' is distinct from '1' then
    raise exception 'Unexpected care counters or duplicate on retry';
  end if;
  select public.garage_care_read(array[jet])->'jobs'->0 into job;
  perform public.garage_care_assign(gen_random_uuid(),jsonb_build_object('assignee_id',actor,
    'jobs',jsonb_build_array(jsonb_build_object('id',job->>'id','version',job->'version'))));
  foreach k in array array[gen_random_uuid(),gen_random_uuid()] loop
    select public.garage_care_read(array[jet])->'jobs'->0 into job;
    perform public.garage_care_transition(k,jsonb_build_object('event',case when job->>'status'='assigned' then 'start' else 'complete' end,
      'note','Garage test','confirmed',true,'jobs',jsonb_build_array(jsonb_build_object('id',job->>'id',
      'version',job->'version','vessel_version',public.garage_detail(jet)->'version'))));
  end loop;
  if jsonb_array_length(public.garage_care_checklist(array[jet,boat])->'items') is distinct from 1 then
    raise exception 'Completion not reflected in open checklist';
  end if;
  k:=gen_random_uuid();
  photo:=(public.garage_inspection_save(k,boat,'intake','QA','image/png',png)->>'id')::uuid;
  perform public.garage_inspection_save(k,boat,'intake','QA','image/png',png);
  if public.garage_inspection_read(photo) is null
    or jsonb_array_length(public.garage_care_read(array[boat])->'inspections') is distinct from 1
    or position(png in public.garage_snapshot()::text)>0 then raise exception 'Inspection not isolated or replayed twice'; end if;
  perform set_config('test.photo',photo::text,true);
  perform set_config('test.batch',payload::text,true);
  foreach service in array array['work','fuel','engine'] loop
    select public.garage_care_schedule(gen_random_uuid(),jsonb_build_object('kind',service,
      'scheduled_for',now()+interval '5 minutes','priority','normal','note','QA service',
      'vessels',jsonb_build_array(jsonb_build_object('id',jet,'department_id',v->>'department_id'))))->'jobs'->0
      into job from jsonb_array_elements(public.garage_snapshot()->'vessels') v where v->>'vessel_id'=jet::text;
    foreach step in array array['start','complete'] loop
      payload:=jsonb_build_object('event',step,'confirmed',true,'note','QA evidence',
        'jobs',jsonb_build_array(jsonb_build_object('id',job->>'id','version',job->'version',
        'vessel_version',public.garage_detail(jet)->'version')));
      if service='engine' and step='complete' then
        begin
          perform public.garage_care_transition(gen_random_uuid(),payload||'{"confirmed":false}');
          raise exception 'Unconfirmed engine turn accepted';
        exception when check_violation then null;
        end;
      end if;
      job:=public.garage_care_transition(gen_random_uuid(),payload)->'jobs'->0;
    end loop;
    if job->>'status' is distinct from 'completed' then raise exception 'Service not completed: %',service; end if;
  end loop;
  if public.garage_detail(jet)->'technical_profile'->>'fuel_request' is distinct from 'Não'
    or not exists(select 1 from jsonb_array_elements(public.garage_snapshot()->'vessels') v
      where v->>'vessel_id'=jet::text and v->>'last_engine_turn' is not null) then
    raise exception 'Nautical status not synchronized';
  end if;
end $$;
set local request.jwt.claims='{"aal":"aal1","sub":"00000000-0011-4000-8000-000000000002"}';
do $$
declare
  boat uuid:='00000000-0011-4000-8000-000000000004';
  snapshot jsonb:=public.garage_snapshot();
begin
  if public.garage_detail(boat) is not null or position(boat::text in snapshot::text)>0
    or position('Other owner' in snapshot::text)>0 or position('finance_pending' in snapshot::text)>0 then
    raise exception 'Out-of-scope data in map';
  end if;
  if not exists(select 1 from jsonb_array_elements(snapshot->'slips') s
    where s->>'code'='C996' and (s->>'occupied')::boolean and s->>'vessel_id' is null) then
    raise exception 'Restricted space shown as free';
  end if;
  begin
    perform public.garage_configure('C995','{}',gen_random_uuid());
    raise exception 'Operator reconfigured a space';
  exception when insufficient_privilege then null;
  end;
  begin
    if public.garage_inspection_read(current_setting('test.photo')::uuid) is not null then
      raise exception 'Out-of-scope inspection';
    end if;
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.garage_care_schedule(gen_random_uuid(),current_setting('test.batch')::jsonb);
    raise exception 'Out-of-scope batch accepted';
  exception when insufficient_privilege then null;
  end;
  if public.garage_care_summary() ? boat::text or jsonb_array_length(public.garage_care_checklist(
    array['00000000-0011-4000-8000-000000000003'::uuid])->'items') is distinct from 0 then
    raise exception 'Batch produced a partial effect or exposed private jobs';
  end if;
end $$;
rollback;
