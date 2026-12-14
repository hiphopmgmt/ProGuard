-- Disposable PG only. Synthetic inputs, no payment transport and no persistent rows.
begin;
create function pg_temp.f(x text) returns uuid language sql immutable as $$select md5('pix-fixture-'||x)::uuid$$;
create function pg_temp.as_actor(x text,aal text default 'aal2') returns void language sql as $$
 select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.f(x),'aal',aal,'role','authenticated')::text,true);
$$;
create function pg_temp.check_pix(ok boolean,label text) returns void language plpgsql as $$
begin
  if ok is not true then raise exception 'Pix invariant failed: %',label; end if;
end;$$;
create function pg_temp.reject_pix(stmt text,code text default '42501') returns void language plpgsql as $$
begin
  begin execute stmt;
  exception when others then
    if sqlstate=code then return; end if;
    raise;
  end;
  raise exception 'Expected rejection % for %',code,stmt;
end;$$;

insert into auth.users(id) select pg_temp.f(x) from unnest(array['fin','audit','other','operator','revoked','manager']) x;
insert into public.memberships(user_id,role,department_id,active)
select pg_temp.f(x),case when x in ('operator','manager') then x else 'finance' end,d.id,x<>'revoked'
from unnest(array['fin','audit','other','operator','revoked','manager']) x
join public.departments d on d.name=case when x='other' then 'Eventos' else 'Marina' end;
insert into public.customers(id,name,department_id)
select pg_temp.f(x),'Synthetic Pix '||x,d.id from unnest(array['owner','neighbor','foreign']) x
join public.departments d on d.name=case when x='foreign' then 'Eventos' else 'Marina' end;
select set_config('test.pix_dept',(select id::text from public.departments where name='Marina'),true);
select set_config('test.pix_today',((clock_timestamp() at time zone 'America/Fortaleza')::date)::text,true);
insert into proguard_private.meta_channel_accounts(channel,provider_account_id,provider_recipient_id,department_id,active)
 values('whatsapp','fixture-pix','fixture-pix',current_setting('test.pix_dept')::uuid,true);
insert into proguard_private.mary_threads(id,department_id,channel,account_ref,recipient_ref,sender_ref)
select pg_temp.f('thread-'||x),current_setting('test.pix_dept')::uuid,'whatsapp','fixture-pix','fixture-pix','sender-'||x
from unnest(array['owner','neighbor']) x;
insert into proguard_private.mary_customer_links(thread_id,customer_id,state,evidence_ref,proposed_by,reviewed_by,verified_at,expires_at)
select pg_temp.f('thread-'||x),pg_temp.f(x),'verified','synthetic-check',pg_temp.f('operator'),pg_temp.f('manager'),
  clock_timestamp()-interval '1 hour',clock_timestamp()+interval '1 day' from unnest(array['owner','neighbor']) x;
insert into proguard_private.mary_customer_consents(customer_id,channel,purpose,status,evidence_ref,notice_version,source,
  recorded_by,expires_at)
select pg_temp.f(x),'whatsapp','service_updates','granted','synthetic-record','v1','signed_record',
  pg_temp.f('manager'),clock_timestamp()+interval '1 day' from unnest(array['owner','neighbor']) x;

-- Exercise actual grants and API roles.
set local role anon;
select pg_temp.reject_pix('select public.mary_pix_workspace(null)');
set local role service_role;
select pg_temp.reject_pix('select * from proguard_private.mary_pix_charges');
select pg_temp.reject_pix($x$select proguard_private.mary_pix_claim_charge('sandbox')$x$);
set local role authenticated;
do $$
declare who text;
begin
  foreach who in array array['revoked','manager','operator','other','fin'] loop
    perform pg_temp.as_actor(who,case when who='fin' then 'aal1' else 'aal2' end);
    perform pg_temp.reject_pix($x$select public.mary_finance_account(pg_temp.f('owner'))$x$);
    perform pg_temp.reject_pix($x$select public.mary_pix_workspace(pg_temp.f('owner'))$x$);
  end loop;
  perform pg_temp.as_actor('fin');
  perform pg_temp.reject_pix('select * from proguard_private.mary_receivables');
  perform pg_temp.reject_pix($x$select proguard_private.mary_pix_read('live',pg_temp.f('thread-owner'),null,false)$x$);
  perform pg_temp.reject_pix($x$select public.mary_finance_account(pg_temp.f('foreign'))$x$);
  perform pg_temp.check_pix((public.mary_pix_workspace(pg_temp.f('owner'))->>'name') is null,'no CRM disclosure');
end;$$;
insert into public.finance_drafts(department_id,direction,amount_minor,description,due_date)
select current_setting('test.pix_dept')::uuid,'receivable',value,txt,current_setting('test.pix_today')::date
from (values(75000,'Synthetic monthly'),(25000,'Synthetic fuel')) x(value,txt);
select pg_temp.as_actor('audit');
select public.review_finance_draft(id,'approved','independent test') from public.finance_drafts
where description in ('Synthetic monthly','Synthetic fuel');
select set_config('test.monthly',(select id::text from public.finance_obligations where description='Synthetic monthly'),true);
select set_config('test.fuel',(select id::text from public.finance_obligations where description='Synthetic fuel'),true);
select pg_temp.check_pix((public.mary_finance_account(pg_temp.f('owner'))->>'complete')::boolean=false,'unassigned debt blocks partial totals');
select pg_temp.as_actor('fin');
select public.mary_receivable_link(pg_temp.f('owner'),id,'synthetic invoice') from public.finance_obligations
where description in ('Synthetic monthly','Synthetic fuel');
select pg_temp.check_pix(jsonb_array_length(public.mary_pix_workspace(null)->'assignments')=2,'two pending assignments');
select pg_temp.reject_pix($q$select public.mary_receivable_review((public.mary_pix_workspace(null)#>>'{assignments,0,id}')::uuid,true)$q$);
select pg_temp.as_actor('audit');
select public.mary_receivable_review((link->>'id')::uuid,true) from jsonb_array_elements(public.mary_pix_workspace(null)->'assignments') link;
select pg_temp.check_pix((public.mary_finance_account(pg_temp.f('owner'))->>'total_minor')::bigint=100000,'consolidated original');
select pg_temp.check_pix((public.mary_finance_account(pg_temp.f('neighbor'))->>'total_minor')::bigint=0,'same department isolation');
select pg_temp.as_actor('fin');
select set_config('test.partial',public.submit_settlement(current_setting('test.fuel')::uuid,5000,
  current_setting('test.pix_today')::date-1,'cash','synthetic reference',gen_random_uuid())::text,true);
select pg_temp.check_pix((public.mary_finance_account(pg_temp.f('owner'))->>'complete')::boolean=false,'no balance with pending reviews');
select pg_temp.as_actor('audit');
select public.review_settlement(current_setting('test.partial')::uuid,'verified','synthetic verified cash');
select pg_temp.check_pix((public.mary_finance_account(pg_temp.f('owner'))->>'total_minor')::bigint=95000,'verified partial deducted');
select pg_temp.reject_pix($q$select public.mary_pix_request(pg_temp.f('owner'),null,current_setting('test.pix_today')::date,gen_random_uuid())$q$);
reset role;

-- Synthetic mode=live records exercise the isolated SQL branch, never a real provider.
insert into proguard_private.mary_pix_accounts(customer_id,department_id,mode,provider_customer,policy_ref,approved_by,valid_until)
select pg_temp.f(x),current_setting('test.pix_dept')::uuid,'live','cus_test_'||x,'synthetic-policy',
  pg_temp.f('audit'),clock_timestamp()+interval '1 day' from unnest(array['owner','neighbor']) x;
select pg_temp.check_pix(not proguard_private.mary_finance_disclosure(pg_temp.f('thread-owner')),'no default disclosure');
select pg_temp.check_pix(proguard_private.mary_finance_clearance(pg_temp.f('owner'),current_setting('test.pix_dept')::uuid)='due','launch blocked');
select pg_temp.check_pix(proguard_private.mary_finance_clearance(pg_temp.f('neighbor'),current_setting('test.pix_dept')::uuid)='clear','zero allowed');
select pg_temp.check_pix(proguard_private.mary_finance_clearance(pg_temp.f('foreign'),current_setting('test.pix_dept')::uuid)='unknown','wrong department');
update proguard_private.mary_pix_accounts set live_enabled=true;
select pg_temp.check_pix(not proguard_private.mary_finance_disclosure(pg_temp.f('thread-owner')),'activation is not disclosure');
update proguard_private.mary_pix_accounts set disclosure_enabled=true;
select pg_temp.check_pix(proguard_private.mary_finance_disclosure(pg_temp.f('thread-owner')),'authorized disclosure');
select pg_temp.check_pix((proguard_private.mary_pix_read('live',pg_temp.f('thread-owner'),null,true)->>'total_minor')::int=95000,'private statement');
select pg_temp.reject_pix($q$select proguard_private.mary_pix_read('sandbox',pg_temp.f('thread-owner'),null,true)$q$);

set local role authenticated;
select pg_temp.as_actor('fin');
select set_config('test.charge',public.mary_pix_request(pg_temp.f('owner'),null,current_setting('test.pix_today')::date,pg_temp.f('request'))::text,true);
select pg_temp.check_pix(public.mary_pix_request(pg_temp.f('owner'),null,current_setting('test.pix_today')::date,pg_temp.f('request'))=current_setting('test.charge')::uuid,'request replay');
select pg_temp.reject_pix($q$select public.mary_pix_request(pg_temp.f('owner'),current_setting('test.fuel')::uuid,current_setting('test.pix_today')::date,pg_temp.f('request'))$q$,'23505');
select pg_temp.reject_pix($q$select public.mary_pix_request(pg_temp.f('owner'),current_setting('test.fuel')::uuid,current_setting('test.pix_today')::date,gen_random_uuid())$q$,'23505');
select pg_temp.reject_pix($q$select public.request_payment_checkout(current_setting('test.fuel')::uuid)$q$,'23514');
select pg_temp.reject_pix($q$select public.submit_settlement(current_setting('test.fuel')::uuid,100,current_setting('test.pix_today')::date,'pix','screenshot',gen_random_uuid())$q$,'23514');
select pg_temp.reject_pix($q$select public.mary_pix_review(current_setting('test.charge')::uuid,true)$q$);
select pg_temp.as_actor('audit');
select pg_temp.check_pix(public.mary_pix_review(current_setting('test.charge')::uuid,true),'independent approval');
reset role;
do $$
declare job jsonb:=proguard_private.mary_pix_claim_charge('live'); e jsonb;
  charge uuid:=current_setting('test.charge')::uuid; today date:=current_setting('test.pix_today')::date;
begin
  perform pg_temp.check_pix((job->>'id')::uuid=charge and (job->>'amount_minor')::int=95000,'trusted charge amount');
  perform pg_temp.check_pix(proguard_private.mary_pix_claim_charge('live') is null,'one-use lease');
  perform pg_temp.check_pix(not proguard_private.mary_pix_finish_charge('live',charge,gen_random_uuid(),'pay_local'),'wrong lease');
  perform pg_temp.check_pix(proguard_private.mary_pix_finish_charge('live',charge,(job->>'lease')::uuid,'pay_local'),'issued');
  perform pg_temp.check_pix(jsonb_array_length(proguard_private.mary_pix_read('live',pg_temp.f('thread-owner'),null,false)#>'{job,allocations}')=2,'two allocated lines');
  perform pg_temp.reject_pix($q$select proguard_private.mary_pix_read('live',pg_temp.f('thread-neighbor'),current_setting('test.fuel')::uuid,false)$q$,'23514');
  perform proguard_private.mary_pix_enqueue_event('live','evt_pre','pay_local','PAYMENT_CONFIRMED');
  e:=proguard_private.mary_pix_claim_event('live');
  perform proguard_private.mary_pix_finish_event('live','evt_pre',(e->>'lease')::uuid,'observed',null,null);
  perform pg_temp.reject_pix($q$select public.mary_pix_submit(current_setting('test.charge')::uuid)$q$,'23514');
  perform proguard_private.mary_pix_enqueue_event('live','evt_p','pay_local','PAYMENT_RECEIVED');
  perform proguard_private.mary_pix_enqueue_event('live','evt_p','pay_local','PAYMENT_RECEIVED');
  perform pg_temp.reject_pix($q$select proguard_private.mary_pix_enqueue_event('live','evt_p','pay_other','PAYMENT_RECEIVED')$q$,'23505');
  perform pg_temp.reject_pix($q$select proguard_private.mary_pix_read('live',pg_temp.f('thread-owner'),null,false)$q$,'23514');
  e:=proguard_private.mary_pix_claim_event('live');
  perform pg_temp.check_pix(proguard_private.mary_pix_claim_event('live') is null,'exclusive event claim');
  perform pg_temp.check_pix(proguard_private.mary_pix_finish_event('live','evt_p',(e->>'lease')::uuid,'receipt_evidence',95000,today),'independently received');
  perform pg_temp.check_pix((select count(*) from public.finance_cash_movements)=1,'provider alone never settles');
end;$$;

set local role authenticated;
select pg_temp.as_actor('fin');
select pg_temp.check_pix(public.mary_pix_submit(current_setting('test.charge')::uuid),'proposed');
select pg_temp.reject_pix($q$select public.mary_pix_reconcile(current_setting('test.charge')::uuid,true,'self review')$q$);
select pg_temp.as_actor('other');
select pg_temp.reject_pix($q$select public.mary_pix_reconcile(current_setting('test.charge')::uuid,true,'cross department')$q$);
select pg_temp.as_actor('audit');
select pg_temp.check_pix(public.mary_pix_reconcile(current_setting('test.charge')::uuid,true,'synthetic bank review'),'verified');
select pg_temp.check_pix(public.mary_pix_reconcile(current_setting('test.charge')::uuid,true,'synthetic bank review'),'reconcile replay');
select pg_temp.check_pix((public.mary_finance_account(pg_temp.f('owner'))->>'total_minor')::int=0,'fully settled');
select pg_temp.check_pix((select count(*)=3 and sum(amount_minor)=100000 from public.finance_cash_movements),'one movement per line');
reset role;
select pg_temp.check_pix((select count(*) from proguard_private.outbox where event_type='finance.pix_settled')=1,'single settlement event');
select pg_temp.check_pix(proguard_private.mary_finance_clearance(pg_temp.f('owner'),current_setting('test.pix_dept')::uuid)='clear','settlement clears debt');
select pg_temp.check_pix((proguard_private.mary_pix_receipt(pg_temp.f('thread-owner'),current_setting('test.charge')::uuid)->>'amount_minor')::int=95000,'verified receipt');
select pg_temp.reject_pix($q$select proguard_private.mary_pix_receipt(pg_temp.f('thread-neighbor'),current_setting('test.charge')::uuid)$q$);
update proguard_private.mary_customer_consents set status='revoked' where customer_id=pg_temp.f('owner');
select pg_temp.reject_pix($q$select proguard_private.mary_pix_receipt(pg_temp.f('thread-owner'),current_setting('test.charge')::uuid)$q$);
update proguard_private.mary_customer_consents set status='granted' where customer_id=pg_temp.f('owner');
select proguard_private.mary_pix_enqueue_event('live','evt_dispute','pay_local','PAYMENT_REFUNDED');
select pg_temp.check_pix(proguard_private.mary_finance_clearance(pg_temp.f('owner'),current_setting('test.pix_dept')::uuid)='unknown','pending dispute blocks clearance');
select pg_temp.reject_pix($q$select proguard_private.mary_pix_receipt(pg_temp.f('thread-owner'),current_setting('test.charge')::uuid)$q$);
select proguard_private.mary_pix_finish_event('live','evt_dispute',(proguard_private.mary_pix_claim_event('live')->>'lease')::uuid,'review_required',null,null);
select proguard_private.mary_pix_enqueue_event('live','evt_late','pay_local','PAYMENT_RECEIVED');
select proguard_private.mary_pix_finish_event('live','evt_late',(proguard_private.mary_pix_claim_event('live')->>'lease')::uuid,'receipt_evidence',95000,current_setting('test.pix_today')::date);
select pg_temp.check_pix((select status='review_required' from proguard_private.mary_pix_charges where id=current_setting('test.charge')::uuid),'sticky review');
select pg_temp.check_pix((select count(*) from public.finance_cash_movements)=3,'dispute never reverses or duplicates cash');

-- Existing ERP close is independently reviewed and includes verified movements only.
set local role authenticated;
select pg_temp.as_actor('operator');
select pg_temp.reject_pix($q$select public.create_finance_close(current_setting('test.pix_dept')::uuid,current_setting('test.pix_today')::date-1,current_setting('test.pix_today')::date,'unauthorized')$q$);
select pg_temp.as_actor('fin');
select set_config('test.close',public.create_finance_close(current_setting('test.pix_dept')::uuid,current_setting('test.pix_today')::date-1,current_setting('test.pix_today')::date,'synthetic close')::text,true);
select pg_temp.reject_pix($q$select public.review_finance_close(current_setting('test.close')::uuid,'approved','self review')$q$);
select pg_temp.as_actor('audit');
select pg_temp.check_pix(public.review_finance_close(current_setting('test.close')::uuid,'approved','verified in synthetic fixture'),'independent close');
reset role;
select pg_temp.check_pix((select snapshot->>'incoming_minor'='5000' from proguard_private.finance_closes where id=current_setting('test.close')::uuid),'verified prior period only');
rollback;
