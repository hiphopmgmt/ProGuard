-- M16. Internal-only source of truth. No policy, provider account or disclosure
-- is provisioned. Human links and approved service sources retain provenance.
begin;
set local lock_timeout = '3s';

create table proguard_private.mary_receivable_links (
  id uuid primary key default gen_random_uuid(),
  obligation_id uuid not null references public.finance_obligations(id),
  customer_id uuid not null references public.customers(id),
  department_id uuid not null references public.departments(id),
  evidence_ref text not null check (char_length(trim(evidence_ref)) between 3 and 160),
  proposed_by uuid not null,
  proposed_at timestamptz not null default clock_timestamp(),
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  reviewed_by uuid,
  reviewed_at timestamptz,
  check ((status='pending' and reviewed_by is null and reviewed_at is null)
    or (status<>'pending' and reviewed_by is not null and reviewed_by<>proposed_by and reviewed_at is not null))
);
create unique index mary_receivable_owner on proguard_private.mary_receivable_links(obligation_id)
  where status in ('pending','approved');
create index mary_receivable_customer on proguard_private.mary_receivable_links(customer_id);
create index mary_receivable_department on proguard_private.mary_receivable_links(department_id,status);
alter table proguard_private.mary_receivable_links enable row level security;
revoke all on proguard_private.mary_receivable_links from public,anon,authenticated,service_role;

-- Only a separately authorized provisioning process may establish a mapping.
-- A sandbox mapping requires a synthetic account in a disposable deployment.
create table proguard_private.mary_pix_accounts (
  customer_id uuid primary key references public.customers(id),
  department_id uuid not null references public.departments(id),
  mode text not null check (mode in ('sandbox','live')),
  provider_customer text not null check (provider_customer ~ '^cus_[A-Za-z0-9_-]{1,100}$'),
  policy_ref text not null check (char_length(trim(policy_ref)) between 3 and 160),
  approved_by uuid not null,
  approved_at timestamptz not null default clock_timestamp(),
  valid_until timestamptz not null,
  disclosure_enabled boolean not null default false,
  live_enabled boolean not null default false check (mode='live' or not live_enabled),
  revoked_at timestamptz,
  unique(mode,provider_customer),
  check(valid_until>approved_at)
);
create index mary_pix_accounts_dept on proguard_private.mary_pix_accounts(department_id);
alter table proguard_private.mary_pix_accounts enable row level security;
revoke all on proguard_private.mary_pix_accounts from public,anon,authenticated,service_role;

-- staff-only RPCs call this helper from private SECURITY DEFINER functions.
create function proguard_private.mary_finance_department(p_customer uuid) returns uuid
language plpgsql stable security invoker set search_path='' as $$
declare d uuid;
begin
  select c.department_id into d from public.customers c where c.id=p_customer and c.archived_at is null;
  if d is null or auth.uid() is null or public.can_access_finance(d) is not true then
    raise exception 'Finance access denied' using errcode='42501';
  end if;
  return d;
end; $$;
revoke all on function proguard_private.mary_finance_department(uuid) from public,anon,authenticated,service_role;

create function proguard_private.mary_finance_member(p_actor uuid,p_department uuid) returns boolean
language sql stable security invoker set search_path='' as $$
  select exists(select 1 from public.memberships m where m.user_id=p_actor and m.active
    and (m.role='admin' or (m.role='finance' and m.department_id=p_department)));
$$;
revoke all on function proguard_private.mary_finance_member(uuid,uuid) from public,anon,authenticated,service_role;

-- Booking terms and vessel links are authoritative, but must agree with one
-- another and with any separately reviewed direct assignment. Never infer
-- ownership from a name, phone, text field or chat-supplied customer ID.
create view proguard_private.mary_receivables with (security_invoker=true) as
with source as (
  select o.id,o.department_id,o.amount_minor,o.currency,o.due_date,
    coalesce(b.customer_id,v.owner_id,l.customer_id) owner_id,
    b.customer_id booking_owner,v.owner_id vessel_owner,l.customer_id assigned_owner,
    coalesce(m.paid,0)::bigint paid_minor,
    b.id booking_id,case when t.booking_id is not null then least(b.hold_expires_at,b.service_start) end hold_until,
    (d.status='approved' and d.reviewed_by=o.approved_by and d.created_by<>o.approved_by
      and d.amount_minor=o.amount_minor and d.currency=o.currency and d.direction=o.direction
      and d.department_id=o.department_id
      and (v.id is null or v.department_id=o.department_id)
      and (l.id is null or l.department_id=o.department_id)
      and not (t.booking_id is not null and onsite.booking_id is not null)
      and (b.id is null or (b.department_id=o.department_id
        and coalesce(t.required_minor,onsite.total_minor)=o.amount_minor))) source_ok,
    (coalesce(m.consistent,true) and coalesce(m.paid,0)<=o.amount_minor
      and not exists(select 1 from public.finance_settlement_requests r
                     where r.obligation_id=o.id and r.status='pending')
      and not exists(select 1 from proguard_private.payment_checkouts x
                     where x.obligation_id=o.id and x.status not in ('cancelled','expired')
                       and not (x.status='paid' and x.settlement_id is not null and m.paid=o.amount_minor
                         and exists(select 1 from public.finance_cash_movements y
                           where y.settlement_id=x.settlement_id and y.obligation_id=o.id)))
      and (b.id is null or m.paid=o.amount_minor
        or (onsite.booking_id is not null and b.status in ('CONFIRMED','CHECKED_IN','IN_PROGRESS','COMPLETED'))
        or (t.booking_id is not null and b.status='PENDING_PAYMENT'
        and least(b.service_start,b.hold_expires_at)>clock_timestamp()
        and exists(select 1 from proguard_private.booking_allocations ba
          where ba.booking_id=b.id and ba.reason='booking' and ba.blocks)))) ledger_ok
  from public.finance_obligations o
  join public.finance_drafts d on d.id=o.draft_id
  left join proguard_private.booking_payment_terms t on t.draft_id=o.draft_id
  left join proguard_private.mary_onsite_terms onsite on onsite.draft_id=o.draft_id
  left join proguard_private.bookings b on b.id=coalesce(t.booking_id,onsite.booking_id)
  left join proguard_private.nautical_finance_links n on n.obligation_id=o.id
  left join proguard_private.nautical_vessels v on v.id=n.vessel_id
  left join proguard_private.mary_receivable_links l on l.obligation_id=o.id and l.status='approved'
  left join lateral (
    select sum(cm.amount_minor) paid,
      bool_and((cm.department_id=o.department_id and cm.currency=o.currency
        and cm.direction=o.direction and r.status='verified' and r.obligation_id=o.id
        and cm.department_id=r.department_id and cm.amount_minor=r.amount_minor
        and cm.settlement_date=r.settlement_date and cm.verified_by=r.reviewed_by
        and r.created_by<>cm.verified_by) is true) consistent
    from public.finance_cash_movements cm
    join public.finance_settlement_requests r on r.id=cm.settlement_id
    where cm.obligation_id=o.id
  ) m on true
  where o.direction='receivable' and o.currency='BRL'
), validated as (
  select s.*,c.id customer_id from source s
  left join public.customers c on c.id=s.owner_id and c.department_id=s.department_id
    and c.archived_at is null and s.source_ok
    and (s.booking_owner is null or s.booking_owner=c.id)
    and (s.vessel_owner is null or s.vessel_owner=c.id)
    and (s.assigned_owner is null or s.assigned_owner=c.id)
)
select id,department_id,customer_id,amount_minor,paid_minor,currency,due_date,booking_id,hold_until,
       (customer_id is not null and ledger_ok is true) eligible
from validated;
revoke all on proguard_private.mary_receivables from public,anon,authenticated,service_role;

create function proguard_private.mary_receivable_link(p_customer uuid,p_obligation uuid,p_evidence text)
returns uuid language plpgsql security definer set search_path='' as $$
declare d uuid:=proguard_private.mary_finance_department(p_customer);
  l proguard_private.mary_receivable_links%rowtype;
begin
  if p_evidence is null or char_length(trim(p_evidence)) not between 3 and 160 then
    raise exception 'Invalid evidence' using errcode='22023';
  end if;
  perform 1 from public.finance_obligations o where o.id=p_obligation and o.department_id=d and o.direction='receivable' for update;
  if not found then raise exception 'Finance access denied' using errcode='42501'; end if;
  select * into l from proguard_private.mary_receivable_links
    where obligation_id=p_obligation and status in ('pending','approved');
  if found then
    if (l.proposed_by,l.customer_id,l.evidence_ref) is distinct from (auth.uid(),p_customer,trim(p_evidence)) then
      raise exception 'Conflicting assignment' using errcode='23505';
    end if;
    return l.id;
  end if;
  if exists(select 1 from proguard_private.nautical_finance_links where obligation_id=p_obligation)
    or exists(select 1 from proguard_private.booking_payment_terms t join public.finance_obligations o
      on o.draft_id=t.draft_id where o.id=p_obligation)
    or exists(select 1 from proguard_private.mary_onsite_terms t join public.finance_obligations o
      on o.draft_id=t.draft_id where o.id=p_obligation) then
    raise exception 'Owner defined by service' using errcode='23514';
  end if;
  insert into proguard_private.mary_receivable_links(obligation_id,customer_id,department_id,evidence_ref,proposed_by)
    values(p_obligation,p_customer,d,trim(p_evidence),auth.uid()) returning * into l;
  insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation)
    values(auth.uid(),l.id,'receivable_link','proposed');
  return l.id;
end; $$;

create function proguard_private.mary_receivable_review(p_link uuid,p_approve boolean)
returns boolean language plpgsql security definer set search_path='' as $$
declare l proguard_private.mary_receivable_links%rowtype;
begin
  select * into l from proguard_private.mary_receivable_links where id=p_link for update;
  if not found or auth.uid() is null or l.proposed_by=auth.uid() or not public.can_access_finance(l.department_id) then
    raise exception 'Independent review required' using errcode='42501';
  end if;
  if p_approve is null then raise exception 'Decision required' using errcode='22023'; end if;
  if l.status<>'pending' then
    return l.reviewed_by=auth.uid() and (l.status='approved')=p_approve;
  end if;
  perform 1 from public.finance_obligations where id=l.obligation_id and department_id=l.department_id for update;
  if p_approve and (not found or not proguard_private.mary_finance_member(l.proposed_by,l.department_id)
    or proguard_private.mary_finance_department(l.customer_id)<>l.department_id
    or exists(select 1 from proguard_private.nautical_finance_links where obligation_id=l.obligation_id)
    or exists(select 1 from proguard_private.booking_payment_terms t join public.finance_obligations o
      on o.draft_id=t.draft_id where o.id=l.obligation_id)
    or exists(select 1 from proguard_private.mary_onsite_terms t join public.finance_obligations o
      on o.draft_id=t.draft_id where o.id=l.obligation_id)) then
    raise exception 'Invalid assignment' using errcode='23514';
  end if;
  update proguard_private.mary_receivable_links set reviewed_by=auth.uid(),reviewed_at=clock_timestamp(),
    status=case when p_approve then 'approved' else 'rejected' end where id=l.id returning * into l;
  insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation)
    values(auth.uid(),l.id,'receivable_link',l.status);
  return true;
end; $$;

create function public.mary_receivable_link(p_customer uuid,p_obligation uuid,p_evidence text) returns uuid
language sql security invoker set search_path='' as $$select proguard_private.mary_receivable_link(p_customer,p_obligation,p_evidence);$$;
create function public.mary_receivable_review(p_link uuid,p_approve boolean) returns boolean
language sql security invoker set search_path='' as $$select proguard_private.mary_receivable_review(p_link,p_approve);$$;
revoke all on function proguard_private.mary_receivable_link(uuid,uuid,text),public.mary_receivable_link(uuid,uuid,text),
  proguard_private.mary_receivable_review(uuid,boolean),public.mary_receivable_review(uuid,boolean)
  from public,anon,authenticated,service_role;
grant execute on function proguard_private.mary_receivable_link(uuid,uuid,text),public.mary_receivable_link(uuid,uuid,text),
  proguard_private.mary_receivable_review(uuid,boolean),public.mary_receivable_review(uuid,boolean) to authenticated;

-- Snapshot from a single SQL statement. Incomplete mapping cannot return a
-- misleading partial total. All amounts use integer BRL cents.
create function proguard_private.mary_finance_snapshot(p_customer uuid,p_department uuid,p_obligation uuid)
returns jsonb language sql stable security invoker set search_path='' as $$
  with scoped as materialized (
    select * from proguard_private.mary_receivables r where r.department_id=p_department
      and (r.customer_id=p_customer or (r.customer_id is null and r.amount_minor<>r.paid_minor))
  ), target as (
    select * from scoped where customer_id=p_customer and (p_obligation is null or id=p_obligation)
  ), totals as (
    select coalesce(sum(amount_minor-paid_minor),0) total,
      min(hold_until) filter (where amount_minor>paid_minor) hold_until,
      coalesce(jsonb_agg(jsonb_build_object('id',id,'currency',currency,'amount_minor',amount_minor,
        'paid_minor',paid_minor,'due_date',due_date) order by id),'[]') items,
      coalesce(jsonb_agg(jsonb_build_array(id,amount_minor-paid_minor) order by id)
        filter (where amount_minor>paid_minor),'[]') allocations from target
  )
  select case when not exists(select 1 from public.customers c where c.id=p_customer
      and c.department_id=p_department and c.archived_at is null)
    or exists(select 1 from scoped where eligible is not true)
    or (p_obligation is not null and not exists(select 1 from target))
    or total not between 0 and 9007199254740991
  then jsonb_build_object('complete',false,'items','[]'::jsonb,'total_minor',null)
  else jsonb_build_object('complete',true,'items',items,'allocations',allocations,'total_minor',total,'hold_until',hold_until)
  end from totals;
$$;
revoke all on function proguard_private.mary_finance_snapshot(uuid,uuid,uuid) from public,anon,authenticated,service_role;

create function proguard_private.mary_finance_account(p_customer uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare d uuid:=proguard_private.mary_finance_department(p_customer);
begin
  return proguard_private.mary_finance_snapshot(p_customer,d,null)-'allocations';
end; $$;
create function public.mary_finance_account(p_customer uuid) returns jsonb
language sql stable security invoker set search_path='' as $$select proguard_private.mary_finance_account(p_customer);$$;
revoke all on function proguard_private.mary_finance_account(uuid),public.mary_finance_account(uuid) from public,anon,authenticated,service_role;
grant execute on function proguard_private.mary_finance_account(uuid),public.mary_finance_account(uuid) to authenticated;

-- Channel callers never supply an actor, provider customer or receivable value.
create function proguard_private.mary_finance_identity(p_thread uuid,p_mode text) returns uuid
language plpgsql stable security invoker set search_path='' as $$
declare actor uuid:=proguard_private.mary_verified_customer(p_thread);
begin
  return (select actor from proguard_private.mary_threads t
    join proguard_private.mary_pix_accounts a on a.customer_id=actor and a.department_id=t.department_id
    join proguard_private.mary_customer_consents c on c.customer_id=actor and c.channel=t.channel
    where t.id=p_thread and t.state='review_only' and t.channel='whatsapp'
      and a.mode=p_mode and (a.mode='sandbox' or a.live_enabled) and a.disclosure_enabled and a.revoked_at is null
      and a.approved_at<=clock_timestamp() and a.valid_until>clock_timestamp()
      and proguard_private.mary_finance_member(a.approved_by,a.department_id)
      and c.purpose='service_updates' and c.status='granted' and c.expires_at>clock_timestamp());
end; $$;
create function proguard_private.mary_finance_disclosure(p_thread uuid) returns boolean
language sql stable security invoker set search_path='' as $$
  select proguard_private.mary_finance_identity(p_thread,'live') is not null;
$$;
revoke all on function proguard_private.mary_finance_identity(uuid,text),proguard_private.mary_finance_disclosure(uuid)
  from public,anon,authenticated,service_role;
commit;
