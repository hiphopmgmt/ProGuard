-- ERP actions and their durable work items commit in the same transaction.
begin;
set local lock_timeout='3s';

-- Zero advance means a real outstanding amount payable on site. Only an
-- authorized human can attest eligibility and confirm an accepted hold.
create table proguard_private.mary_onsite_terms (
  booking_id uuid primary key references proguard_private.bookings(id),
  quote_id uuid not null unique references proguard_private.mary_sales_quotes(id),
  total_minor bigint not null check(total_minor between 1 and 1000000000000),
  terms_reference text not null check(char_length(trim(terms_reference)) between 3 and 400),
  approved_by uuid not null references auth.users(id),
  approved_at timestamptz not null default clock_timestamp(),
  eligibility_ref text not null check(char_length(trim(eligibility_ref)) between 3 and 160),
  valid_through date not null check(isfinite(valid_through)),
  draft_id uuid unique references public.finance_drafts(id)
);
alter table proguard_private.mary_onsite_terms enable row level security;
revoke all on proguard_private.mary_onsite_terms from public,anon,authenticated,service_role;

-- Subsequent finance migration replaces this placeholder. No disclosure and
-- no launch approval while receivables cannot be matched to a customer.
create function proguard_private.mary_finance_clearance(p_customer uuid,p_department uuid)
returns text language sql set search_path='' as $$select 'unknown'::text$$;
revoke all on function proguard_private.mary_finance_clearance(uuid,uuid) from public,anon,authenticated,service_role;

create table proguard_private.mary_operation_receipts (
  actor_id uuid not null,
  request_key uuid not null,
  department_id uuid not null references public.departments(id),
  fingerprint text not null,
  result jsonb not null,
  created_at timestamptz not null default clock_timestamp(),
  primary key(actor_id,request_key)
);
alter table proguard_private.mary_operation_receipts enable row level security;
revoke all on proguard_private.mary_operation_receipts from public,anon,authenticated,service_role;

create table proguard_private.nautical_cycle_tasks (
  cycle_id uuid primary key references proguard_private.nautical_cycles(id),
  task_id uuid not null unique references public.operational_tasks(id),
  selection_id uuid unique references proguard_private.mary_contextual_turns(inbox_id),
  reviewed_inbox uuid references proguard_private.channel_inbox(id),
  fuel text not null default 'none' check(fuel in ('none','full','liters')),
  fuel_liters numeric(10,2) check(fuel_liters>0 and fuel_liters<=100000),
  fulfilled_at timestamptz, fulfilled_by uuid, evidence_ref text,
  check((fuel='liters')=(fuel_liters is not null)),
  check((selection_id is null)=(reviewed_inbox is null)),
  check(num_nonnulls(fulfilled_at,fulfilled_by,evidence_ref)=0 or
    (num_nonnulls(fulfilled_at,fulfilled_by,evidence_ref)=3 and fuel<>'none'))
);
alter table proguard_private.nautical_cycle_tasks enable row level security;
revoke all on proguard_private.nautical_cycle_tasks from public,anon,authenticated,service_role;

-- Trigger only on the authoritative event row, never on updates to the
-- idempotency receipt. Caller already holds the vessel and cycle locks.
create function proguard_private.mary_cycle_event() returns trigger
language plpgsql set search_path='' as $$
declare
  v proguard_private.nautical_vessels%rowtype;
  c proguard_private.nautical_cycles%rowtype;
  link proguard_private.nautical_cycle_tasks%rowtype;
  task_status text;
begin
  select * into strict v from proguard_private.nautical_vessels where id=new.vessel_id;
  select * into strict c from proguard_private.nautical_cycles where id=new.cycle_id and vessel_id=v.id;
  select * into link from proguard_private.nautical_cycle_tasks where cycle_id=c.id for update;
  if new.operation='edit' then
    if link.task_id is not null then
      update public.operational_tasks set due_at=c.planned_departure
       where id=link.task_id and status in ('open','in_progress') and due_at is distinct from c.planned_departure;
    end if;
    return new;
  end if;
  if new.next_stage is distinct from c.stage then
    raise exception 'Event and cycle disagree' using errcode='23514';
  end if;
  if link.task_id is null and c.stage='requested' then
    insert into public.operational_tasks(department_id,title,description,due_at,created_by)
    values(v.department_id,'Preparar '||v.name,'Acompanhe a descida na Central de Embarcações. Conferir a solicitação e registrar a movimentação física.',c.planned_departure,new.actor_id)
    returning id into link.task_id;
    insert into proguard_private.nautical_cycle_tasks(cycle_id,task_id) values(c.id,link.task_id);
  elsif link.task_id is not null then
    if c.stage='ready' and link.fuel<>'none' and link.fulfilled_at is null then
      raise exception 'Fuel request still open' using errcode='23514';
    end if;
    task_status:=case when c.stage in ('preparing') then 'in_progress' else 'done' end;
    update public.operational_tasks set status=task_status where id=link.task_id
      and status in ('open','in_progress') and status<>task_status;
  end if;
  insert into proguard_private.outbox(event_key,aggregate_id,event_type,payload)
   values('nautical:'||c.id::text||':'||c.version,c.id,'nautical.'||c.stage,
    jsonb_build_object('id',new.id,'vessel_id',v.id,'cycle_id',c.id,'version',c.version,
      'department_id',v.department_id,'task_id',link.task_id));
  return new;
end;$$;
revoke all on function proguard_private.mary_cycle_event() from public,anon,authenticated,service_role;
create trigger mary_cycle_event after insert on proguard_private.nautical_events
 for each row when (new.cycle_id is not null and new.actor_id is not null
    and new.operation in ('register','request','advance','edit'))
 execute function proguard_private.mary_cycle_event();
commit;
