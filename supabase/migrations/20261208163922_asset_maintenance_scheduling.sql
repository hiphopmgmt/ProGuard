
create table public.company_assets(
 id uuid primary key default gen_random_uuid(),department_id uuid not null references public.departments(id),
 code text not null check(code ~ '^[A-Z0-9_-]{2,40}$'),name text not null check(char_length(trim(name)) between 2 and 160),
 category text not null check(category in ('vessel','equipment','vehicle','facility','furniture','it','other')),
 resource_id uuid unique references proguard_private.booking_resources(id),
 status text not null default 'active' check(status in ('active','maintenance','retired')),
 created_by uuid not null,created_at timestamptz not null default now(),unique(department_id,code)
);
create table public.maintenance_orders(
 id uuid primary key default gen_random_uuid(),department_id uuid not null references public.departments(id),
 asset_id uuid not null references public.company_assets(id),title text not null check(char_length(trim(title)) between 2 and 160),
 kind text not null check(kind in ('preventive','corrective','inspection')),priority text not null check(priority in ('low','normal','high','critical')),
 planned_start timestamptz not null,planned_end timestamptz not null,check(planned_end>planned_start and planned_end-planned_start<=interval '365 days'),
 status text not null default 'planned' check(status in ('planned','in_progress','completed','cancelled')),
 allocation_id uuid unique references proguard_private.booking_allocations(id),completion_note text check(char_length(completion_note)<=1000),
 created_by uuid not null,created_at timestamptz not null default now(),request_key uuid not null,unique(created_by,request_key)
);
create index company_assets_dept_idx on public.company_assets(department_id);
create index maintenance_asset_idx on public.maintenance_orders(asset_id,status);
create index maintenance_dept_idx on public.maintenance_orders(department_id,status);
alter table public.company_assets enable row level security;
alter table public.maintenance_orders enable row level security;
revoke all on public.company_assets,public.maintenance_orders from public,anon,authenticated;
grant select on public.company_assets,public.maintenance_orders to authenticated;
create policy asset_read on public.company_assets for select to authenticated using(public.can_access_crm(department_id));
create policy maintenance_read on public.maintenance_orders for select to authenticated using(public.can_access_crm(department_id));
create trigger asset_audit after insert or update on public.company_assets for each row execute function proguard_private.erp_record_audit();
create trigger maintenance_audit after insert or update on public.maintenance_orders for each row execute function proguard_private.erp_record_audit();
create function proguard_private.register_asset(p_dept uuid,p_code text,p_name text,p_category text,p_resource uuid default null) returns uuid language plpgsql security definer set search_path='' as $$
declare v uuid;
begin
 if auth.uid() is null or not public.can_manage_catalog(p_dept) then raise exception 'Access denied' using errcode='42501';end if;
 if p_resource is not null and not exists(select 1 from proguard_private.booking_resources where id=p_resource and department_id=p_dept and active) then raise exception 'Incompatible resource' using errcode='23514';end if;
 insert into public.company_assets(department_id,code,name,category,resource_id,created_by) values(p_dept,upper(trim(p_code)),trim(p_name),p_category,p_resource,auth.uid()) returning id into v;return v;
end; $$;
create function proguard_private.schedule_maintenance(p_asset uuid,p_title text,p_kind text,p_priority text,p_start timestamptz,p_end timestamptz,p_key uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare a public.company_assets%rowtype; m public.maintenance_orders%rowtype; alloc uuid; u uuid:=auth.uid();
begin
 if u is null or p_key is null or p_start is null or p_end is null or p_end<=p_start or p_end-p_start>interval '365 days' then raise exception 'Invalid maintenance' using errcode='22023';end if;
 select * into a from public.company_assets where id=p_asset for update;
 if not found or not public.can_manage_catalog(a.department_id) then raise exception 'Access denied' using errcode='42501';end if;
 select * into m from public.maintenance_orders where created_by=u and request_key=p_key;
 if found then if m.asset_id<>p_asset or m.title<>trim(p_title) or m.kind<>p_kind or m.priority<>p_priority or m.planned_start<>p_start or m.planned_end<>p_end then raise exception 'Idempotency conflict' using errcode='23505';end if;return m.id;end if;
 if a.status='retired' or p_start<clock_timestamp()-interval '5 minutes' or exists(select 1 from public.maintenance_orders where asset_id=a.id and status in ('planned','in_progress') and tstzrange(planned_start,planned_end,'[)')&&tstzrange(p_start,p_end,'[)')) then raise exception 'Invalid or conflicting maintenance' using errcode='23514';end if;
 if a.resource_id is not null then
 insert into proguard_private.booking_allocations(resource_id,reason,slot) values(a.resource_id,'maintenance',tstzrange(p_start,p_end,'[)')) returning id into alloc;
 end if;
 insert into public.maintenance_orders(department_id,asset_id,title,kind,priority,planned_start,planned_end,allocation_id,created_by,request_key) values(a.department_id,a.id,trim(p_title),p_kind,p_priority,p_start,p_end,alloc,u,p_key) returning * into m;
 return m.id;
end; $$;
create function proguard_private.advance_maintenance(p_id uuid,p_event text,p_note text) returns text language plpgsql security definer set search_path='' as $$
declare m public.maintenance_orders%rowtype; a public.company_assets%rowtype; n text;
begin
 if auth.uid() is null or p_note is null or char_length(trim(p_note)) not between 2 and 1000 then raise exception 'Invalid operation' using errcode='22023';end if;
 select * into m from public.maintenance_orders where id=p_id for update;
 if not found or not public.can_manage_catalog(m.department_id) then raise exception 'Access denied' using errcode='42501';end if;
 select * into a from public.company_assets where id=m.asset_id for update;
 if p_event='start' and m.status='planned' and clock_timestamp()>=m.planned_start and clock_timestamp()<m.planned_end then n:='in_progress';
 elsif p_event='complete' and m.status='in_progress' then n:='completed';
 elsif p_event='cancel' and m.status='planned' then n:='cancelled';
 else raise exception 'Invalid maintenance transition' using errcode='23514';end if;
 update public.maintenance_orders set status=n,completion_note=trim(p_note) where id=m.id;
 if n='in_progress' then update public.company_assets set status='maintenance' where id=a.id;
 elsif n='completed' then update public.company_assets set status=case when exists(select 1 from public.maintenance_orders where asset_id=a.id and status='in_progress') then 'maintenance' else 'active' end where id=a.id;end if;
 if n in ('completed','cancelled') and m.allocation_id is not null then update proguard_private.booking_allocations set blocks=false where id=m.allocation_id;end if;
 return n;
end; $$;
create function proguard_private.asset_resource_options() returns table(id uuid,department_id uuid,name text,kind text) language sql stable security definer set search_path='' as $$
 select r.id,r.department_id,r.name,r.kind from proguard_private.booking_resources r where r.active and auth.uid() is not null and public.can_manage_catalog(r.department_id) order by r.name,r.id limit 500;
$$;
revoke all on function proguard_private.register_asset(uuid,text,text,text,uuid) from public,anon,authenticated;grant execute on function proguard_private.register_asset(uuid,text,text,text,uuid) to authenticated;create function public.register_asset(p_dept uuid,p_code text,p_name text,p_category text,p_resource uuid default null) returns uuid language sql security invoker set search_path='' as $$ select proguard_private.register_asset(p_dept,p_code,p_name,p_category,p_resource); $$;revoke all on function public.register_asset(uuid,text,text,text,uuid) from public,anon,authenticated;grant execute on function public.register_asset(uuid,text,text,text,uuid) to authenticated;
revoke all on function proguard_private.schedule_maintenance(uuid,text,text,text,timestamptz,timestamptz,uuid) from public,anon,authenticated;grant execute on function proguard_private.schedule_maintenance(uuid,text,text,text,timestamptz,timestamptz,uuid) to authenticated;create function public.schedule_maintenance(p_asset uuid,p_title text,p_kind text,p_priority text,p_start timestamptz,p_end timestamptz,p_key uuid) returns uuid language sql security invoker set search_path='' as $$ select proguard_private.schedule_maintenance(p_asset,p_title,p_kind,p_priority,p_start,p_end,p_key); $$;revoke all on function public.schedule_maintenance(uuid,text,text,text,timestamptz,timestamptz,uuid) from public,anon,authenticated;grant execute on function public.schedule_maintenance(uuid,text,text,text,timestamptz,timestamptz,uuid) to authenticated;
revoke all on function proguard_private.advance_maintenance(uuid,text,text) from public,anon,authenticated;grant execute on function proguard_private.advance_maintenance(uuid,text,text) to authenticated;create function public.advance_maintenance(p_id uuid,p_event text,p_note text) returns text language sql security invoker set search_path='' as $$ select proguard_private.advance_maintenance(p_id,p_event,p_note); $$;revoke all on function public.advance_maintenance(uuid,text,text) from public,anon,authenticated;grant execute on function public.advance_maintenance(uuid,text,text) to authenticated;
revoke all on function proguard_private.asset_resource_options() from public,anon,authenticated;grant execute on function proguard_private.asset_resource_options() to authenticated;create function public.asset_resource_options() returns table(id uuid,department_id uuid,name text,kind text) language sql security invoker set search_path='' as $$ select * from proguard_private.asset_resource_options(); $$;revoke all on function public.asset_resource_options() from public,anon,authenticated;grant execute on function public.asset_resource_options() to authenticated;