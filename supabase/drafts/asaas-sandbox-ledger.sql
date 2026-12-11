-- Sandbox acceptance only. No dependency on real CRM, bookings or finance.
-- Review and apply through the normal release process; no Data API grants.
create table proguard_private.asaas_sandbox_charges (
 id uuid primary key default gen_random_uuid(),
 customer_id text not null check(customer_id ~ '^cus_[A-Za-z0-9_-]{1,100}$'),
 amount_minor bigint not null check(amount_minor between 100 and 99999999),
 due_date date not null,
 requested_by uuid not null,
 approved_by uuid check(approved_by<>requested_by),
 approved_at timestamptz,
 status text not null default 'draft' check(status in ('draft','approved','creating','pending','uncertain','receipt_evidence','review_required','cancelled')),
 provider_payment_id text unique check(provider_payment_id ~ '^pay_[A-Za-z0-9_-]{1,100}$'),
 lease uuid,
 lease_until timestamptz,
 paid_on date,
 created_at timestamptz not null default clock_timestamp(),
 check((approved_by is null)=(approved_at is null)),
 check((status='creating')=(lease is not null and lease_until is not null)),
 check(status not in ('approved','creating','pending','receipt_evidence') or approved_by is not null),
 check(status not in ('pending','receipt_evidence') or provider_payment_id is not null),
 check(status<>'receipt_evidence' or paid_on is not null)
);
create table proguard_private.asaas_sandbox_events (
 event_id text primary key check(event_id ~ '^evt_[A-Za-z0-9_&-]{1,200}$'),
 provider_payment_id text not null check(provider_payment_id ~ '^pay_[A-Za-z0-9_-]{1,100}$'),
 kind text not null check(kind in ('PAYMENT_RECEIVED','PAYMENT_CONFIRMED','PAYMENT_OVERDUE','PAYMENT_DELETED','PAYMENT_REFUNDED','PAYMENT_PARTIALLY_REFUNDED','PAYMENT_REFUND_IN_PROGRESS','PAYMENT_CHARGEBACK_REQUESTED')),
 status text not null default 'queued' check(status in ('queued','processing','processed','review_required')),
 attempts integer not null default 0 check(attempts between 0 and 3),
 lease uuid,
 lease_until timestamptz,
 received_at timestamptz not null default clock_timestamp(),
 processed_at timestamptz,
 check((status='processing')=(lease is not null and lease_until is not null))
);
create index asaas_sandbox_charge_queue on proguard_private.asaas_sandbox_charges(created_at,id) where status='approved';
create index asaas_sandbox_event_queue on proguard_private.asaas_sandbox_events(received_at,event_id) where status='queued';
alter table proguard_private.asaas_sandbox_charges enable row level security;
alter table proguard_private.asaas_sandbox_events enable row level security;
revoke all on proguard_private.asaas_sandbox_charges,proguard_private.asaas_sandbox_events from public,anon,authenticated,service_role;
-- Invoker-only primitives for a reviewed private repository. Do not expose via RPC
-- or grant runtime access before a dedicated isolated Sandbox role is approved.
create function proguard_private.asaas_sandbox_claim_charge() returns jsonb language plpgsql security invoker set search_path='' as $$
declare c proguard_private.asaas_sandbox_charges%rowtype; l uuid:=gen_random_uuid();
begin
 update proguard_private.asaas_sandbox_charges set status='uncertain',lease=null,lease_until=null where status='creating' and lease_until<=clock_timestamp();
 update proguard_private.asaas_sandbox_charges set status='cancelled' where status='approved' and (approved_at<clock_timestamp()-interval '30 minutes' or due_date<(clock_timestamp() at time zone 'America/Fortaleza')::date);
 select * into c from proguard_private.asaas_sandbox_charges where status='approved' and approved_by is not null and approved_at<=clock_timestamp() and approved_at>=clock_timestamp()-interval '30 minutes' and due_date between (clock_timestamp() at time zone 'America/Fortaleza')::date and (clock_timestamp() at time zone 'America/Fortaleza')::date+30 order by created_at,id limit 1 for update skip locked;
 if not found then return null;end if;
 update proguard_private.asaas_sandbox_charges set status='creating',lease=l,lease_until=clock_timestamp()+interval '2 minutes' where id=c.id;
 return jsonb_build_object('id',c.id,'mode','sandbox','customer_id',c.customer_id,'amount_minor',c.amount_minor,'due_date',c.due_date,'approved',true,'lease',l);
end;$$;
create function proguard_private.asaas_sandbox_finish_charge(p_id uuid,p_lease uuid,p_provider text) returns boolean language plpgsql security invoker set search_path='' as $$
begin
 update proguard_private.asaas_sandbox_charges set status=case when p_provider is null then 'uncertain' else 'pending' end,provider_payment_id=p_provider,lease=null,lease_until=null where id=p_id and status='creating' and lease=p_lease and lease_until>clock_timestamp();
 return found;
end;$$;
create function proguard_private.asaas_sandbox_enqueue_event(p_event text,p_provider text,p_kind text) returns boolean language plpgsql security invoker set search_path='' as $$
declare e proguard_private.asaas_sandbox_events%rowtype;
begin
 insert into proguard_private.asaas_sandbox_events(event_id,provider_payment_id,kind) values(p_event,p_provider,p_kind) on conflict(event_id) do nothing;
 select * into e from proguard_private.asaas_sandbox_events where event_id=p_event;
 if (e.provider_payment_id,e.kind) is distinct from (p_provider,p_kind) then raise exception 'Conflicting event replay' using errcode='23505';end if;
 return true;
end;$$;
create function proguard_private.asaas_sandbox_claim_event() returns jsonb language plpgsql security invoker set search_path='' as $$
declare e proguard_private.asaas_sandbox_events%rowtype;c proguard_private.asaas_sandbox_charges%rowtype;l uuid:=gen_random_uuid();
begin
 update proguard_private.asaas_sandbox_events set status=case when attempts>=3 then 'review_required' else 'queued' end,lease=null,lease_until=null where status='processing' and lease_until<=clock_timestamp();
 select ev.* into e from proguard_private.asaas_sandbox_events ev join proguard_private.asaas_sandbox_charges ch on ch.provider_payment_id=ev.provider_payment_id where ev.status='queued' and ev.attempts<3 and ch.status in ('pending','receipt_evidence','review_required') and not exists(select 1 from proguard_private.asaas_sandbox_events e2 where e2.provider_payment_id=ev.provider_payment_id and e2.status='processing') order by ev.received_at,ev.event_id limit 1 for update of ch,ev skip locked;
 if not found then return null;end if;
 select * into c from proguard_private.asaas_sandbox_charges where provider_payment_id=e.provider_payment_id;
 update proguard_private.asaas_sandbox_events set status='processing',attempts=attempts+1,lease=l,lease_until=clock_timestamp()+interval '2 minutes' where event_id=e.event_id;
 return jsonb_build_object('lease',l,'event',jsonb_build_object('event_id',e.event_id,'provider_payment_id',e.provider_payment_id,'kind',e.kind,'mode','sandbox'),'job',jsonb_build_object('id',c.id,'mode','sandbox','customer_id',c.customer_id,'amount_minor',c.amount_minor,'due_date',c.due_date,'provider_payment_id',c.provider_payment_id));
end;$$;
create function proguard_private.asaas_sandbox_finish_event(p_event text,p_lease uuid,p_status text,p_amount bigint,p_paid_on date) returns boolean language plpgsql security invoker set search_path='' as $$
declare e proguard_private.asaas_sandbox_events%rowtype;c proguard_private.asaas_sandbox_charges%rowtype;
begin
 if p_status not in ('receipt_evidence','review_required','retry','observed') or p_status is null then raise exception 'Invalid evidence status' using errcode='22023';end if;
 select * into e from proguard_private.asaas_sandbox_events where event_id=p_event and status='processing' and lease=p_lease and lease_until>clock_timestamp();
 if not found then return false;end if;
 select * into c from proguard_private.asaas_sandbox_charges where provider_payment_id=e.provider_payment_id for update;
 select * into e from proguard_private.asaas_sandbox_events where event_id=p_event and status='processing' and lease=p_lease and lease_until>clock_timestamp() for update;
 if not found then return false;end if;
 if p_status='receipt_evidence' and (e.kind<>'PAYMENT_RECEIVED' or p_amount is distinct from c.amount_minor or p_paid_on is null or p_paid_on>c.due_date or p_paid_on<(c.created_at at time zone 'America/Fortaleza')::date or p_paid_on>(clock_timestamp() at time zone 'America/Fortaleza')::date) then raise exception 'Evidence mismatch' using errcode='23514';end if;
 if p_status='retry' and e.attempts<3 then
  update proguard_private.asaas_sandbox_events set status='queued',lease=null,lease_until=null where event_id=e.event_id;return true;
 end if;
 if p_status='observed' then
  if e.kind<>'PAYMENT_CONFIRMED' or p_amount is not null or p_paid_on is not null then raise exception 'Invalid observation' using errcode='23514';end if;
  update proguard_private.asaas_sandbox_events set status='processed',lease=null,lease_until=null,processed_at=clock_timestamp() where event_id=e.event_id;
  return true;
 end if;
 -- Review is sticky: a late or conflicting event never silently clears review.
 if p_status<>'receipt_evidence' or c.status='review_required' then
  update proguard_private.asaas_sandbox_charges set status='review_required' where id=c.id;
  update proguard_private.asaas_sandbox_events set status='review_required',lease=null,lease_until=null,processed_at=clock_timestamp() where event_id=e.event_id;
 else
  update proguard_private.asaas_sandbox_charges set status='receipt_evidence',paid_on=p_paid_on where id=c.id;
  update proguard_private.asaas_sandbox_events set status='processed',lease=null,lease_until=null,processed_at=clock_timestamp() where event_id=e.event_id;
 end if;
 return true;
end;$$;
revoke all on function proguard_private.asaas_sandbox_claim_charge(),proguard_private.asaas_sandbox_finish_charge(uuid,uuid,text),proguard_private.asaas_sandbox_enqueue_event(text,text,text),proguard_private.asaas_sandbox_claim_event(),proguard_private.asaas_sandbox_finish_event(text,uuid,text,bigint,date) from public,anon,authenticated,service_role;
