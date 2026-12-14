-- M16/M17. Immutable charge snapshot and one-time creation leases. No live
-- payment credentials, enabled accounts, delivery grants or worker schedule.
begin;
set local lock_timeout='3s';

create table proguard_private.mary_pix_charges (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references public.customers(id),
  department_id uuid not null references public.departments(id),
  single_obligation uuid references public.finance_obligations(id),
  mode text not null check (mode in ('sandbox','live')),
  provider_customer text not null check (provider_customer ~ '^cus_[A-Za-z0-9_-]{1,100}$'),
  policy_ref text not null,
  request_key uuid not null,
  amount_minor bigint not null check (amount_minor between 100 and 99999999),
  due_date date not null,
  hold_until timestamptz,
  requested_by uuid not null,
  requested_at timestamptz not null default clock_timestamp(),
  approved_by uuid check (approved_by<>requested_by),
  approved_at timestamptz,
  status text not null default 'draft' check (status in ('draft','approved','creating','pending','uncertain',
    'receipt_evidence','submitted','reconciling','settled','review_required','cancelled')),
  lease uuid,
  lease_until timestamptz,
  provider_payment_id text check (provider_payment_id ~ '^pay_[A-Za-z0-9_-]{1,100}$'),
  paid_on date,
  submitted_by uuid,
  submitted_at timestamptz,
  reviewed_by uuid check (reviewed_by<>submitted_by),
  reviewed_at timestamptz,
  review_note text,
  unique(requested_by,request_key),
  unique(mode,provider_payment_id),
  check ((approved_at is null)=(approved_by is null)),
  check ((submitted_at is null)=(submitted_by is null)),
  check ((reviewed_at is null)=(reviewed_by is null)),
  check (status in ('draft','cancelled') or approved_by is not null),
  check ((status='creating')=(lease is not null) and (lease is null)=(lease_until is null)),
  check (status not in ('pending','receipt_evidence','submitted','reconciling','settled') or provider_payment_id is not null),
  check (status not in ('receipt_evidence','submitted','reconciling','settled') or paid_on is not null),
  check (status not in ('submitted','reconciling','settled') or (mode='live' and submitted_by is not null)),
  check (status<>'settled' or reviewed_by is not null)
);
create index mary_pix_charge_customer on proguard_private.mary_pix_charges(customer_id,requested_at desc);
create index mary_pix_charge_department on proguard_private.mary_pix_charges(department_id,status);
create index mary_pix_charge_single on proguard_private.mary_pix_charges(single_obligation) where single_obligation is not null;
create index mary_pix_charge_ready on proguard_private.mary_pix_charges(mode,approved_at,id) where status='approved';
create table proguard_private.mary_pix_allocations (
  charge_id uuid not null references proguard_private.mary_pix_charges(id),
  obligation_id uuid not null references public.finance_obligations(id),
  amount_minor bigint not null check (amount_minor between 1 and 99999999),
  reserved boolean not null default true,
  settlement_id uuid unique references public.finance_settlement_requests(id),
  primary key(charge_id,obligation_id)
);
create unique index mary_pix_exclusive on proguard_private.mary_pix_allocations(obligation_id) where reserved;
create index mary_pix_line_history on proguard_private.mary_pix_allocations(obligation_id,charge_id);
create table proguard_private.mary_pix_events (
  mode text not null check (mode in ('sandbox','live')),
  event_id text not null check (event_id ~ '^evt_[A-Za-z0-9_&-]{1,200}$'),
  provider_payment_id text not null check (provider_payment_id ~ '^pay_[A-Za-z0-9_-]{1,100}$'),
  kind text not null check (kind in ('PAYMENT_RECEIVED','PAYMENT_CONFIRMED','PAYMENT_OVERDUE','PAYMENT_DELETED',
    'PAYMENT_REFUNDED','PAYMENT_PARTIALLY_REFUNDED','PAYMENT_REFUND_IN_PROGRESS','PAYMENT_CHARGEBACK_REQUESTED')),
  status text not null default 'queued' check (status in ('queued','processing','processed','review_required')),
  attempts int not null default 0 check (attempts between 0 and 3),
  received_at timestamptz not null default clock_timestamp(),
  processed_at timestamptz, lease uuid, lease_until timestamptz,
  primary key(mode,event_id),
  check ((status='processing')=(lease is not null) and (lease is null)=(lease_until is null))
);
create index mary_pix_event_queue on proguard_private.mary_pix_events(mode,received_at,event_id) where status='queued';
create index mary_pix_event_provider on proguard_private.mary_pix_events(mode,provider_payment_id,status);
alter table proguard_private.mary_pix_charges enable row level security;
alter table proguard_private.mary_pix_allocations enable row level security;
alter table proguard_private.mary_pix_events enable row level security;
revoke all on proguard_private.mary_pix_charges,proguard_private.mary_pix_allocations,
  proguard_private.mary_pix_events from public,anon,authenticated,service_role;

create function proguard_private.mary_pix_audit() returns trigger
language plpgsql security invoker set search_path='' as $$
begin
  if tg_op='INSERT' or new.status<>old.status then
    insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation)
      values(auth.uid(),new.id,'mary_pix_'||new.mode,new.status);
    if new.status in ('cancelled','settled') then
      update proguard_private.mary_pix_allocations set reserved=false where charge_id=new.id;
    end if;
  end if;
  return new;
end; $$;
revoke all on function proguard_private.mary_pix_audit() from public,anon,authenticated,service_role;
create trigger mary_pix_audit after insert or update of status on proguard_private.mary_pix_charges
  for each row execute function proguard_private.mary_pix_audit();

-- Serialize the Pix and pre-existing card/manual paths on the obligation row.
-- Only this charge's atomic reconciliation may consume a reserved line.
create function proguard_private.mary_pix_exclusion() returns trigger
language plpgsql security invoker set search_path='' as $$
declare status_now text;
begin
  perform 1 from public.finance_obligations where id=new.obligation_id for update;
  select c.status into status_now from proguard_private.mary_pix_allocations l
    join proguard_private.mary_pix_charges c on c.id=l.charge_id
    where l.obligation_id=new.obligation_id and l.reserved;
  if found and not (tg_table_name='finance_settlement_requests' and status_now='reconciling') then
    raise exception 'Receivable reserved for Pix' using errcode='23514';
  end if;
  return new;
end; $$;
revoke all on function proguard_private.mary_pix_exclusion() from public,anon,authenticated,service_role;
create trigger mary_pix_card_exclusion before insert on proguard_private.payment_checkouts
  for each row execute function proguard_private.mary_pix_exclusion();
create trigger mary_pix_manual_exclusion before insert on public.finance_settlement_requests
  for each row execute function proguard_private.mary_pix_exclusion();

create function proguard_private.mary_pix_account(p_customer uuid,p_department uuid)
returns proguard_private.mary_pix_accounts language sql stable security invoker set search_path='' as $$
  select a from proguard_private.mary_pix_accounts a join public.customers c on c.id=a.customer_id
  where a.customer_id=p_customer and a.department_id=p_department and c.department_id=p_department
    and c.archived_at is null and a.revoked_at is null and a.approved_at<=clock_timestamp()
    and a.valid_until>clock_timestamp() and (a.mode='sandbox' or a.live_enabled)
    and proguard_private.mary_finance_member(a.approved_by,a.department_id);
$$;

-- A conflict or a refund review blocks clearance even when the charge had
-- previously been settled. This private function discloses no amounts.
create or replace function proguard_private.mary_finance_clearance(p_customer uuid,p_department uuid)
returns text language plpgsql stable security invoker set search_path='' as $$
declare s jsonb;
begin
  if exists(select 1 from proguard_private.mary_pix_charges c where c.customer_id=p_customer
      and c.department_id=p_department and (c.status in ('uncertain','review_required')
        or exists(select 1 from proguard_private.mary_pix_events e
          where e.mode=c.mode and e.provider_payment_id=c.provider_payment_id
            and e.status in ('queued','processing','review_required') and e.kind<>'PAYMENT_CONFIRMED'))) then
    return 'unknown';
  end if;
  s:=proguard_private.mary_finance_snapshot(p_customer,p_department,null);
  return case when (s->>'complete')::boolean is not true then 'unknown'
    when (s->>'total_minor')::bigint=0 then 'clear' else 'due' end;
end; $$;

create function proguard_private.mary_pix_current(p_charge uuid) returns boolean
language plpgsql stable security invoker set search_path='' as $$
declare c proguard_private.mary_pix_charges%rowtype; a proguard_private.mary_pix_accounts%rowtype;
  s jsonb; lines jsonb;
begin
  select * into c from proguard_private.mary_pix_charges where id=p_charge;
  if not found or c.status in ('review_required','cancelled','uncertain','settled')
    or (c.hold_until is not null and c.hold_until<=clock_timestamp())
    or (c.paid_on is null and c.due_date<(clock_timestamp() at time zone 'America/Fortaleza')::date)
    or not proguard_private.mary_finance_member(c.requested_by,c.department_id)
    or (c.approved_by is not null and not proguard_private.mary_finance_member(c.approved_by,c.department_id))
    or (c.submitted_by is not null and not proguard_private.mary_finance_member(c.submitted_by,c.department_id)) then
    return false;
  end if;
  a:=proguard_private.mary_pix_account(c.customer_id,c.department_id);
  if (a.mode,a.provider_customer,a.policy_ref) is distinct from (c.mode,c.provider_customer,c.policy_ref) then
    return false;
  end if;
  select jsonb_agg(jsonb_build_array(l.obligation_id,l.amount_minor) order by l.obligation_id)
    into lines from proguard_private.mary_pix_allocations l where charge_id=c.id and reserved;
  s:=proguard_private.mary_finance_snapshot(c.customer_id,c.department_id,c.single_obligation);
  return ((s->>'complete')::boolean and lines=s->'allocations'
     and (s->>'total_minor')::bigint=c.amount_minor
     and (s->>'hold_until')::timestamptz is not distinct from c.hold_until) is true;
end; $$;
revoke all on function proguard_private.mary_pix_account(uuid,uuid),
  proguard_private.mary_finance_clearance(uuid,uuid),proguard_private.mary_pix_current(uuid)
  from public,anon,authenticated,service_role;

create function proguard_private.mary_pix_request(p_customer uuid,p_obligation uuid,p_due date,p_key uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare d uuid:=proguard_private.mary_finance_department(p_customer);
  a proguard_private.mary_pix_accounts%rowtype; c proguard_private.mary_pix_charges%rowtype;
  s jsonb; today date:=(clock_timestamp() at time zone 'America/Fortaleza')::date;
begin
  perform 1 from public.customers where id=p_customer for update;
  select * into c from proguard_private.mary_pix_charges where requested_by=auth.uid() and request_key=p_key;
  if found then
    if (c.customer_id,c.single_obligation,c.due_date) is distinct from (p_customer,p_obligation,p_due) then
      raise exception 'Pix request conflict' using errcode='23505';
    end if;
    return c.id;
  end if;
  if p_due is null or p_due not between today and today+30 or p_key is null then
    raise exception 'Invalid Pix request' using errcode='22023';
  end if;
  a:=proguard_private.mary_pix_account(p_customer,d);
  if a.customer_id is null then raise exception 'Pix policy unavailable' using errcode='42501'; end if;
  perform 1 from public.finance_obligations o
    join proguard_private.mary_receivables r on r.id=o.id
    where r.customer_id=p_customer and r.department_id=d and (p_obligation is null or r.id=p_obligation)
    order by o.id for update of o;
  s:=proguard_private.mary_finance_snapshot(p_customer,d,p_obligation);
  if (s->>'complete')::boolean is not true or (s->>'total_minor')::bigint not between 100 and 99999999
    or proguard_private.mary_finance_clearance(p_customer,d)<>'due' then
    raise exception 'Balance requires review' using errcode='23514';
  end if;
  insert into proguard_private.mary_pix_charges(customer_id,department_id,single_obligation,mode,
    provider_customer,policy_ref,request_key,amount_minor,due_date,hold_until,requested_by)
    values(p_customer,d,p_obligation,a.mode,a.provider_customer,a.policy_ref,p_key,
      (s->>'total_minor')::bigint,p_due,(s->>'hold_until')::timestamptz,auth.uid()) returning * into c;
  insert into proguard_private.mary_pix_allocations(charge_id,obligation_id,amount_minor)
    select c.id,(line->>0)::uuid,(line->>1)::bigint from jsonb_array_elements(s->'allocations') line;
  if not proguard_private.mary_pix_current(c.id) then
    raise exception 'Balance changed' using errcode='23514';
  end if;
  return c.id;
end; $$;

create function proguard_private.mary_pix_review(p_charge uuid,p_approve boolean)
returns boolean language plpgsql security definer set search_path='' as $$
declare c proguard_private.mary_pix_charges%rowtype;
begin
  select * into c from proguard_private.mary_pix_charges where id=p_charge for update;
  if not found or auth.uid() is null or c.requested_by=auth.uid() or not public.can_access_finance(c.department_id) then
    raise exception 'Independent Pix review required' using errcode='42501';
  end if;
  if p_approve is null then raise exception 'Decision required' using errcode='22023'; end if;
  if c.status<>'draft' then
    return coalesce(c.approved_by=auth.uid() and (c.status<>'cancelled')=p_approve,false);
  end if;
  if p_approve and not proguard_private.mary_pix_current(c.id) then
    raise exception 'Balance changed' using errcode='23514';
  end if;
  update proguard_private.mary_pix_charges set status=case when p_approve then 'approved' else 'cancelled' end,
    approved_by=auth.uid(),approved_at=clock_timestamp() where id=c.id;
  return true;
end; $$;
create function public.mary_pix_request(p_customer uuid,p_obligation uuid,p_due date,p_key uuid) returns uuid
language sql security invoker set search_path='' as $$select proguard_private.mary_pix_request(p_customer,p_obligation,p_due,p_key);$$;
create function public.mary_pix_review(p_charge uuid,p_approve boolean) returns boolean
language sql security invoker set search_path='' as $$select proguard_private.mary_pix_review(p_charge,p_approve);$$;
revoke all on function proguard_private.mary_pix_request(uuid,uuid,date,uuid),public.mary_pix_request(uuid,uuid,date,uuid),
  proguard_private.mary_pix_review(uuid,boolean),public.mary_pix_review(uuid,boolean)
  from public,anon,authenticated,service_role;
grant execute on function proguard_private.mary_pix_request(uuid,uuid,date,uuid),public.mary_pix_request(uuid,uuid,date,uuid),
  proguard_private.mary_pix_review(uuid,boolean),public.mary_pix_review(uuid,boolean) to authenticated;

-- All worker primitives are private invoker functions without API grants.
create function proguard_private.mary_pix_expire(p_mode text) returns integer
language plpgsql security invoker set search_path='' as $$
declare c proguard_private.mary_pix_charges%rowtype; i integer:=0;
begin
  for c in select * from proguard_private.mary_pix_charges where mode=p_mode
      and status in ('draft','approved','pending','creating')
      and (due_date<(clock_timestamp() at time zone 'America/Fortaleza')::date
        or hold_until<=clock_timestamp() or (status='approved' and approved_at<clock_timestamp()-interval '30 minutes')
        or (status='creating' and lease_until<=clock_timestamp()))
      order by requested_at,id limit 100 for update skip locked loop
    update proguard_private.mary_pix_charges set
      status=case when c.status='creating' then 'uncertain' when c.status='pending' then 'review_required' else 'cancelled' end,
      lease=null,lease_until=null where id=c.id;
    if c.mode='live' then
      insert into proguard_private.outbox(event_key,aggregate_id,event_type,payload)
        values(c.id::text||':pix_expired',c.id,'finance.pix_expired',
          jsonb_build_object('charge_id',c.id,'customer_id',c.customer_id,'department_id',c.department_id));
    end if;
    i:=i+1;
  end loop;
  return i;
end; $$;

create function proguard_private.mary_pix_claim_charge(p_mode text) returns jsonb
language plpgsql security invoker set search_path='' as $$
declare c proguard_private.mary_pix_charges%rowtype; l uuid:=gen_random_uuid();
begin
  perform proguard_private.mary_pix_expire(p_mode);
  for c in select * from proguard_private.mary_pix_charges where mode=p_mode and status='approved'
      order by approved_at,id limit 10 for update skip locked loop
    if c.approved_at not between clock_timestamp()-interval '30 minutes' and clock_timestamp()
      or not proguard_private.mary_pix_current(c.id) then
      update proguard_private.mary_pix_charges set status='cancelled' where id=c.id;
      continue;
    end if;
    update proguard_private.mary_pix_charges set status='creating',lease=l,lease_until=clock_timestamp()+interval '2 minutes'
      where id=c.id;
    return jsonb_build_object('id',c.id,'lease',l,'mode',c.mode,'customer_id',c.provider_customer,
      'amount_minor',c.amount_minor,'due_date',c.due_date,'approved',true);
  end loop;
  return null;
end; $$;

create function proguard_private.mary_pix_finish_charge(p_mode text,p_charge uuid,p_lease uuid,p_provider text)
returns boolean language plpgsql security invoker set search_path='' as $$
declare c proguard_private.mary_pix_charges%rowtype;
begin
  select * into c from proguard_private.mary_pix_charges where id=p_charge and mode=p_mode and status='creating'
    and lease=p_lease and lease_until>clock_timestamp() for update;
  if not found then return false; end if;
  update proguard_private.mary_pix_charges set status=case when p_provider is null then 'uncertain'
      when proguard_private.mary_pix_current(c.id) then 'pending' else 'review_required' end,
    provider_payment_id=p_provider,lease=null,lease_until=null where id=c.id;
  return true;
end; $$;

create function proguard_private.mary_pix_read(p_mode text,p_thread uuid,p_obligation uuid,p_statement boolean)
returns jsonb language plpgsql stable security invoker set search_path='' as $$
declare customer uuid:=proguard_private.mary_finance_identity(p_thread,p_mode);
  a proguard_private.mary_pix_accounts%rowtype; c proguard_private.mary_pix_charges%rowtype;
  s jsonb; v jsonb; job jsonb;
begin
  if customer is null then raise exception 'Disclosure unavailable' using errcode='42501'; end if;
  select * into a from proguard_private.mary_pix_accounts where customer_id=customer and mode=p_mode;
  s:=proguard_private.mary_finance_snapshot(customer,a.department_id,p_obligation);
  if (s->>'complete')::boolean is not true or proguard_private.mary_finance_clearance(customer,a.department_id)='unknown' then
    raise exception 'Account requires review' using errcode='23514';
  end if;
  if p_statement then
    return jsonb_build_object('currency','BRL','items',s->'items','total_minor',s->'total_minor');
  end if;
  if (s->>'total_minor')::bigint>0 then
    select * into c from proguard_private.mary_pix_charges
      where mode=p_mode and customer_id=customer and department_id=a.department_id and status='pending'
        and single_obligation is not distinct from p_obligation;
    if not found or not proguard_private.mary_pix_current(c.id) then
      raise exception 'Approved charge unavailable' using errcode='23514';
    end if;
    job:=jsonb_build_object('id',c.id,'mode',c.mode,'customer_id',a.provider_customer,
      'approved',true,'provider_payment_id',c.provider_payment_id,'due_date',c.due_date,
      'amount_minor',c.amount_minor,'allocations',s->'allocations','hold_until',c.hold_until);
  end if;
  select coalesce(jsonb_agg(item||jsonb_build_object('customer_id',a.provider_customer)),'[]') into v
    from jsonb_array_elements(s->'items') item;
  return jsonb_build_object('thread',p_thread,'customer_id',a.provider_customer,'authorized',true,
    'complete',true,'items',v,'job',job);
end; $$;
revoke all on function proguard_private.mary_pix_read(text,uuid,uuid,boolean),proguard_private.mary_pix_expire(text),
  proguard_private.mary_pix_claim_charge(text),proguard_private.mary_pix_finish_charge(text,uuid,uuid,text)
  from public,anon,authenticated,service_role;
commit;
