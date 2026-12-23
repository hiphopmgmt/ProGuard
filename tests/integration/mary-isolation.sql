begin;
set local request.jwt.claims='{}';
insert into public.customers(name,department_id)
 select 'Synthetic isolated customer',id from public.departments where name='Marina';
set local role authenticated;
do $$
begin
 assert not exists(select from public.customers);
 begin
  perform 1 from proguard_private.bookings;
  raise exception 'Direct read exposed private bookings';
 exception when insufficient_privilege then null; end;
 begin
  perform public.staff_handoff_cases();
  raise exception 'Missing subject accessed handoff cases';
 exception when insufficient_privilege then null; end;
end $$;
rollback;
