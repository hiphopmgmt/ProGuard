
-- S09: scoped CRM and operational tasks; S10: finance draft intake; S11: Mary review queue.
create function public.can_access_finance(dept uuid) returns boolean
language sql stable security invoker set search_path='' as $$
 select exists(select 1 from public.memberships m where m.user_id=(select auth.uid()) and m.active and (select auth.jwt()->>'aal')='aal2' and (m.role='admin' or (m.role='finance' and m.department_id=dept)));
$$;
revoke all on function public.can_access_finance(uuid) from public,anon,authenticated;
grant execute on function public.can_access_finance(uuid) to authenticated;
create table public.crm_notes(
 id uuid primary key default gen_random_uuid(), customer_id uuid not null references public.customers(id),
 author_id uuid not null default auth.uid(), body text not null check(char_length(trim(body)) between 1 and 4000),
 created_at timestamptz not null default now()
);
create index crm_notes_customer_idx on public.crm_notes(customer_id,created_at desc);
alter table public.crm_notes enable row level security;
revoke all on public.crm_notes from public,anon,authenticated;
grant select,insert(customer_id,body) on public.crm_notes to authenticated;
create policy crm_notes_read on public.crm_notes for select to authenticated using(exists(select 1 from public.customers c where c.id=customer_id and c.archived_at is null and public.can_access_crm(c.department_id)));
create policy crm_notes_create on public.crm_notes for insert to authenticated with check(author_id=(select auth.uid()) and exists(select 1 from public.customers c where c.id=customer_id and c.archived_at is null and public.can_access_crm(c.department_id)));
create table public.operational_tasks(
 id uuid primary key default gen_random_uuid(), department_id uuid not null references public.departments(id),
 title text not null check(char_length(trim(title)) between 1 and 200),
 description text check(char_length(description)<=4000), due_at timestamptz,
 status text not null default 'open' check(status in ('open','in_progress','done','cancelled')),
 created_by uuid not null default auth.uid(), created_at timestamptz not null default now()
);
create index operational_tasks_dept_idx on public.operational_tasks(department_id,status,due_at);
alter table public.operational_tasks enable row level security;
revoke all on public.operational_tasks from public,anon,authenticated;
grant select,insert(department_id,title,description,due_at),update(status) on public.operational_tasks to authenticated;
create policy tasks_read on public.operational_tasks for select to authenticated using(public.can_access_crm(department_id));
create policy tasks_create on public.operational_tasks for insert to authenticated with check(public.can_access_crm(department_id) and created_by=(select auth.uid()) and status='open');
create policy tasks_update on public.operational_tasks for update to authenticated using(public.can_access_crm(department_id) and status in ('open','in_progress')) with check(public.can_access_crm(department_id));
create table public.finance_drafts(
 id uuid primary key default gen_random_uuid(), department_id uuid not null references public.departments(id),
 direction text not null check(direction in ('payable','receivable')), amount_minor bigint not null check(amount_minor between 1 and 1000000000000),
 currency text not null default 'BRL' check(currency='BRL'), description text not null check(char_length(trim(description)) between 1 and 500),
 due_date date, document_sha256 text check(document_sha256 ~ '^[a-f0-9]{64}$'),
 status text not null default 'draft' check(status in ('draft','review_required','rejected')),
 created_by uuid not null default auth.uid(), created_at timestamptz not null default now()
);
create unique index finance_drafts_doc_idx on public.finance_drafts(department_id,document_sha256) where document_sha256 is not null;
create index finance_drafts_dept_idx on public.finance_drafts(department_id,created_at desc);
alter table public.finance_drafts enable row level security;
revoke all on public.finance_drafts from public,anon,authenticated;
grant select,insert(department_id,direction,amount_minor,description,due_date,document_sha256) on public.finance_drafts to authenticated;
create policy finance_drafts_read on public.finance_drafts for select to authenticated using(public.can_access_finance(department_id));
create policy finance_drafts_create on public.finance_drafts for insert to authenticated with check(public.can_access_finance(department_id) and created_by=(select auth.uid()) and status='draft');
create table public.mary_review_requests(
 id uuid primary key default gen_random_uuid(), department_id uuid not null references public.departments(id),
 channel text not null check(channel in ('erp','whatsapp','instagram')),
 action_type text not null check(action_type in ('answer_review','booking_request','financial_question','customer_support','human_handoff')),
 summary text not null check(char_length(trim(summary)) between 1 and 2000),
 status text not null default 'pending' check(status in ('pending','approved','rejected')),
 created_by uuid not null default auth.uid(), created_at timestamptz not null default now()
);
create index mary_review_dept_idx on public.mary_review_requests(department_id,status,created_at);
alter table public.mary_review_requests enable row level security;
revoke all on public.mary_review_requests from public,anon,authenticated;
grant select,insert(department_id,channel,action_type,summary) on public.mary_review_requests to authenticated;
create policy mary_review_read on public.mary_review_requests for select to authenticated using(public.can_access_crm(department_id));
create policy mary_review_create on public.mary_review_requests for insert to authenticated with check(public.can_access_crm(department_id) and created_by=(select auth.uid()) and status='pending');
create table proguard_private.channel_inbox(
 id uuid primary key default gen_random_uuid(),
 channel text not null check(channel in ('whatsapp','instagram')),
 provider_event_id text not null check(char_length(provider_event_id) between 1 and 255),
 body_sha256 text not null check(body_sha256 ~ '^[a-f0-9]{64}$'),
 received_at timestamptz not null default now(),
 unique(channel,provider_event_id)
);
alter table proguard_private.channel_inbox enable row level security;
revoke all on proguard_private.channel_inbox from public,anon,authenticated;
-- Draft records are not proof of settlement and review requests cannot execute external actions.
create function proguard_private.erp_record_audit() returns trigger language plpgsql security definer set search_path='' as $$
begin
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation)
 values(auth.uid(),new.id,TG_TABLE_NAME,lower(TG_OP));
 return new;
end; $$;
revoke all on function proguard_private.erp_record_audit() from public,anon,authenticated;
create trigger crm_notes_audit after insert on public.crm_notes for each row execute function proguard_private.erp_record_audit();
create trigger tasks_audit after insert or update on public.operational_tasks for each row execute function proguard_private.erp_record_audit();
create trigger finance_drafts_audit after insert on public.finance_drafts for each row execute function proguard_private.erp_record_audit();
create trigger mary_review_audit after insert on public.mary_review_requests for each row execute function proguard_private.erp_record_audit();
