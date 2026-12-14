begin;
do $$
declare marina uuid; other uuid; actor uuid:=gen_random_uuid(); c1 uuid:=gen_random_uuid(); c2 uuid:=gen_random_uuid(); totals jsonb;
 original uuid; restored uuid; key uuid:=gen_random_uuid();
begin
 select id into marina from public.departments where name='Marina';
 select id into other from public.departments where name='Eventos';
 insert into auth.users(id) values(actor);
 insert into public.memberships(user_id,role,department_id) values(actor,'operator',marina);
 insert into public.customers(id,name,department_id) values(c1,'Synthetic A',marina),(c2,'Synthetic B',other);
 insert into public.sales_opportunities(department_id,customer_id,title,stage,created_by,request_key,created_at)
 select marina,c1,'Synthetic opportunity',stage,actor,gen_random_uuid(),dt from
 (values ('won',now()),('lost',now()),('new',now()),('won',now()-interval '40 days')) x(stage,dt);
 insert into public.sales_opportunities(department_id,customer_id,title,stage,created_by,request_key)
 values(other,c2,'Out of scope','won',actor,gen_random_uuid());
 perform set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated','aal','aal1')::text,true);
 execute 'set local role authenticated';
 totals:=public.mary_sales_conversion(30);
 assert (totals->>'opportunities')::int=3 and (totals->>'won')::int=1
   and (totals->>'lost')::int=1 and (totals->>'open')::int=1 and (totals->>'win_rate_pct')::numeric=50;
 execute 'reset role';
 update public.memberships set role='admin' where user_id=actor;
 insert into public.mary_knowledge(department_id,title,answer,source_reference,status,created_by,reviewed_by,reviewed_at)
 values(marina,'Fixture anterior','Resposta aprovada','Fonte sintética','retired',actor,gen_random_uuid(),now())
 returning id into original;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 restored:=public.mary_restore_knowledge(original,key);
 assert public.mary_restore_knowledge(original,key)=restored;
 assert (select status from public.mary_knowledge where id=restored)='draft';
 begin
  perform public.review_mary_knowledge(restored,'published');
  raise exception 'Self-reviewed restoration';
 exception when insufficient_privilege then null; end;
end; $$;
rollback;
