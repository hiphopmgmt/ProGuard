create table proguard_private.services(
 id uuid primary key default gen_random_uuid(),
 department_id uuid not null references public.departments(id),
 code text not null unique check(code ~ '^[A-Z0-9_-]{2,40}$'),
 name text not null check(char_length(trim(name)) between 2 and 160),
 kind text not null check(kind in ('lancha','restaurante','jetski','catamaran','pousada','evento','garagem','zeladoria')),
 pricing_unit text not null check(pricing_unit in ('hour','night','person','session','fixed','quote')),
 minimum_minutes integer check(minimum_minutes between 1 and 525600),
 buffer_before_minutes integer not null default 0 check(buffer_before_minutes between 0 and 10080),
 buffer_after_minutes integer not null default 0 check(buffer_after_minutes between 0 and 10080),
 active boolean not null default false,
 created_at timestamptz not null default now(),
 check(kind not in ('lancha','jetski','catamaran') or (minimum_minutes is not null and minimum_minutes>=60))
);
create table proguard_private.service_resources(
 service_id uuid not null references proguard_private.services(id),
 resource_id uuid not null references proguard_private.booking_resources(id),
 primary key(service_id,resource_id)
);
create table proguard_private.service_prices(
 id uuid primary key default gen_random_uuid(),
 service_id uuid not null references proguard_private.services(id),
 amount_minor bigint not null check(amount_minor>=0 and amount_minor<=1000000000000),
 currency text not null default 'BRL' check(currency='BRL'),
 valid_from timestamptz not null,
 valid_until timestamptz,
 created_at timestamptz not null default now(),
 check(valid_until is null or valid_until>valid_from),
 unique(service_id,valid_from)
);
create index service_dept_idx on proguard_private.services(department_id);
create index service_resource_resource_idx on proguard_private.service_resources(resource_id);
create index price_service_date_idx on proguard_private.service_prices(service_id,valid_from desc);
alter table proguard_private.services enable row level security;
alter table proguard_private.service_resources enable row level security;
alter table proguard_private.service_prices enable row level security;
revoke all on proguard_private.services,proguard_private.service_resources,proguard_private.service_prices from public,anon,authenticated;
-- Private until authorized domain operations and approved price publication rules are implemented.

