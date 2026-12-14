-- M03. Internal predicates for customer requests. No contact search, name
-- matching, staff privileges or outbound authorization are granted by them.
begin;

create function proguard_private.mary_verified_customer(p_thread uuid)
returns uuid language sql stable security invoker set search_path='' as $$
  select c.id
  from proguard_private.mary_threads t
  join proguard_private.meta_channel_accounts a
    on (a.channel,a.provider_account_id,a.provider_recipient_id,a.department_id)
       =(t.channel,t.account_ref,t.recipient_ref,t.department_id) and a.active
  join proguard_private.mary_customer_links l on l.thread_id=t.id
    and l.state='verified' and l.closed_at is null
    and l.verified_at<=clock_timestamp() and l.expires_at>clock_timestamp()
  join public.customers c on c.id=l.customer_id
    and c.department_id=t.department_id and c.archived_at is null
  where t.id=p_thread and t.state='review_only'
    and not exists (
      select from proguard_private.meta_contact_blocks b
      where (b.channel,b.account_ref,b.recipient_ref,b.sender_ref)
           =(t.channel,t.account_ref,t.recipient_ref,t.sender_ref))
    and not exists (
      select from proguard_private.mary_privacy_requests r
      where r.customer_id=c.id and r.kind in ('deletion','anonymization','restriction'))
$$;
revoke all on function proguard_private.mary_verified_customer(uuid)
  from public,anon,authenticated,service_role;

-- Delegation is for the named vessel and the explicitly documented rights
-- only. Bind to both verified links, so a new number/controller must re-enroll.
create table proguard_private.mary_vessel_delegations (
  id uuid primary key,
  vessel_id uuid not null references proguard_private.nautical_vessels(id),
  owner_id uuid not null references public.customers(id),
  delegate_id uuid not null references public.customers(id),
  owner_link uuid not null references proguard_private.mary_customer_links(id),
  delegate_link uuid not null references proguard_private.mary_customer_links(id),
  rights text[] not null check (
    cardinality(rights)>=1 and cardinality(rights)<=4 and array_ndims(rights)=1
    and array_position(rights,null) is null
    and rights <@ array['view','launch','fuel','return']::text[]),
  evidence_ref text not null check (char_length(btrim(evidence_ref)) between 3 and 160),
  approved_by uuid not null references auth.users(id),
  approved_at timestamptz not null default clock_timestamp(),
  expires_at timestamptz not null,
  invalidated_at timestamptz,
  revoked_at timestamptz,
  revoked_by uuid references auth.users(id),
  revocation_ref text,
  check (owner_id<>delegate_id and owner_link<>delegate_link),
  check (isfinite(expires_at) and expires_at>approved_at),
  check ((revoked_at is null and revoked_by is null and revocation_ref is null) or
    (revoked_at is not null and revoked_by is not null and revocation_ref is not null
     and char_length(btrim(revocation_ref)) between 3 and 160))
);
alter table proguard_private.mary_vessel_delegations enable row level security;
revoke all on proguard_private.mary_vessel_delegations from public,anon,authenticated,service_role;
create index mary_vessel_delegations_lookup on proguard_private.mary_vessel_delegations
  (vessel_id,delegate_id) where revoked_at is null;
create index mary_vessel_delegations_vessel on proguard_private.mary_vessel_delegations(vessel_id);
create index mary_vessel_delegations_owner on proguard_private.mary_vessel_delegations(owner_id);
create index mary_vessel_delegations_delegate on proguard_private.mary_vessel_delegations(delegate_id);
create index mary_vessel_delegations_owner_link on proguard_private.mary_vessel_delegations(owner_link);
create index mary_vessel_delegations_delegate_link on proguard_private.mary_vessel_delegations(delegate_link);
create index mary_vessel_delegations_approved on proguard_private.mary_vessel_delegations(approved_by);
create index mary_vessel_delegations_revoked on proguard_private.mary_vessel_delegations(revoked_by);

-- A sale invalidates grants even if the previous owner later buys the vessel back.
create function proguard_private.mary_invalidate_delegations()
returns trigger language plpgsql security invoker set search_path='' as $$
begin
  with invalidated as (
    update proguard_private.mary_vessel_delegations set invalidated_at=clock_timestamp()
    where vessel_id=new.id and revoked_at is null and invalidated_at is null
    returning id
  ) insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation)
      select auth.uid(),id,'mary_vessel_delegation','owner_changed' from invalidated;
  return new;
end;
$$;
revoke all on function proguard_private.mary_invalidate_delegations() from public,anon,authenticated,service_role;
create trigger mary_invalidate_delegations after update of owner_id,department_id
on proguard_private.nautical_vessels for each row
when (new.owner_id is distinct from old.owner_id or new.department_id is distinct from old.department_id)
execute function proguard_private.mary_invalidate_delegations();

create function proguard_private.mary_vessel_access(p_thread uuid,p_vessel uuid,p_operation text)
returns boolean language sql stable security invoker set search_path='' as $$
  select exists (
    select from proguard_private.nautical_vessels v
    join public.customers owner on owner.id=v.owner_id
      and owner.department_id=v.department_id and owner.archived_at is null
    join proguard_private.mary_threads t on t.id=p_thread and t.department_id=v.department_id
    join proguard_private.mary_customer_links caller on caller.thread_id=t.id
      and caller.state='verified' and caller.customer_id=proguard_private.mary_verified_customer(t.id)
    where v.id=p_vessel and p_operation in ('view','launch','fuel','return')
      and (caller.customer_id=owner.id or exists (
        select from proguard_private.mary_vessel_delegations d
        join proguard_private.mary_customer_links approver on approver.id=d.owner_link
        join proguard_private.mary_threads ot on ot.id=approver.thread_id
          and (ot.channel,ot.account_ref,ot.recipient_ref,ot.department_id)
             =(t.channel,t.account_ref,t.recipient_ref,t.department_id)
        where d.vessel_id=v.id and d.owner_id=owner.id
          and d.delegate_id=caller.customer_id and d.delegate_link=caller.id
          and d.revoked_at is null and d.invalidated_at is null and d.expires_at>clock_timestamp()
          and p_operation=any(d.rights)
          and approver.state='verified'
          and proguard_private.mary_verified_customer(ot.id)=owner.id
      ))
  )
$$;
revoke all on function proguard_private.mary_vessel_access(uuid,uuid,text)
  from public,anon,authenticated,service_role;

-- Record pre-existing owner authorization only. An administrator with MFA
-- references the evidence. A chat message cannot create or extend authority.
create function proguard_private.mary_record_delegation(
  p_id uuid,p_vessel uuid,p_owner_thread uuid,p_delegate_thread uuid,
  p_rights text[],p_expires_at timestamptz,p_evidence text
) returns uuid language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=auth.uid();
  v proguard_private.nautical_vessels%rowtype;
  previous proguard_private.mary_vessel_delegations%rowtype;
  owner_link_id uuid;
  delegate_link_id uuid;
  delegate_customer uuid;
  sorted_rights text[];
begin
  if actor is null or not proguard_private.ops_is_admin() then
    raise exception 'Admin MFA required' using errcode='42501';
  end if;
  if p_id is null or p_vessel is null or p_owner_thread is null or p_delegate_thread is null
     or p_owner_thread=p_delegate_thread or p_evidence is null
     or char_length(btrim(p_evidence)) not between 3 and 160 or p_evidence ~ '[[:cntrl:]]'
     or p_rights is null or cardinality(p_rights) not between 1 and 4
     or array_ndims(p_rights)<>1 or p_expires_at is null or not isfinite(p_expires_at)
  then raise exception 'Invalid delegation' using errcode='22023'; end if;
  select array_agg(distinct op order by op) into sorted_rights from unnest(p_rights) op;
  if not (sorted_rights <@ array['view','launch','fuel','return']::text[])
    or array_position(sorted_rights,null) is not null
    or cardinality(sorted_rights)<>cardinality(p_rights) then
    raise exception 'Invalid rights' using errcode='22023';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('vessel-delegation:'||p_id,0));
  perform 1 from proguard_private.mary_threads where id in (p_owner_thread,p_delegate_thread) order by id for update;
  select * into v from proguard_private.nautical_vessels where id=p_vessel for update;
  if not found or proguard_private.mary_verified_customer(p_owner_thread) is distinct from v.owner_id then
    raise exception 'Owner verification required' using errcode='42501';
  end if;
  delegate_customer:=proguard_private.mary_verified_customer(p_delegate_thread);
  select l.id,m.id into owner_link_id,delegate_link_id
  from proguard_private.mary_customer_links l
  join proguard_private.mary_threads o on o.id=l.thread_id
  join proguard_private.mary_threads t on
     (o.channel,o.account_ref,o.recipient_ref,o.department_id)
    =(t.channel,t.account_ref,t.recipient_ref,t.department_id) and o.sender_ref<>t.sender_ref
  join proguard_private.mary_customer_links m on m.thread_id=t.id
  where l.thread_id=p_owner_thread and m.thread_id=p_delegate_thread
    and l.state='verified' and m.state='verified'
    and l.customer_id=v.owner_id and m.customer_id=delegate_customer and m.customer_id<>v.owner_id
    and v.department_id=o.department_id and p_expires_at<=least(l.expires_at,m.expires_at)
  for update of l,m;
  if not found then raise exception 'Verified same-scope identities required' using errcode='42501'; end if;
  select * into previous from proguard_private.mary_vessel_delegations where id=p_id;
  if found then
    if (previous.vessel_id,previous.owner_link,previous.delegate_link,previous.rights,
        previous.approved_by,previous.expires_at,previous.evidence_ref)
      is distinct from (v.id,owner_link_id,delegate_link_id,sorted_rights,actor,p_expires_at,btrim(p_evidence))
    then raise exception 'Delegation conflict' using errcode='23505'; end if;
    return previous.id;
  end if;
  if p_expires_at<=clock_timestamp() then raise exception 'Expiry required' using errcode='22023'; end if;
  if exists(select from proguard_private.mary_vessel_delegations
    where vessel_id=v.id and delegate_link=delegate_link_id and owner_link=owner_link_id
      and revoked_at is null and invalidated_at is null and expires_at>clock_timestamp() and rights && sorted_rights)
  then raise exception 'Revoke previous delegation before extending rights' using errcode='23505'; end if;
  insert into proguard_private.mary_vessel_delegations(
    id,vessel_id,owner_id,delegate_id,owner_link,delegate_link,rights,approved_by,expires_at,evidence_ref)
  values(p_id,v.id,v.owner_id,delegate_customer,owner_link_id,delegate_link_id,
    sorted_rights,actor,p_expires_at,btrim(p_evidence));
  insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation)
    values(actor,p_id,'mary_vessel_delegation','record');
  return p_id;
end;
$$;

create function proguard_private.mary_revoke_delegation(p_id uuid,p_evidence text)
returns boolean language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid();
begin
  if actor is null or not proguard_private.ops_is_admin() then
    raise exception 'Admin MFA required' using errcode='42501';
  end if;
  if p_id is null or p_evidence is null or char_length(btrim(p_evidence)) not between 3 and 160
     or p_evidence ~ '[[:cntrl:]]' then raise exception 'Invalid revocation' using errcode='22023'; end if;
  perform pg_advisory_xact_lock(hashtextextended('vessel-delegation:'||p_id,0));
  update proguard_private.mary_vessel_delegations
  set revoked_at=clock_timestamp(),revoked_by=actor,revocation_ref=btrim(p_evidence)
  where id=p_id and revoked_at is null;
  if found then
    insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation)
      values(actor,p_id,'mary_vessel_delegation','revoke');
    return true;
  end if;
  return exists(select from proguard_private.mary_vessel_delegations where id=p_id);
end;
$$;

create function public.mary_record_delegation(
  p_id uuid,p_vessel uuid,p_owner_thread uuid,p_delegate_thread uuid,
  p_rights text[],p_expires_at timestamptz,p_evidence text
) returns uuid language sql security invoker set search_path='' as $$
  select proguard_private.mary_record_delegation(p_id,p_vessel,p_owner_thread,p_delegate_thread,p_rights,p_expires_at,p_evidence)
$$;
create function public.mary_revoke_delegation(p_id uuid,p_evidence text)
returns boolean language sql security invoker set search_path='' as $$
  select proguard_private.mary_revoke_delegation(p_id,p_evidence)
$$;

revoke all on function
  public.mary_record_delegation(uuid,uuid,uuid,uuid,text[],timestamptz,text),
  public.mary_revoke_delegation(uuid,text),
  proguard_private.mary_record_delegation(uuid,uuid,uuid,uuid,text[],timestamptz,text),
  proguard_private.mary_revoke_delegation(uuid,text)
from public,anon,authenticated,service_role;
grant execute on function
  public.mary_record_delegation(uuid,uuid,uuid,uuid,text[],timestamptz,text),
  public.mary_revoke_delegation(uuid,text),
  proguard_private.mary_record_delegation(uuid,uuid,uuid,uuid,text[],timestamptz,text),
  proguard_private.mary_revoke_delegation(uuid,text)
to authenticated;

commit;
