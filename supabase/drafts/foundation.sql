-- Development draft. Do not execute against existing databases.
-- Generate a CLI migration after review; apply to the new development project only.
begin;
create schema if not exists proguard_private;
revoke all on schema proguard_private from public, anon, authenticated;
create table public.departments(
 id uuid primary key default gen_random_uuid(), name text not null unique
);
insert into public.departments(name) values
 ('Marina'),('Garagem Náutica'),('Zeladoria Náutica'),('Aluguel de Embarcações'),
 ('Venda de Embarcações'),('Restaurante Laté 28'),('Pousada'),('Eventos'),('Habilitação Náutica'),('Comercial');
create table public.memberships(
 user_id uuid primary key references auth.users(id) on delete restrict,
 role text not null check(role in ('admin','manager','finance','operator')),
 department_id uuid references public.departments(id),
 active boolean not null default true,
 check(role='admin' or department_id is not null)
);
create table public.customers(
 id uuid primary key default gen_random_uuid(),
 name text not null check(char_length(trim(name)) between 2 and 150),
 email text check(email is null or (char_length(email)<=254 and email ~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$')),
 phone text check(phone is null or (char_length(phone)<=30 and phone ~ '^[+]?[0-9 ()-]{7,30}$' and char_length(regexp_replace(phone,'[^0-9]','','g'))>=7)),
 department_id uuid not null references public.departments(id),
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 archived_at timestamptz
);
create index customers_dept_active_idx on public.customers(department_id,created_at desc) where archived_at is null;
create table proguard_private.audit_events(
 id uuid primary key default gen_random_uuid(), actor_id uuid,
 entity_id uuid not null, entity_type text not null,
 operation text not null, occurred_at timestamptz not null default now()
);
alter table public.departments enable row level security;
alter table public.memberships enable row level security;
alter table public.customers enable row level security;
alter table proguard_private.audit_events enable row level security;
revoke all on public.departments,public.memberships,public.customers,proguard_private.audit_events from public,anon,authenticated;
grant select on public.departments,public.memberships,public.customers to authenticated;
grant insert (name,email,phone,department_id),update(name,email,phone,archived_at) on public.customers to authenticated;
create policy own_membership on public.memberships for select to authenticated using(user_id=(select auth.uid()));
-- No client-side membership grants, including to admins. Provision by trusted admin workflow only.
create function public.can_access_crm(dept uuid) returns boolean
language sql stable security invoker set search_path='' as $$
 select exists(select 1 from public.memberships m
 where m.user_id=(select auth.uid()) and m.active and
 ((m.role='operator' and m.department_id=dept)
 or (m.role='manager' and m.department_id=dept and (select auth.jwt()->>'aal')='aal2')
 or (m.role='admin' and (select auth.jwt()->>'aal')='aal2')));
$$;
revoke all on function public.can_access_crm(uuid) from public,anon,authenticated;
grant execute on function public.can_access_crm(uuid) to authenticated;
create policy department_read on public.departments for select to authenticated using(public.can_access_crm(id));
-- Archived customers are readable within the same scope but excluded from active lists.
-- Retention and privileged archive review are pending business policy.
create policy customer_read on public.customers for select to authenticated using(public.can_access_crm(department_id));
create policy customer_create on public.customers for insert to authenticated with check(public.can_access_crm(department_id) and archived_at is null);
create policy customer_update on public.customers for update to authenticated using(public.can_access_crm(department_id) and archived_at is null) with check(public.can_access_crm(department_id));
create function proguard_private.customer_audit() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if TG_OP='UPDATE' then
   if new.department_id is distinct from old.department_id then raise exception 'Department reassignment requires an approved workflow' using errcode='42501'; end if;
   if new.archived_at is not null and old.archived_at is null then new.archived_at=now(); end if;
   new.updated_at=now();
 end if;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation)
 values(auth.uid(),new.id,'customer',case when TG_OP='INSERT' then 'create' when new.archived_at is not null and old.archived_at is null then 'archive' else 'update' end);
 return new;
end; $$;
revoke all on function proguard_private.customer_audit() from public,anon,authenticated;
create trigger customer_audit before insert or update on public.customers for each row execute function proguard_private.customer_audit();
commit;
