-- Exercise production grants under the actual PostgreSQL role, not a mock
-- permission function. This file only runs against the disposable harness.
begin;
create function pg_temp.fixture(label text) returns uuid
language sql immutable as $$ select md5('role-fixture-'||label)::uuid $$;
create function pg_temp.actor(label text, aal text default 'aal2') returns void
language sql as $$
 select set_config('request.jwt.claims',
   jsonb_build_object('sub',pg_temp.fixture(label),'role','authenticated','aal',aal)::text,true)::text;
$$;
create function pg_temp.check_access(ok boolean, label text) returns void
language plpgsql as $$
begin
  if ok is distinct from true then raise exception 'Access test failed · %',label; end if;
end;
$$;
create function pg_temp.denied(stmt text) returns void language plpgsql as $$
begin
  execute stmt;
  raise exception 'Expected access denial · %',stmt;
exception when insufficient_privilege then null;
end;
$$;
insert into auth.users(id)
select pg_temp.fixture(x) from unnest(array['operator','manager','other','finance','admin','revoked','nonstaff']) x;
insert into public.memberships(user_id,role,department_id,active)
select pg_temp.fixture(x),case x when 'other' then 'manager' when 'revoked' then 'operator' else x end,
       case when x='admin' then null else d.id end,x<>'revoked'
from unnest(array['operator','manager','other','finance','admin','revoked']) x
join public.departments d on d.name=case x when 'other' then 'Eventos' else 'Marina' end;
insert into public.customers(id,name,department_id)
select pg_temp.fixture(x),'Synthetic customer '||x,d.id
from unnest(array['owner','delegate','foreign']) x
join public.departments d on d.name=case x when 'foreign' then 'Eventos' else 'Marina' end;

select set_config('test.dept',(select id::text from public.departments where name='Marina'),true);
select set_config('test.other',(select id::text from public.departments where name='Eventos'),true);
set local role anon;
select pg_temp.denied('select id from public.customers');
select pg_temp.denied('select * from proguard_private.mary_vessel_delegations');
set local role authenticated;
do $$
declare d uuid:=current_setting('test.dept')::uuid; x uuid:=current_setting('test.other')::uuid; who record;
begin
  for who in select * from (values
    ('nonstaff','aal2',0,false,false,false),
    ('revoked','aal2',0,false,false,false),
    ('operator','aal1',2,false,false,false),
    ('manager','aal1',0,false,false,false),
    ('manager','aal2',2,false,false,true),
    ('other','aal2',1,false,false,false),
    ('finance','aal1',0,false,false,false),
    ('finance','aal2',0,true,false,false),
    ('admin','aal1',0,false,false,false),
    ('admin','aal2',3,true,true,true)
  ) v(label,aal,customer_rows,finance,other_finance,can_approve) loop
    perform pg_temp.actor(who.label,who.aal);
    perform pg_temp.check_access((select count(*) from public.customers where name like 'Synthetic customer %')=who.customer_rows,who.label||' CRM rows');
    perform pg_temp.check_access(public.can_access_finance(d)=who.finance,who.label||' ledger');
    perform pg_temp.check_access(public.can_access_finance(x)=who.other_finance,who.label||' other ledger');
    perform pg_temp.check_access(public.can_review_mary(d,'customer_support')=who.can_approve,who.label||' reviewer');
    perform pg_temp.denied('select * from proguard_private.mary_vessel_delegations');
    perform pg_temp.denied('select proguard_private.mary_verified_customer(null)');
    if who.label<>'admin' or who.aal<>'aal2' then
      perform pg_temp.denied('select public.mary_revoke_delegation(null,null)');
    end if;
  end loop;
  perform pg_temp.actor('operator');
  perform pg_temp.denied('insert into public.customers(name,department_id) values(''Out of scope'',current_setting(''test.other'')::uuid)');
  perform pg_temp.denied('select public.mary_customer_360(pg_temp.fixture(''foreign''))');
end;
$$;
reset role;
insert into proguard_private.meta_channel_accounts(
  channel,provider_account_id,provider_recipient_id,department_id,active)
select 'whatsapp','local-'||x,'local-recipient',current_setting('test.dept')::uuid,true
from unnest(array['one','two']) x;
insert into proguard_private.mary_threads(id,department_id,channel,account_ref,recipient_ref,sender_ref)
select pg_temp.fixture(x||'-thread'),current_setting('test.dept')::uuid,'whatsapp',
       case when x='alternate' then 'local-two' else 'local-one' end,
       'local-recipient',case when x='alternate' then 'delegate' else x end
from unnest(array['owner','delegate','unknown','alternate']) x;
insert into proguard_private.nautical_vessels(id,department_id,owner_id,name,registration)
values(pg_temp.fixture('vessel'),current_setting('test.dept')::uuid,pg_temp.fixture('owner'),'Fixture Vessel','LOC-RLS-01'),
      (pg_temp.fixture('different'),current_setting('test.dept')::uuid,pg_temp.fixture('owner'),'Different Vessel','LOC-RLS-02');
set local role authenticated;
do $$
declare person text; subject text;
begin
  perform pg_temp.actor('operator');
  perform pg_temp.denied('select public.mary_link_customer(pg_temp.fixture(''owner-thread''),pg_temp.fixture(''foreign''),''propose'',''ref'')');
  foreach person in array array['owner','delegate','alternate'] loop
    subject:=case when person='alternate' then 'delegate' else person end;
    perform pg_temp.actor('manager');
    perform public.mary_link_customer(pg_temp.fixture(person||'-thread'),pg_temp.fixture(subject),'propose','proposal');
    perform pg_temp.denied(format('select public.mary_link_customer(%L,%L,''verify'',''review'')',
      pg_temp.fixture(person||'-thread'),pg_temp.fixture(subject)));
    perform pg_temp.actor('admin');
    perform public.mary_link_customer(pg_temp.fixture(person||'-thread'),pg_temp.fixture(subject),'verify','verification');
  end loop;
end;
$$;
reset role;
select pg_temp.check_access(proguard_private.mary_verified_customer(pg_temp.fixture('owner-thread'))=pg_temp.fixture('owner'),'verified binding');
select pg_temp.check_access(proguard_private.mary_verified_customer(pg_temp.fixture('unknown-thread')) is null,'unknown blocked');
select pg_temp.check_access(proguard_private.mary_vessel_access(pg_temp.fixture('owner-thread'),pg_temp.fixture('vessel'),'launch'),'owner launch');
select pg_temp.check_access(not proguard_private.mary_vessel_access(pg_temp.fixture('owner-thread'),pg_temp.fixture('vessel'),'billing'),'invalid operation');
select pg_temp.check_access(not proguard_private.mary_vessel_access(pg_temp.fixture('delegate-thread'),pg_temp.fixture('vessel'),'launch'),'default deny');
set local role authenticated;
do $$
declare key uuid:=pg_temp.fixture('grant'); vessel uuid:=pg_temp.fixture('vessel');
  own uuid:=pg_temp.fixture('owner-thread'); worker uuid:=pg_temp.fixture('delegate-thread');
  until_at timestamptz:=now()+interval '3 days';
begin
  perform pg_temp.actor('admin');
  perform public.mary_record_delegation(key,vessel,own,worker,array['launch','view'],until_at,'evidence A');
  perform public.mary_record_delegation(key,vessel,own,worker,array['view','launch'],until_at,'evidence A');
  begin
    perform public.mary_record_delegation(key,vessel,own,worker,array['fuel'],until_at,'evidence A');
    raise exception 'Replay with different rights must fail';
  exception when unique_violation then null;
  end;
  perform pg_temp.denied('select public.mary_record_delegation(gen_random_uuid(),pg_temp.fixture(''vessel''),pg_temp.fixture(''owner-thread''),pg_temp.fixture(''alternate-thread''),array[''view''],now()+interval ''1 day'',''evidence'')');
end;
$$;
reset role;
do $$
declare v uuid:=pg_temp.fixture('vessel'); d uuid:=pg_temp.fixture('delegate-thread');
begin
  perform pg_temp.check_access(proguard_private.mary_vessel_access(d,v,'launch'),'delegated launch');
  perform pg_temp.check_access(not proguard_private.mary_vessel_access(d,v,'fuel'),'fuel excluded');
  perform pg_temp.check_access(not proguard_private.mary_vessel_access(d,pg_temp.fixture('different'),'launch'),'other vessel excluded');
  perform pg_temp.check_access(not proguard_private.mary_vessel_access(pg_temp.fixture('alternate-thread'),v,'launch'),'other account excluded');
  update proguard_private.mary_threads set state='human_owned',owner_id=pg_temp.fixture('operator') where id=d;
  perform pg_temp.check_access(not proguard_private.mary_vessel_access(d,v,'launch'),'handoff');
  update proguard_private.mary_threads set state='review_only',owner_id=null where id=d;
  update proguard_private.mary_customer_links set verified_at=now()-interval '2 days',expires_at=now()-interval '1 day' where thread_id=d;
  perform pg_temp.check_access(not proguard_private.mary_vessel_access(d,v,'launch'),'identity expiry');
  update proguard_private.mary_customer_links set expires_at=now()+interval '10 days' where thread_id=d;
  begin
  update proguard_private.nautical_vessels set owner_id=pg_temp.fixture('foreign') where id=v;
  perform pg_temp.check_access(not proguard_private.mary_vessel_access(d,v,'launch'),'changed owner');
  update proguard_private.nautical_vessels set owner_id=pg_temp.fixture('owner') where id=v;
  perform pg_temp.check_access(not proguard_private.mary_vessel_access(d,v,'launch'),'old rights cannot revive after transfer');
  raise exception 'restore transfer fixture' using errcode='P1234';
  exception when sqlstate 'P1234' then null;
  end;
  perform pg_temp.check_access(proguard_private.mary_vessel_access(d,v,'launch'),'restored fixture');
  perform pg_temp.check_access((select count(*) from proguard_private.audit_events where entity_id=pg_temp.fixture('grant'))=1,'one grant audit for replay');
end;
$$;
set local role authenticated;
select public.mary_revoke_delegation(pg_temp.fixture('grant'),'revocation evidence');
select public.mary_revoke_delegation(pg_temp.fixture('grant'),'revocation evidence');
reset role;
select pg_temp.check_access(not proguard_private.mary_vessel_access(pg_temp.fixture('delegate-thread'),pg_temp.fixture('vessel'),'launch'),'revoked rights');
select pg_temp.check_access((select count(*) from proguard_private.audit_events where entity_id=pg_temp.fixture('grant'))=2,'one revocation audit');
set local role authenticated;
select public.mary_link_customer(pg_temp.fixture('owner-thread'),null,'shared','Shared device');
reset role;
select pg_temp.check_access(proguard_private.mary_verified_customer(pg_temp.fixture('owner-thread')) is null,'shared sender');
rollback;
