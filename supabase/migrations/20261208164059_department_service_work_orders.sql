
-- Departmental service orders; separate from bookings and maintenance.
create table public.service_work_orders(
 id uuid primary key default gen_random_uuid(),department_id uuid not null references public.departments(id),customer_id uuid references public.customers(id),asset_id uuid references public.company_assets(id),
 title text not null check(char_length(trim(title)) between 2 and 160),description text not null check(char_length(trim(description)) between 2 and 3000),
 priority text not null check(priority in ('low','normal','high','critical')),due_at timestamptz,
 status text not null default 'open' check(status in ('open','in_progress','completed','cancelled')),version integer not null default 1 check(version>=1),
 created_by uuid not null,created_at timestamptz not null default now(),updated_at timestamptz not null default now(),request_key uuid not null,unique(created_by,request_key)
);
create table public.service_work_events(
 id uuid primary key default gen_random_uuid(),order_id uuid not null references public.service_work_orders(id),department_id uuid not null references public.departments(id),version integer not null,
 event text not null check(event in ('created','started','completed','cancelled')),note text not null check(char_length(trim(note)) between 2 and 1000),actor_id uuid not null,created_at timestamptz not null default now(),unique(order_id,version)
);
create index work_orders_dept_status_idx on public.service_work_orders(department_id,status);
create index work_orders_customer_idx on public.service_work_orders(customer_id);
create index work_orders_asset_idx on public.service_work_orders(asset_id);
create index work_events_dept_idx on public.service_work_events(department_id);
alter table public.service_work_orders enable row level security;
alter table public.service_work_events enable row level security;
revoke all on public.service_work_orders,public.service_work_events from public,anon,authenticated;
grant select on public.service_work_orders,public.service_work_events to authenticated;
create policy work_read on public.service_work_orders for select to authenticated using(public.can_access_crm(department_id));
create policy work_event_read on public.service_work_events for select to authenticated using(public.can_access_crm(department_id));
create trigger work_audit after insert or update on public.service_work_orders for each row execute function proguard_private.erp_record_audit();
create function proguard_private.create_work_order(p_dept uuid,p_customer uuid,p_asset uuid,p_title text,p_description text,p_priority text,p_due timestamptz,p_key uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare o public.service_work_orders%rowtype;a uuid:=auth.uid();
begin
 if a is null or not public.can_access_crm(p_dept) then raise exception 'Access denied' using errcode='42501';end if;
 if p_key is null or p_title is null or p_description is null or p_priority is null then raise exception 'Invalid order' using errcode='22023';end if;
 if p_customer is not null and not exists(select 1 from public.customers where id=p_customer and department_id=p_dept and archived_at is null) then raise exception 'Incompatible customer' using errcode='23514';end if;
 if p_asset is not null and not exists(select 1 from public.company_assets where id=p_asset and department_id=p_dept and status<>'retired') then raise exception 'Incompatible asset' using errcode='23514';end if;
 insert into public.service_work_orders(department_id,customer_id,asset_id,title,description,priority,due_at,created_by,request_key) values(p_dept,p_customer,p_asset,trim(p_title),trim(p_description),p_priority,p_due,a,p_key) on conflict(created_by,request_key) do nothing returning * into o;
 if not found then
 select * into o from public.service_work_orders where created_by=a and request_key=p_key;
 if o.department_id<>p_dept or o.customer_id is distinct from p_customer or o.asset_id is distinct from p_asset or o.title<>trim(p_title) or o.description<>trim(p_description) or o.priority<>p_priority or o.due_at is distinct from p_due then raise exception 'Idempotency conflict' using errcode='23505';end if;
 return o.id;
 end if;
 insert into public.service_work_events(order_id,department_id,version,event,note,actor_id) values(o.id,p_dept,1,'created','Order created',a);
 return o.id;
end; $$;
create function proguard_private.advance_work_order(p_id uuid,p_version integer,p_event text,p_note text) returns text language plpgsql security definer set search_path='' as $$
declare o public.service_work_orders%rowtype;n text;a uuid:=auth.uid();
begin
 if a is null or p_note is null or char_length(trim(p_note)) not between 2 and 1000 then raise exception 'Invalid transition' using errcode='22023';end if;
 select * into o from public.service_work_orders where id=p_id for update;
 if not found or not public.can_access_crm(o.department_id) then raise exception 'Access denied' using errcode='42501';end if;
 if p_version is null or p_version<>o.version then raise exception 'Version conflict' using errcode='23514';end if;
 if p_event='started' and o.status='open' then n:='in_progress';
 elsif p_event='completed' and o.status='in_progress' then n:='completed';
 elsif p_event='cancelled' and o.status in ('open','in_progress') and public.can_manage_catalog(o.department_id) then n:='cancelled';
 else raise exception 'Invalid transition' using errcode='23514';end if;
 update public.service_work_orders set status=n,version=version+1,updated_at=now() where id=o.id;
 insert into public.service_work_events(order_id,department_id,version,event,note,actor_id) values(o.id,o.department_id,o.version+1,p_event,trim(p_note),a);
 insert into proguard_private.outbox(event_key,aggregate_id,event_type,payload) values(o.id::text||':'||(o.version+1),o.id,'work_order.'||n,jsonb_build_object('order_id',o.id,'version',o.version+1));
 return n;
end; $$;
revoke all on function proguard_private.create_work_order(uuid,uuid,uuid,text,text,text,timestamptz,uuid) from public,anon,authenticated;grant execute on function proguard_private.create_work_order(uuid,uuid,uuid,text,text,text,timestamptz,uuid) to authenticated;create function public.create_work_order(p_dept uuid,p_customer uuid,p_asset uuid,p_title text,p_description text,p_priority text,p_due timestamptz,p_key uuid) returns uuid language sql security invoker set search_path='' as $$ select proguard_private.create_work_order(p_dept,p_customer,p_asset,p_title,p_description,p_priority,p_due,p_key); $$;revoke all on function public.create_work_order(uuid,uuid,uuid,text,text,text,timestamptz,uuid) from public,anon,authenticated;grant execute on function public.create_work_order(uuid,uuid,uuid,text,text,text,timestamptz,uuid) to authenticated;
revoke all on function proguard_private.advance_work_order(uuid,integer,text,text) from public,anon,authenticated;grant execute on function proguard_private.advance_work_order(uuid,integer,text,text) to authenticated;create function public.advance_work_order(p_id uuid,p_version integer,p_event text,p_note text) returns text language sql security invoker set search_path='' as $$ select proguard_private.advance_work_order(p_id,p_version,p_event,p_note); $$;revoke all on function public.advance_work_order(uuid,integer,text,text) from public,anon,authenticated;grant execute on function public.advance_work_order(uuid,integer,text,text) to authenticated;