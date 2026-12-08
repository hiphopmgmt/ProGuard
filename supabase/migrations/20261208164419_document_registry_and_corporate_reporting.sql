
-- Document registry stores references only; no unreviewed public file URLs or sensitive document contents.
create table public.business_documents(
 id uuid primary key default gen_random_uuid(),department_id uuid not null references public.departments(id),
 title text not null check(char_length(trim(title)) between 2 and 160),category text not null check(category in ('contract','license','insurance','policy','certificate','other')),
 document_reference text not null check(char_length(trim(document_reference)) between 2 and 500),
 issued_on date,expires_on date,check(issued_on is null or expires_on is null or expires_on>=issued_on),
 status text not null default 'draft' check(status in ('draft','approved','archived')),
 created_by uuid not null,created_at timestamptz not null default now(),reviewed_by uuid,reviewed_at timestamptz,review_note text check(char_length(review_note)<=1000),
 request_key uuid not null,unique(created_by,request_key),
 check(status='draft' or (reviewed_by is not null and reviewed_at is not null and reviewed_by<>created_by))
);
create index documents_dept_idx on public.business_documents(department_id,status);
create index documents_expiry_idx on public.business_documents(expires_on) where status='approved';
alter table public.business_documents enable row level security;
revoke all on public.business_documents from public,anon,authenticated;
grant select on public.business_documents to authenticated;
-- Managers and administrators only, with MFA from can_manage_catalog; operators never see document references.
create policy documents_read on public.business_documents for select to authenticated using(public.can_manage_catalog(department_id));
create trigger documents_audit after insert or update on public.business_documents for each row execute function proguard_private.erp_record_audit();
create function proguard_private.register_business_document(p_dept uuid,p_title text,p_category text,p_reference text,p_issued date,p_expires date,p_key uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare d public.business_documents%rowtype;a uuid:=auth.uid();
begin
 if a is null or not public.can_manage_catalog(p_dept) then raise exception 'Access denied' using errcode='42501';end if;
 if p_key is null or p_title is null or p_reference is null or p_category is null then raise exception 'Invalid document' using errcode='22023';end if;
 insert into public.business_documents(department_id,title,category,document_reference,issued_on,expires_on,created_by,request_key) values(p_dept,trim(p_title),p_category,trim(p_reference),p_issued,p_expires,a,p_key) on conflict(created_by,request_key) do nothing returning * into d;
 if not found then select * into d from public.business_documents where created_by=a and request_key=p_key;
 if d.department_id<>p_dept or d.title<>trim(p_title) or d.category<>p_category or d.document_reference<>trim(p_reference) or d.issued_on is distinct from p_issued or d.expires_on is distinct from p_expires then raise exception 'Idempotency conflict' using errcode='23505';end if;end if;
 return d.id;
end; $$;
create function proguard_private.review_business_document(p_id uuid,p_decision text,p_note text) returns text language plpgsql security definer set search_path='' as $$
declare d public.business_documents%rowtype;a uuid:=auth.uid();
begin
 if a is null or p_decision is null or p_decision not in ('approved','archived') or p_note is null or char_length(trim(p_note)) not between 2 and 1000 then raise exception 'Invalid review' using errcode='22023';end if;
 select * into d from public.business_documents where id=p_id for update;
 if not found or not public.can_manage_catalog(d.department_id) or d.created_by=a then raise exception 'Independent manager review required' using errcode='42501';end if;
 if d.status=p_decision and d.reviewed_by=a then return d.status;end if;
 if not ((d.status='draft' and p_decision='approved') or (d.status in ('draft','approved') and p_decision='archived')) then raise exception 'Invalid transition' using errcode='23514';end if;
 update public.business_documents set status=p_decision,reviewed_by=a,reviewed_at=now(),review_note=trim(p_note) where id=d.id;
 return p_decision;
end; $$;
create function public.corporate_operational_summary(p_from date,p_to date) returns jsonb language sql stable security invoker set search_path='' as $$
 select case when p_from is null or p_to is null or p_to<=p_from or p_to-p_from>366 then null else jsonb_build_object(
 'from',p_from,'to_exclusive',p_to,
 'suppliers_active',(select count(*) from public.suppliers where active),
 'stock_items',(select count(*) from public.inventory_items where active),
 'stock_at_or_below_minimum',(select count(*) from public.inventory_items where active and stock<=minimum_stock),
 'purchase_requests',(select count(*) from public.purchase_orders where created_at>=p_from::timestamp at time zone 'America/Fortaleza' and created_at<p_to::timestamp at time zone 'America/Fortaleza'),
 'purchase_pending',(select count(*) from public.purchase_orders where status='pending'),
 'purchase_unreceived',(select count(*) from public.purchase_orders where status in ('approved','partially_received')),
 'assets_active',(select count(*) from public.company_assets where status='active'),
 'maintenance_open',(select count(*) from public.maintenance_orders where status in ('planned','in_progress')),
 'maintenance_overdue',(select count(*) from public.maintenance_orders where status in ('planned','in_progress') and planned_end<now()),
 'work_open',(select count(*) from public.service_work_orders where status in ('open','in_progress')),
 'work_overdue',(select count(*) from public.service_work_orders where status in ('open','in_progress') and due_at<now()),
 'opportunities_open',(select count(*) from public.sales_opportunities where stage not in ('won','lost')),
 'opportunities_won_in_period',(select count(*) from public.sales_stage_events where stage='won' and created_at>=p_from::timestamp at time zone 'America/Fortaleza' and created_at<p_to::timestamp at time zone 'America/Fortaleza'),
 'opportunities_lost_in_period',(select count(*) from public.sales_stage_events where stage='lost' and created_at>=p_from::timestamp at time zone 'America/Fortaleza' and created_at<p_to::timestamp at time zone 'America/Fortaleza'),
 'documents_expiring_30d',(select count(*) from public.business_documents where status='approved' and expires_on between (now() at time zone 'America/Fortaleza')::date and (now() at time zone 'America/Fortaleza')::date+30),
 'documents_expired',(select count(*) from public.business_documents where status='approved' and expires_on<(now() at time zone 'America/Fortaleza')::date)
 ) end;
$$;
revoke all on function public.corporate_operational_summary(date,date) from public,anon,authenticated;
grant execute on function public.corporate_operational_summary(date,date) to authenticated;
revoke all on function proguard_private.register_business_document(uuid,text,text,text,date,date,uuid) from public,anon,authenticated;grant execute on function proguard_private.register_business_document(uuid,text,text,text,date,date,uuid) to authenticated;create function public.register_business_document(p_dept uuid,p_title text,p_category text,p_reference text,p_issued date,p_expires date,p_key uuid) returns uuid language sql security invoker set search_path='' as $$ select proguard_private.register_business_document(p_dept,p_title,p_category,p_reference,p_issued,p_expires,p_key); $$;revoke all on function public.register_business_document(uuid,text,text,text,date,date,uuid) from public,anon,authenticated;grant execute on function public.register_business_document(uuid,text,text,text,date,date,uuid) to authenticated;
revoke all on function proguard_private.review_business_document(uuid,text,text) from public,anon,authenticated;grant execute on function proguard_private.review_business_document(uuid,text,text) to authenticated;create function public.review_business_document(p_id uuid,p_decision text,p_note text) returns text language sql security invoker set search_path='' as $$ select proguard_private.review_business_document(p_id,p_decision,p_note); $$;revoke all on function public.review_business_document(uuid,text,text) from public,anon,authenticated;grant execute on function public.review_business_document(uuid,text,text) to authenticated;