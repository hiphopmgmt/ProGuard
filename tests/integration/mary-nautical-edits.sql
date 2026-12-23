begin;
set local search_path=proguard_private,public;
set local request.jwt.claims='{}';
do $$
declare actor uuid:=gen_random_uuid(); dept uuid; customer uuid; boat uuid; revision bigint;
 payload jsonb; patch jsonb; receipt jsonb; token uuid:=gen_random_uuid();
begin
 select id into strict dept from departments where name='Marina';
 insert into auth.users(id) values(actor);
 insert into memberships(user_id,role) values(actor,'admin');
 insert into customers(name,department_id) values('Synthetic Owner',dept) returning id into customer;
 insert into nautical_vessels(department_id,department_ids,owner_id,name,registration,fuel_percent)
 values(dept,array[dept],customer,'Teste','TEST1002',30) returning id,version into boat,revision;
 payload:=jsonb_build_object('vessel_id',boat,'version',revision);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated','aal','aal1')::text,true);
 begin
  perform public.nautical_action('edit',payload||'{"fuel_percent":40}',token,'mary');
  raise exception 'Missing MFA';
 exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated','aal','aal2')::text,true);
 foreach patch in array array['{}'::jsonb,jsonb_build_object('owner_id',customer),jsonb_build_object('department_ids',array[dept]),
  '{"fuel_percent":40,"name":"Teste B"}','{"technical_profile":{"manufacturer":"A","model":"B"}}','{"fuel_percent":"40"}','{"notes":{"name":"bad"}}'] loop
  begin
   perform public.nautical_action('edit',payload||patch,token,'mary');
   raise exception 'Unexpected patch accepted %',patch;
  exception when invalid_parameter_value then null; end;
 end loop;
 assert not exists(select from nautical_receipts where actor_id=actor);
 receipt:=public.nautical_action('edit',payload||'{"fuel_percent":40}',token,'mary');
 assert receipt=public.nautical_action('edit',payload||'{"fuel_percent":40}',token,'mary');
 assert exists(select from nautical_vessels where id=boat and version=revision+1 and fuel_percent=40);
 assert (select count(*) from nautical_events where vessel_id=boat and source='mary')=1;
 begin
  perform public.nautical_action('edit',payload||'{"fuel_percent":50}',gen_random_uuid(),'mary');
  raise exception 'Stale version accepted';
 exception when check_violation then null; end;
 payload:=jsonb_build_object('vessel_id',boat,'version',revision+1,'technical_profile',jsonb_build_object('manufacturer','Synthetic'));
 perform public.nautical_action('edit',payload,gen_random_uuid(),'mary');
 assert exists(select from nautical_vessels where id=boat and technical_profile->>'manufacturer'='Synthetic');
end $$;
rollback;
