-- Run with psql -v ON_ERROR_STOP=1 on an isolated, migrated Supabase test database.
-- The transaction never commits fixtures or stores real photos.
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
  img text:=encode(decode('ffd8ff'||repeat('00',20),'hex'),'base64');
  paint jsonb:='{"hull":"#131313","panel":"#00bb33","seat":"#ea0aa1","hood":"#fffaaa"}';
  row_data jsonb;
begin
  perform public.nautical_photo_put(jet,'image/jpeg',img,1,paint);
  select value into row_data from jsonb_array_elements(public.garage_snapshot()->'vessels') where value->>'vessel_id'=jet::text;
  if row_data->'jet_paint' is distinct from paint or row_data->>'photo_revision' is null or
     row_data->>'hull_color' is distinct from 'Verde' or row_data?'bytes' then raise exception 'invalid garage paint';end if;
  begin
    perform public.nautical_photo_put(jet,'image/jpeg',img,1,paint);
    raise exception 'stale version accepted';
  exception when invalid_parameter_value then null;end;
  begin
    perform public.nautical_photo_put(jet,'image/jpeg',img,null,paint);
    raise exception 'missing version accepted';
  exception when invalid_parameter_value then null;end;
  begin
    perform public.nautical_photo_put(jet,'image/jpeg',img,2,paint-'hood');
    raise exception 'partial palette accepted';
  exception when check_violation then null;end;
  perform public.nautical_photo_put(jet,'image/jpeg',img,2);
  select value into row_data from jsonb_array_elements(public.garage_snapshot()->'vessels') where value->>'vessel_id'=jet::text;
  if row_data->>'jet_paint' is not null or row_data->>'version' is distinct from '3' then raise exception 'old paint retained';end if;
end $$;
set local request.jwt.claims='{"aal":"aal2","sub":"00000000-0011-4000-8000-000000000002"}';
do $$
begin
  perform public.nautical_photo_put('00000000-0011-4000-8000-000000000004','image/jpeg',
    encode(decode('ffd8ff'||repeat('00',20),'hex'),'base64'),1,
    '{"hull":"#131313","panel":"#00bb33","seat":"#ea0aa1","hood":"#fffaaa"}');
  raise exception 'accepted photo outside department';
exception when insufficient_privilege then null;end $$;
rollback;
