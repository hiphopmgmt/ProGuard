-- REVIEWABLE DRAFT, NOT APPLIED. Requires foundation.sql and tested CLI migration.
-- Exclusive resources only; capacity pools and room-night inventory require additional models.
begin;
create extension if not exists btree_gist with schema extensions;
set local search_path = pg_catalog, extensions, public;
create table proguard_private.booking_resources(
 id uuid primary key default gen_random_uuid(),
 department_id uuid not null references public.departments(id),
 name text not null check(char_length(trim(name)) between 1 and 160),
 kind text not null check(kind in ('lancha','restaurante','jetski','catamaran','pousada','evento','garagem','zeladoria')),
 active boolean not null default true
);
create table proguard_private.bookings(
 id uuid primary key default gen_random_uuid(),
 customer_id uuid not null references public.customers(id),
 department_id uuid not null references public.departments(id),
 kind text not null check(kind in ('lancha','restaurante','jetski','catamaran','pousada','evento','garagem','zeladoria')),
 status text not null default 'DRAFT' check(status in ('DRAFT','HELD','PENDING_PAYMENT','CONFIRMED','CHECKED_IN','IN_PROGRESS','COMPLETED','EXPIRED','CANCELLED','NO_SHOW','NEEDS_RECONCILIATION')),
 service_start timestamptz not null,
 service_end timestamptz not null,
 hold_expires_at timestamptz,
 version bigint not null default 0 check(version>=0),
 created_at timestamptz not null default now(),
 check(service_end>service_start),
 check(kind not in ('lancha','jetski','catamaran') or service_end-service_start>=interval '1 hour'),
 check(status not in ('HELD','PENDING_PAYMENT') or hold_expires_at is not null)
);
create index bookings_dept_start_idx on proguard_private.bookings(department_id,service_start);
create index bookings_expiry_idx on proguard_private.bookings(hold_expires_at) where status in ('HELD','PENDING_PAYMENT');
create table proguard_private.booking_allocations(
 id uuid primary key default gen_random_uuid(),
 booking_id uuid references proguard_private.bookings(id),
 resource_id uuid not null references proguard_private.booking_resources(id),
 reason text not null check(reason in ('booking','maintenance','manual_block')),
 slot tstzrange not null check(not isempty(slot) and lower_inc(slot) and not upper_inc(slot) and not lower_inf(slot) and not upper_inf(slot)),
 blocks boolean not null default true,
 check((reason='booking')=(booking_id is not null)),
 -- Blocks conflicting active allocations regardless of application race.
 exclude using gist(resource_id with =,slot with &&) where(blocks)
);
create index allocations_booking_idx on proguard_private.booking_allocations(booking_id);
create table proguard_private.booking_daily_sequences(
 prefix text not null check(prefix in ('RL','RR','RJ','RC','RP','RE','RG','RZ')),
 service_date date not null,
 last_sequence smallint not null check(last_sequence between 1 and 999),
 primary key(prefix,service_date)
);
create table proguard_private.booking_codes(
 code text primary key check(code ~ '^#R[LRJCPEGZ][0-9]{9}$' and code not like '% %'),
 booking_id uuid not null references proguard_private.bookings(id),
 is_current boolean not null default true,
 created_at timestamptz not null default now()
);
create unique index booking_one_current_code on proguard_private.booking_codes(booking_id) where is_current;
create table proguard_private.booking_idempotency(
 actor_scope text not null,
 operation text not null,
 request_key text not null,
 request_hash text not null,
 booking_id uuid references proguard_private.bookings(id),
 created_at timestamptz not null default now(),
 primary key(actor_scope,operation,request_key)
);
create table proguard_private.booking_events(
 id uuid primary key default gen_random_uuid(),
 booking_id uuid not null references proguard_private.bookings(id),
 version bigint not null check(version>0),
 actor_id uuid,
 event_type text not null,
 prior_status text not null,
 next_status text not null,
 reason text,
 occurred_at timestamptz not null default now(),
 unique(booking_id,version)
);
create table proguard_private.outbox(
 id uuid primary key default gen_random_uuid(),
 event_key text not null unique,
 aggregate_id uuid not null,
 event_type text not null,
 payload jsonb not null check(jsonb_typeof(payload)='object'),
 status text not null default 'pending' check(status in ('pending','processing','published','failed')),
 attempts integer not null default 0 check(attempts>=0),
 available_at timestamptz not null default now(),
 created_at timestamptz not null default now()
);
create index outbox_pending_idx on proguard_private.outbox(available_at) where status='pending';
alter table proguard_private.booking_resources enable row level security;
alter table proguard_private.bookings enable row level security;
alter table proguard_private.booking_allocations enable row level security;
alter table proguard_private.booking_daily_sequences enable row level security;
alter table proguard_private.booking_codes enable row level security;
alter table proguard_private.booking_idempotency enable row level security;
alter table proguard_private.booking_events enable row level security;
alter table proguard_private.outbox enable row level security;
revoke all on proguard_private.booking_resources,proguard_private.bookings,proguard_private.booking_allocations,proguard_private.booking_daily_sequences,proguard_private.booking_codes,proguard_private.booking_idempotency,proguard_private.booking_events,proguard_private.outbox from public,anon,authenticated;
-- No API grants. Implement server-side authorized transactions and scoped read models before enabling.
-- Expired holds remain blocking until an authorized atomic transaction releases them: fail closed.
commit;
