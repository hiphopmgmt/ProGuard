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
  if not exists(select 1 from jsonb_array_elements(public.garage_snapshot()->'schedule') e
    where e->>'vessel_id'=jet::text and (e->>'late')::boolean) then raise exception 'Late return missing'; end if;
  if (public.garage_detail(jet)->'technical_profile'->>'hull_color') is distinct from 'Verde' then
    raise exception 'Hull color missing';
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
end $$;
rollback;
