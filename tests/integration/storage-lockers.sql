begin;
insert into auth.users(id,email,email_confirmed_at)
select ('11111111-8888-4000-8000-00000000000'||i)::uuid,'locker'||i||'@example.invalid',now() from generate_series(1,3)i;
insert into public.memberships(user_id,role,department_id)
select id,case right(id::text,1) when '3' then 'operator' else 'admin' end,
(select id from public.departments where name='Garagem Náutica') from auth.users where email like 'locker_@example.invalid';
insert into public.customers(id,department_id,name)
 select '11111111-8888-4000-8000-000000000004',id,'Locker test' from public.departments where name='Garagem Náutica';
set local role authenticated;
set local request.jwt.claims='{"aal":"aal2","sub":"11111111-8888-4000-8000-000000000001"}';
do $$
declare s jsonb:=public.garage_lockers(); change jsonb; draft uuid; obligation uuid; settlement uuid;
begin
 assert jsonb_array_length(s->'boxes')=5;
 change:=jsonb_build_object('action','save','number',1,'revision',s#>>'{boxes,0,revision}',
 'customer','11111111-8888-4000-8000-000000000004','starts','2026-01-01','ends','2026-12-01','amount',12345);
 begin
  perform public.garage_lockers(change||'{"ends":"2025-01-01"}');
  raise exception 'invalid dates accepted';
 exception when check_violation then null; end;
 s:=public.garage_lockers(change);
 assert s#>>'{boxes,0,rentals,0,name}'='Locker test';
 begin
  perform public.garage_lockers(change);
  raise exception 'stale update';
 exception when serialization_failure then null; end;
 change:=jsonb_build_object('action','bill','number',1,'revision',s#>>'{boxes,0,revision}');
 s:=public.garage_lockers(change);
 assert s#>>'{boxes,0,rentals,0,status}'='draft';
 select id into strict draft from public.finance_drafts where description like 'Box 1 · Locker test%';
 perform set_config('request.jwt.claims','{"aal":"aal2","sub":"11111111-8888-4000-8000-000000000002"}',true);
 obligation:=(public.review_finance_draft(draft,'approved','test review')->>'obligation_id')::uuid;
 settlement:=public.submit_settlement(obligation,345,(now() at time zone 'America/Fortaleza')::date,'pix','test payment',gen_random_uuid());
 assert public.garage_lockers()#>'{boxes,0,rentals,0,payments}'='[]'::jsonb;
 perform set_config('request.jwt.claims','{"aal":"aal2","sub":"11111111-8888-4000-8000-000000000001"}',true);
 perform public.review_settlement(settlement,'verified','verified test');
 assert public.garage_lockers()#>>'{boxes,0,rentals,0,payments,0,amount}'='345';
 change:=jsonb_build_object('action','close','number',1,'revision',s#>>'{boxes,0,revision}');
 perform set_config('request.jwt.claims','{"aal":"aal1","sub":"11111111-8888-4000-8000-000000000003"}',true);
 assert public.garage_lockers()#>>'{boxes,0,rentals,0,amount}' is null;
 assert public.garage_lockers()#>'{boxes,0,rentals,0,payments}'='[]'::jsonb;
 begin
  perform public.garage_lockers(change);
  raise exception 'operator changed contract';
 exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claims','{"aal":"aal2","sub":"11111111-8888-4000-8000-000000000001"}',true);
 assert public.garage_lockers(change)#>>'{boxes,0,rentals,0,closed}' is not null;
end $$;
rollback;
