-- M09, M13. A subscription cannot activate a provider. Policies and approved
-- template mappings are deployment-controlled and start empty.
begin;
set local lock_timeout='3s';

create table proguard_private.mary_delivery_policies (
 channel text not null, account_ref text not null, recipient_ref text not null,
 department_id uuid not null references public.departments(id),
 primary key(channel,account_ref,recipient_ref),
 foreign key(channel,account_ref,recipient_ref) references
   proguard_private.meta_channel_accounts(channel,provider_account_id,provider_recipient_id),
 active boolean not null default false,
 timezone text not null check(length(timezone) between 1 and 80),
 open_minute integer not null check(open_minute between 0 and 1439),
 close_minute integer not null check(close_minute between 1 and 1440),
 check(close_minute>open_minute),
 daily_max integer not null check(daily_max between 0 and 100000),
 contact_max integer not null check(contact_max between 0 and 10000),
 gap_seconds integer not null check(gap_seconds between 1 and 86400),
 budget_minor integer not null default 0 check(budget_minor>=0),
 -- Null means unknown cost, never free. Reserve the conservative full cost on
 -- each network attempt, including ambiguous responses, until the rolling day ends.
 text_cost_minor integer check(text_cost_minor>=0),
 template_cost_minor integer check(template_cost_minor>=0),
 approved_by uuid not null,
 evidence_ref text not null check(length(btrim(evidence_ref)) between 3 and 160),
 expires_at timestamptz not null
);
create index mary_policy_department on proguard_private.mary_delivery_policies(department_id);
create table proguard_private.mary_delivery_templates (
 channel text not null check(channel='whatsapp'), account_ref text not null, recipient_ref text not null,
 topic text not null, asset_id uuid not null references proguard_private.meta_send_assets(id),
 primary key(channel,account_ref,recipient_ref,topic),
 foreign key(channel,account_ref,recipient_ref) references
   proguard_private.mary_delivery_policies(channel,account_ref,recipient_ref)
);
create index mary_template_asset on proguard_private.mary_delivery_templates(asset_id);
create table proguard_private.mary_delivery_subscriptions (
 thread_id uuid primary key references proguard_private.mary_threads(id),
 link_id uuid not null references proguard_private.mary_customer_links(id),
 revision uuid not null default gen_random_uuid(),
 categories text[] not null check(cardinality(categories) between 1 and 7 and
   categories <@ array['reminders','operations','documents','maintenance','finance','satisfaction','commercial']::text[]),
 open_minute integer not null check(open_minute between 0 and 1439),
 close_minute integer not null check(close_minute between 1 and 1440 and close_minute>open_minute),
 evidence_ref text not null check(length(btrim(evidence_ref)) between 3 and 160),
 actor_id uuid not null, expires_at timestamptz not null, updated_at timestamptz not null default clock_timestamp()
);
create index mary_subscription_link on proguard_private.mary_delivery_subscriptions(link_id);

-- Immutable source identity and independent per-step idempotency. No raw chat
-- bodies, payment codes, provider tokens or contact numbers in scheduled work.
create table proguard_private.mary_delivery_jobs (
 id uuid primary key default gen_random_uuid(),
 thread_id uuid not null references proguard_private.mary_threads(id),
 customer_id uuid not null references public.customers(id),
 revision uuid not null,
 category text not null check(category in ('reminders','operations','documents','maintenance','finance','satisfaction','commercial')),
 topic text not null check(length(topic) between 1 and 80),
 prompt_id uuid references proguard_private.meta_outbound(id),
 step smallint not null default 0 check(step in (0,5,20,60)),
 event_id uuid references proguard_private.outbox(id),
 entity_id uuid, entity_version text,
 dedup_key text not null unique,
 due_at timestamptz not null, expires_at timestamptz not null check(expires_at>due_at),
 state text not null default 'scheduled' check(state in ('scheduled','sending','accepted','failed','uncertain','cancelled')),
 reason text, created_at timestamptz not null default clock_timestamp(),
 check((category='reminders')=(step<>0) and (step<>0)=(prompt_id is not null))
);
create unique index mary_prompt_step on proguard_private.mary_delivery_jobs(prompt_id,step) where prompt_id is not null;
create index mary_dispatch_due on proguard_private.mary_delivery_jobs(due_at,id) where state='scheduled';
create index mary_dispatch_scope on proguard_private.mary_delivery_jobs(thread_id,state);
create index mary_dispatch_owner on proguard_private.mary_delivery_jobs(customer_id,state);
create index mary_dispatch_event on proguard_private.mary_delivery_jobs(event_id);

alter table proguard_private.meta_outbound
 add column mary_job_id uuid references proguard_private.mary_delivery_jobs(id),
 add column mary_preflight_at timestamptz,
 drop constraint meta_outbound_actor_or_public;
create unique index mary_dispatch_message on proguard_private.meta_outbound(mary_job_id) where mary_job_id is not null;
-- Keep the existing origins mutually exclusive. A scheduled message never
-- impersonates staff or reuses the one-reply-per-inbox key.
alter table proguard_private.meta_outbound add constraint meta_outbound_actor_or_public check(
 (mary_job_id is null and (
   (auto_public_topic is null and auto_proactive_id is null and created_by is not null)
   or (auto_public_topic is not null and auto_proactive_id is null and created_by is null and approved_by is null and auto_knowledge_id is null and kind='text' and inbox_id is not null)
   or (auto_proactive_id is not null and auto_public_topic is null and created_by is null and approved_by is null and auto_knowledge_id is null and kind in ('text','template') and inbox_id is null)
 ))
 or (mary_job_id is not null and auto_public_topic is null and auto_proactive_id is null
     and auto_knowledge_id is null and nautical_direct_vessel_id is null and created_by is null
     and approved_by is null and kind in ('text','template') and inbox_id is null)
);
create table proguard_private.mary_delivery_attempts (
 outbound_id uuid not null references proguard_private.meta_outbound(id),
 attempt integer not null check(attempt between 1 and 3),
 primary key(outbound_id,attempt),
 customer_id uuid not null references public.customers(id),
 channel text not null, account_ref text not null, recipient_ref text not null,
 reserved_minor integer not null check(reserved_minor>=0),
 created_at timestamptz not null default clock_timestamp()
);
create index mary_attempt_quota on proguard_private.mary_delivery_attempts(channel,account_ref,recipient_ref,created_at);
create index mary_attempt_customer on proguard_private.mary_delivery_attempts(customer_id,created_at);

alter table proguard_private.mary_delivery_policies enable row level security;
alter table proguard_private.mary_delivery_templates enable row level security;
alter table proguard_private.mary_delivery_subscriptions enable row level security;
alter table proguard_private.mary_delivery_jobs enable row level security;
alter table proguard_private.mary_delivery_attempts enable row level security;
revoke all on proguard_private.mary_delivery_policies,proguard_private.mary_delivery_templates,
 proguard_private.mary_delivery_subscriptions,proguard_private.mary_delivery_jobs,
 proguard_private.mary_delivery_attempts from public,anon,authenticated,service_role;

-- Private helper, never accepts staff/customer supplied text as an audit field.
create function proguard_private.cancel_mary_dispatch(p_thread uuid,p_reason text)
returns integer language plpgsql set search_path='' as $$
declare n integer;
begin
 if p_reason is null or p_reason not in ('paused','reminders_paused','reply','handoff','preferences',
   'opt_out','payment','expired','closed','identity','privacy','consent','new_prompt','operation') then
   raise exception 'Unknown cancellation' using errcode='22023';
 end if;
 update proguard_private.mary_delivery_jobs j set state='cancelled',reason=p_reason
 where (p_thread is null or j.thread_id=p_thread) and j.state in ('scheduled','sending')
   and (p_reason not in ('reply','reminders_paused','new_prompt','operation','payment','expired','closed')
        or (j.category='reminders' and
          (p_reason not in ('operation','payment','expired','closed') or
           (p_reason='operation' and j.topic like 'launch%') or
           (p_reason in ('payment','expired') and j.topic in ('pix-offer','pix-code','launch-menu','launch-time')) or
           (p_reason='closed' and j.topic in ('boat','jetski','lodging','restaurant','events')))))
   -- Once preflight commits the transport attempt is in flight. Never rewrite
   -- that state to "cancelled" or allow another send.
   and not exists(select from proguard_private.meta_outbound o where o.mary_job_id=j.id
     and o.status='sending' and o.mary_preflight_at is not null);
 get diagnostics n=row_count;
 if n>0 then
   with locked as (
     select o.id from proguard_private.meta_outbound o
       join proguard_private.mary_delivery_jobs j on j.id=o.mary_job_id
     where (p_thread is null or j.thread_id=p_thread) and j.state='cancelled'
       and (o.status='queued' or (o.status='sending' and o.mary_preflight_at is null))
     for update of o skip locked
   ), changed as (
     update proguard_private.meta_outbound o set status='cancelled',error_code='dispatch_cancelled',
       lease=null,lease_until=null from locked l where l.id=o.id returning o.id
   )
   insert into proguard_private.meta_send_audit(outbound_id,operation)
    select id,'dispatch_cancelled' from changed;
 end if;
 return n;
end;$$;

create function proguard_private.mary_delivery_preferences(p_thread uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare t proguard_private.mary_threads%rowtype; sub proguard_private.mary_delivery_subscriptions%rowtype;
 c uuid; tz text;
begin
 select * into t from proguard_private.mary_threads where id=p_thread;
 if auth.uid() is null or not found or not public.can_manage_catalog(t.department_id) then
   raise exception 'Department manager required' using errcode='42501';
 end if;
 c:=proguard_private.mary_verified_customer(t.id);
 select p.timezone into tz from proguard_private.mary_delivery_policies p
 where (p.channel,p.account_ref,p.recipient_ref,p.department_id)
    =(t.channel,t.account_ref,t.recipient_ref,t.department_id) and p.active and p.expires_at>now();
 select s.* into sub from proguard_private.mary_delivery_subscriptions s
 join proguard_private.mary_customer_links l on l.id=s.link_id and l.customer_id=c and l.state='verified'
 where s.thread_id=t.id and s.expires_at>now();
 return jsonb_build_object('categories',coalesce(sub.categories,'{}'::text[]),
   'expires_at',sub.expires_at,'open_minute',sub.open_minute,'close_minute',sub.close_minute,
   'timezone',tz,'configured',tz is not null,'verified',c is not null,
   'consented',exists(select from proguard_private.mary_customer_consents x
     where x.customer_id=c and x.channel=t.channel and x.purpose='service_updates'
       and x.status='granted' and x.expires_at>now()),
   'marketing',exists(select from proguard_private.mary_customer_consents x
     where x.customer_id=c and x.channel=t.channel and x.purpose='marketing'
       and x.status='granted' and x.expires_at>now()));
end;$$;
create function public.mary_delivery_preferences(p_thread uuid)
returns jsonb language sql stable security invoker set search_path='' as $$
 select proguard_private.mary_delivery_preferences(p_thread)
$$;
create function proguard_private.mary_delivery_subscription(
 p_thread uuid,p_categories text[],p_expiry timestamptz,p_evidence text,p_from integer,p_until integer
) returns boolean language plpgsql security definer set search_path='' as $$
declare prefs jsonb; l uuid;
begin
 perform from proguard_private.mary_threads where id=p_thread for update;
 prefs:=proguard_private.mary_delivery_preferences(p_thread);
 if p_categories is null or cardinality(p_categories)>7 or
    cardinality(p_categories)<>(select count(distinct code) from unnest(p_categories) code)
    or (cardinality(p_categories)>0 and array_ndims(p_categories)<>1) then
   raise exception 'Invalid categories' using errcode='22023';
 end if;
 perform proguard_private.cancel_mary_dispatch(p_thread,'preferences');
 if cardinality(p_categories)=0 then
   delete from proguard_private.mary_delivery_subscriptions where thread_id=p_thread;
 else
   if (prefs->>'verified')::boolean is not true or (prefs->>'consented')::boolean is not true
      or (prefs->>'configured')::boolean is not true
      or ('commercial'=any(p_categories) and (prefs->>'marketing')::boolean is not true) then
     raise exception 'Verified contact, opt-in and approved channel required' using errcode='42501';
   end if;
   if p_expiry is null or p_expiry<=clock_timestamp() or p_expiry>clock_timestamp()+interval '365 days'
      or length(trim(coalesce(p_evidence,''))) not between 3 and 160
      or p_from is null or p_until is null or p_from<0 or p_until>1440 or p_until<=p_from then
     raise exception 'Evidence, finite consent and local window required' using errcode='22023';
   end if;
   select id into strict l from proguard_private.mary_customer_links
    where thread_id=p_thread and state='verified' and closed_at is null;
   insert into proguard_private.mary_delivery_subscriptions
      (thread_id,link_id,categories,open_minute,close_minute,evidence_ref,actor_id,expires_at)
     values(p_thread,l,p_categories,p_from,p_until,btrim(p_evidence),auth.uid(),p_expiry)
   on conflict(thread_id) do update set link_id=excluded.link_id,revision=gen_random_uuid(),
     categories=excluded.categories,open_minute=excluded.open_minute,close_minute=excluded.close_minute,
     evidence_ref=excluded.evidence_ref,actor_id=excluded.actor_id,expires_at=excluded.expires_at,updated_at=clock_timestamp();
 end if;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation)
   values(auth.uid(),p_thread,'mary_delivery',case when cardinality(p_categories)=0 then 'unsubscribe' else 'subscribe' end);
 return true;
end;$$;
create function public.mary_delivery_subscription(
 p_thread uuid,p_categories text[],p_expiry timestamptz,p_evidence text,p_from integer,p_until integer
) returns boolean language sql security invoker set search_path='' as $$
 select proguard_private.mary_delivery_subscription(p_thread,p_categories,p_expiry,p_evidence,p_from,p_until)
$$;

-- Revalidated on enqueue, worker claim and immediately before delivery.
create function proguard_private.mary_dispatch_opted_in(
 p_thread uuid,p_customer uuid,p_revision uuid,p_category text
) returns boolean language plpgsql stable set search_path='' as $$
begin
 return proguard_private.mary_automation_allowed(p_thread)
   and (p_category<>'reminders' or proguard_private.mary_reminders_enabled())
   and p_customer is not null and p_customer=proguard_private.mary_verified_customer(p_thread)
   and exists (
    select from proguard_private.mary_threads t
    join proguard_private.mary_delivery_subscriptions s on s.thread_id=t.id and s.revision=p_revision
      and s.expires_at>now() and p_category=any(s.categories)
    join proguard_private.mary_customer_links l on l.id=s.link_id and l.thread_id=t.id
      and l.customer_id=p_customer and l.state='verified' and l.closed_at is null and l.expires_at>now()
    join proguard_private.mary_delivery_policies p
      on (p.channel,p.account_ref,p.recipient_ref,p.department_id)=(t.channel,t.account_ref,t.recipient_ref,t.department_id)
      and p.active and p.expires_at>now()
    join public.memberships m on m.user_id=p.approved_by and m.active and m.role='admin'
    join proguard_private.mary_customer_consents c on c.customer_id=p_customer and c.channel=t.channel
      and c.purpose='service_updates' and c.status='granted' and c.expires_at>now()
    where t.id=p_thread
      and (p_category<>'commercial' or exists (
        select from proguard_private.mary_customer_consents x where x.customer_id=p_customer
          and x.channel=t.channel and x.purpose='marketing' and x.status='granted' and x.expires_at>now()))
      and not exists (select from proguard_private.mary_privacy_requests r where r.customer_id=p_customer
         and r.kind in ('deletion','anonymization','restriction'))
   );
end;$$;

-- Immediate cancellation for a human transfer, opt-out, reply or consent loss,
-- even if the inbound processor is paused or the thread later resumes.
create function proguard_private.mary_dispatch_interrupt() returns trigger
language plpgsql security definer set search_path='' as $$
declare id_to_cancel uuid;
begin
 if tg_table_name='channel_inbox' then
   select t.id into id_to_cancel from proguard_private.mary_threads t
   where (t.department_id,t.channel,t.account_ref,t.recipient_ref,t.sender_ref)
      =(new.department_id,new.channel,new.provider_account_id,new.provider_recipient_id,new.sender_ref);
   if found then perform proguard_private.cancel_mary_dispatch(id_to_cancel,'reply'); end if;
 elsif tg_table_name='mary_threads' then
   perform proguard_private.cancel_mary_dispatch(new.id,'handoff');
 elsif tg_table_name='mary_handoff_cases' then
   perform proguard_private.cancel_mary_dispatch(new.thread_id,'handoff');
 elsif tg_table_name='meta_contact_blocks' then
   for id_to_cancel in select t.id from proguard_private.mary_threads t
    where (t.channel,t.account_ref,t.recipient_ref,t.sender_ref)
         =(new.channel,new.account_ref,new.recipient_ref,new.sender_ref) loop
     perform proguard_private.cancel_mary_dispatch(id_to_cancel,'opt_out');
   end loop;
 elsif tg_table_name='mary_customer_links' then
   perform proguard_private.cancel_mary_dispatch(old.thread_id,'identity');
 else
   for id_to_cancel in select l.thread_id from proguard_private.mary_customer_links l
     where l.customer_id=new.customer_id and l.state='verified' loop
     perform proguard_private.cancel_mary_dispatch(id_to_cancel,'consent');
   end loop;
 end if;
 return new;
end;$$;
create trigger mary_dispatch_inbound after insert on proguard_private.channel_inbox
 for each row execute function proguard_private.mary_dispatch_interrupt();
create trigger mary_dispatch_takeover after update of state on proguard_private.mary_threads
 for each row when(new.state='human_owned') execute function proguard_private.mary_dispatch_interrupt();
create trigger mary_dispatch_handoff after insert or update of state on proguard_private.mary_handoff_cases
 for each row when(new.state in ('pending','owned')) execute function proguard_private.mary_dispatch_interrupt();
create trigger mary_dispatch_block after insert on proguard_private.meta_contact_blocks
 for each row execute function proguard_private.mary_dispatch_interrupt();
create trigger mary_dispatch_identity after update on proguard_private.mary_customer_links
 for each row when(old.state='verified') execute function proguard_private.mary_dispatch_interrupt();
create trigger mary_dispatch_consent after insert or update on proguard_private.mary_customer_consents
 for each row when(new.purpose in ('service_updates','marketing') and new.status<>'granted')
 execute function proguard_private.mary_dispatch_interrupt();
create trigger mary_dispatch_privacy after insert on proguard_private.mary_privacy_requests
 for each row when(new.kind in ('deletion','anonymization','restriction'))
 execute function proguard_private.mary_dispatch_interrupt();

revoke all on function proguard_private.cancel_mary_dispatch(uuid,text),
 proguard_private.mary_dispatch_interrupt(),proguard_private.mary_dispatch_opted_in(uuid,uuid,uuid,text),
 proguard_private.mary_delivery_preferences(uuid),public.mary_delivery_preferences(uuid),
 proguard_private.mary_delivery_subscription(uuid,text[],timestamptz,text,integer,integer),
 public.mary_delivery_subscription(uuid,text[],timestamptz,text,integer,integer)
 from public,anon,authenticated,service_role;
grant execute on function proguard_private.mary_delivery_preferences(uuid),public.mary_delivery_preferences(uuid),
 proguard_private.mary_delivery_subscription(uuid,text[],timestamptz,text,integer,integer),
 public.mary_delivery_subscription(uuid,text[],timestamptz,text,integer,integer)
 to authenticated;
commit;
