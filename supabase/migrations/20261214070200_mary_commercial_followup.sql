-- A reviewed intent to reconnect. No contact details, free text or amounts in outbox.
begin;
create table proguard_private.mary_commercial_requests(
 id uuid primary key default gen_random_uuid(), actor uuid not null, request_key uuid not null,
 opportunity_id uuid not null references public.sales_opportunities(id),
 version integer not null, thread_id uuid not null references proguard_private.mary_threads(id),
 subscription uuid not null, kind text not null check(kind in ('mary.commercial.followup','mary.commercial.reactivation')),
 requested_at timestamptz not null default clock_timestamp(),
 unique(actor,request_key),unique(opportunity_id,version)
);
alter table proguard_private.mary_commercial_requests enable row level security;
revoke all on proguard_private.mary_commercial_requests from public,anon,authenticated,service_role;
create function proguard_private.mary_commercial_eligible(p_opportunity uuid,p_thread uuid,p_version integer,p_kind text)
returns boolean language sql stable set search_path='' as $$
 select exists(
  select from proguard_private.mary_commercial_requests r
  join public.sales_opportunities o on o.id=r.opportunity_id and o.version=r.version
  join public.memberships m on m.user_id=r.actor and m.active and (m.role='admin' or (m.role='manager' and m.department_id=o.department_id))
  join proguard_private.mary_threads t on t.id=r.thread_id and t.department_id=o.department_id
  where (r.opportunity_id,r.thread_id,r.version,r.kind)=(p_opportunity,p_thread,p_version,p_kind)
    and (r.requested_at at time zone 'America/Fortaleza')::date=(now() at time zone 'America/Fortaleza')::date
    and ((p_kind='mary.commercial.followup' and o.stage in ('qualified','proposal','negotiation')
       and o.next_followup=(now() at time zone 'America/Fortaleza')::date)
     or (p_kind='mary.commercial.reactivation' and o.stage='lost'))
    and proguard_private.mary_dispatch_opted_in(t.id,o.customer_id,r.subscription,'commercial')
    and not exists(select from proguard_private.channel_inbox i
     where (i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref,i.department_id)=
       (t.channel,t.account_ref,t.recipient_ref,t.sender_ref,t.department_id) and i.received_at>r.requested_at)
 );
$$;
revoke all on function proguard_private.mary_commercial_eligible(uuid,uuid,integer,text) from public,anon,authenticated,service_role;

create function proguard_private.request_mary_followup(p_opportunity uuid,p_version integer,p_thread uuid,p_kind text,p_key uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare o public.sales_opportunities%rowtype; r proguard_private.mary_commercial_requests%rowtype; subscription_id uuid;
begin
 if auth.uid() is null or auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'Manager MFA required' using errcode='42501';end if;
 select * into o from public.sales_opportunities where id=p_opportunity for update;
 if not found or not public.can_manage_catalog(o.department_id) then raise exception 'Access denied' using errcode='42501'; end if;
 select * into r from proguard_private.mary_commercial_requests where actor=auth.uid() and request_key=p_key;
 if found then
  if (r.opportunity_id,r.version,r.thread_id,r.kind) is distinct from (p_opportunity,p_version,p_thread,p_kind) then
   raise exception 'Idempotency conflict' using errcode='23505';
  end if;
  return r.id;
 end if;
 select revision into subscription_id from proguard_private.mary_delivery_subscriptions
 where thread_id=p_thread and proguard_private.mary_verified_customer(p_thread)=o.customer_id;
 if not found or o.version is distinct from p_version or p_key is null then
  raise exception 'Check current opportunity and linked subscription' using errcode='23514';
 end if;
 insert into proguard_private.mary_commercial_requests(actor,request_key,opportunity_id,version,thread_id,subscription,kind)
 values(auth.uid(),p_key,o.id,p_version,p_thread,subscription_id,p_kind) returning * into r;
 if not proguard_private.mary_commercial_eligible(o.id,p_thread,p_version,p_kind) then
  raise exception 'Ineligible follow-up' using errcode='23514';
 end if;
 insert into proguard_private.outbox(event_key,event_type,aggregate_id,payload)
 values('commercial.'||r.id,p_kind,o.id,jsonb_build_object('thread_id',p_thread,'department_id',o.department_id,'version',o.version,'customer_id',o.customer_id));
 return r.id;
end; $$;
create function public.request_mary_followup(p_opportunity uuid,p_version integer,p_thread uuid,p_kind text,p_key uuid)
returns uuid language sql security invoker set search_path='' as $$
 select proguard_private.request_mary_followup(p_opportunity,p_version,p_thread,p_kind,p_key)
$$;
revoke all on function proguard_private.request_mary_followup(uuid,integer,uuid,text,uuid),public.request_mary_followup(uuid,integer,uuid,text,uuid) from public,anon,authenticated,service_role;
grant execute on function proguard_private.request_mary_followup(uuid,integer,uuid,text,uuid),public.request_mary_followup(uuid,integer,uuid,text,uuid) to authenticated;
commit;
