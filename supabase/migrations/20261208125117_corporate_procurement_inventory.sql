
-- Corporate procurement: one SKU per purchase request, integer stock units, BRL.
create table public.suppliers(
 id uuid primary key default gen_random_uuid(),department_id uuid not null references public.departments(id),
 name text not null check(char_length(trim(name)) between 2 and 160),tax_id text check(tax_id is null or tax_id ~ '^[0-9]{14}$'),
 contact text check(char_length(contact)<=254),active boolean not null default true,created_by uuid not null default auth.uid(),created_at timestamptz not null default now()
);
create unique index supplier_tax_dept_idx on public.suppliers(department_id,tax_id) where tax_id is not null;
create table public.inventory_items(
 id uuid primary key default gen_random_uuid(),department_id uuid not null references public.departments(id),
 sku text not null check(sku ~ '^[A-Z0-9_-]{2,40}$'),name text not null check(char_length(trim(name)) between 2 and 160),
 unit text not null check(unit in ('unit','pack','box','bottle','liter','kg')),minimum_stock integer not null default 0 check(minimum_stock between 0 and 100000000),
 stock integer not null default 0 check(stock between 0 and 100000000),active boolean not null default true,created_by uuid not null default auth.uid(),created_at timestamptz not null default now(),unique(department_id,sku)
);
create table public.purchase_orders(
 id uuid primary key default gen_random_uuid(),department_id uuid not null references public.departments(id),supplier_id uuid not null references public.suppliers(id),item_id uuid not null references public.inventory_items(id),
 quantity integer not null check(quantity between 1 and 1000000),unit_minor bigint not null check(unit_minor between 1 and 1000000000000),
 total_minor bigint generated always as (quantity::bigint*unit_minor) stored check(total_minor<=1000000000000),
 received_quantity integer not null default 0 check(received_quantity between 0 and quantity),
 status text not null default 'pending' check(status in ('pending','approved','partially_received','received','rejected','cancelled')),
 request_key uuid not null,created_by uuid not null,created_at timestamptz not null default now(),reviewed_by uuid,reviewed_at timestamptz,review_reason text,
 unique(created_by,request_key),check(status not in ('approved','partially_received','received','rejected') or (reviewed_by is not null and reviewed_by<>created_by and reviewed_at is not null))
);
create table public.inventory_movements(
 id uuid primary key default gen_random_uuid(),department_id uuid not null references public.departments(id),item_id uuid not null references public.inventory_items(id),
 purchase_id uuid references public.purchase_orders(id),finance_draft_id uuid unique references public.finance_drafts(id),
 kind text not null check(kind in ('purchase_receipt','opening','issue','adjustment_in','adjustment_out')),
 quantity integer not null check(quantity between 1 and 1000000),balance_after integer not null check(balance_after between 0 and 100000000),
 reference text not null check(char_length(trim(reference)) between 2 and 500),request_key uuid not null,created_by uuid not null,created_at timestamptz not null default now(),
 unique(created_by,request_key),
 check((kind='purchase_receipt' and purchase_id is not null and finance_draft_id is not null) or (kind<>'purchase_receipt' and purchase_id is null and finance_draft_id is null))
);
create unique index inventory_opening_once on public.inventory_movements(item_id) where kind='opening';
create index suppliers_dept_idx on public.suppliers(department_id);
create index inventory_items_dept_idx on public.inventory_items(department_id);
create index purchase_orders_dept_idx on public.purchase_orders(department_id,status);
create index inventory_movements_item_idx on public.inventory_movements(item_id,created_at desc);
create index inventory_movements_dept_idx on public.inventory_movements(department_id);
create index purchase_orders_item_idx on public.purchase_orders(item_id);
create index purchase_orders_supplier_idx on public.purchase_orders(supplier_id);
create index inventory_movements_purchase_idx on public.inventory_movements(purchase_id);
alter table public.suppliers enable row level security;
alter table public.inventory_items enable row level security;
alter table public.purchase_orders enable row level security;
alter table public.inventory_movements enable row level security;
revoke all on public.suppliers,public.inventory_items,public.purchase_orders,public.inventory_movements from public,anon,authenticated;
grant select on public.suppliers,public.inventory_items,public.purchase_orders,public.inventory_movements to authenticated;
create policy supplier_read on public.suppliers for select to authenticated using(public.can_access_crm(department_id) or public.can_access_finance(department_id));
create policy inventory_read on public.inventory_items for select to authenticated using(public.can_access_crm(department_id) or public.can_access_finance(department_id));
create policy purchase_read on public.purchase_orders for select to authenticated using(public.can_access_crm(department_id) or public.can_access_finance(department_id));
create policy movement_read on public.inventory_movements for select to authenticated using(public.can_access_crm(department_id) or public.can_access_finance(department_id));
create trigger supplier_audit after insert or update on public.suppliers for each row execute function proguard_private.erp_record_audit();
create trigger inventory_audit after insert or update on public.inventory_items for each row execute function proguard_private.erp_record_audit();
create trigger purchase_audit after insert or update on public.purchase_orders for each row execute function proguard_private.erp_record_audit();
create trigger movement_audit after insert on public.inventory_movements for each row execute function proguard_private.erp_record_audit();

create function proguard_private.procurement_master(p_operation text,p_data jsonb) returns uuid language plpgsql security definer set search_path='' as $$
declare d uuid; v uuid; a uuid:=auth.uid();
begin
 if a is null or jsonb_typeof(p_data) is distinct from 'object' then raise exception 'Invalid request' using errcode='22023';end if;
 if p_operation in ('supplier','item') then
 d:=(p_data->>'department_id')::uuid;
 if not public.can_manage_catalog(d) then raise exception 'Access denied' using errcode='42501';end if;
 if p_operation='supplier' then
 insert into public.suppliers(department_id,name,tax_id,contact,created_by) values(d,trim(p_data->>'name'),nullif(trim(p_data->>'tax_id'),''),nullif(trim(p_data->>'contact'),''),a) returning id into v;
 else
 insert into public.inventory_items(department_id,sku,name,unit,minimum_stock,created_by) values(d,upper(trim(p_data->>'sku')),trim(p_data->>'name'),p_data->>'unit',coalesce((p_data->>'minimum_stock')::integer,0),a) returning id into v;
 end if;
 elsif p_operation='supplier_active' then
 select department_id into d from public.suppliers where id=(p_data->>'id')::uuid for update;
 if not found or not public.can_manage_catalog(d) then raise exception 'Access denied' using errcode='42501';end if;
 update public.suppliers set active=(p_data->>'active')::boolean where id=(p_data->>'id')::uuid returning id into v;
 elsif p_operation='item_minimum' then
 select department_id into d from public.inventory_items where id=(p_data->>'id')::uuid for update;
 if not found or not public.can_manage_catalog(d) then raise exception 'Access denied' using errcode='42501';end if;
 update public.inventory_items set minimum_stock=(p_data->>'minimum_stock')::integer where id=(p_data->>'id')::uuid returning id into v;
 else raise exception 'Invalid operation' using errcode='22023';end if;
 return v;
end; $$;
create function proguard_private.request_purchase(p_supplier uuid,p_item uuid,p_quantity integer,p_unit_minor bigint,p_key uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare i public.inventory_items%rowtype; s public.suppliers%rowtype; o public.purchase_orders%rowtype; a uuid:=auth.uid();
begin
 if a is null or p_quantity is null or p_quantity not between 1 and 1000000 or p_unit_minor is null or p_unit_minor not between 1 and 1000000000000 or p_quantity::numeric*p_unit_minor>1000000000000 or p_key is null then raise exception 'Invalid purchase' using errcode='22023';end if;
 select * into i from public.inventory_items where id=p_item;
 if not found or not public.can_access_crm(i.department_id) then raise exception 'Access denied' using errcode='42501';end if;
 select * into o from public.purchase_orders where created_by=a and request_key=p_key;
 if found then if o.supplier_id<>p_supplier or o.item_id<>p_item or o.quantity<>p_quantity or o.unit_minor<>p_unit_minor then raise exception 'Idempotency conflict' using errcode='23505';end if;return o.id;end if;
 select * into s from public.suppliers where id=p_supplier;
 if not found or s.department_id<>i.department_id or not s.active or not i.active then raise exception 'Incompatible supplier or item' using errcode='23514';end if;
 insert into public.purchase_orders(department_id,supplier_id,item_id,quantity,unit_minor,request_key,created_by) values(i.department_id,s.id,i.id,p_quantity,p_unit_minor,p_key,a) on conflict(created_by,request_key) do nothing returning * into o;
 if not found then select * into o from public.purchase_orders where created_by=a and request_key=p_key; if o.supplier_id<>p_supplier or o.item_id<>p_item or o.quantity<>p_quantity or o.unit_minor<>p_unit_minor then raise exception 'Idempotency conflict' using errcode='23505';end if;end if;
 return o.id;
end; $$;
create function proguard_private.review_purchase(p_id uuid,p_decision text,p_reason text) returns text language plpgsql security definer set search_path='' as $$
declare o public.purchase_orders%rowtype; a uuid:=auth.uid();
begin
 if a is null or p_decision is null or p_decision not in ('approved','rejected','cancelled') or p_reason is null or char_length(trim(p_reason)) not between 2 and 500 then raise exception 'Invalid review' using errcode='22023';end if;
 select * into o from public.purchase_orders where id=p_id for update;
 if not found or not public.can_manage_catalog(o.department_id) or o.created_by=a then raise exception 'Independent manager review required' using errcode='42501';end if;
 if o.status=p_decision and o.reviewed_by=a then return o.status;end if;
 if o.status<>'pending' and not(o.status='approved' and p_decision='cancelled' and o.received_quantity=0) then raise exception 'Invalid purchase state' using errcode='23514';end if;
 if p_decision='approved' and not exists(select 1 from public.suppliers s join public.inventory_items i on i.id=o.item_id where s.id=o.supplier_id and s.active and i.active and s.department_id=o.department_id and i.department_id=o.department_id) then raise exception 'Supplier or item inactive' using errcode='23514';end if;
 update public.purchase_orders set status=p_decision,reviewed_by=a,reviewed_at=now(),review_reason=trim(p_reason) where id=o.id;
 return p_decision;
end; $$;
create function proguard_private.receive_purchase(p_id uuid,p_quantity integer,p_reference text,p_key uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare o public.purchase_orders%rowtype; i public.inventory_items%rowtype; m public.inventory_movements%rowtype; d uuid; a uuid:=auth.uid();
begin
 if a is null or p_quantity is null or p_quantity not between 1 and 1000000 or p_reference is null or char_length(trim(p_reference)) not between 2 and 500 or p_key is null then raise exception 'Invalid receipt' using errcode='22023';end if;
 select * into o from public.purchase_orders where id=p_id for update;
 if not found or not public.can_manage_catalog(o.department_id) then raise exception 'Access denied' using errcode='42501';end if;
 select * into m from public.inventory_movements where created_by=a and request_key=p_key;
 if found then if m.purchase_id is distinct from o.id or m.quantity<>p_quantity or m.reference<>trim(p_reference) or m.kind<>'purchase_receipt' then raise exception 'Idempotency conflict' using errcode='23505';end if;return m.id;end if;
 if o.status not in ('approved','partially_received') or o.received_quantity+p_quantity>o.quantity then raise exception 'Invalid receipt quantity or state' using errcode='23514';end if;
 select * into i from public.inventory_items where id=o.item_id for update;
 if not found or i.department_id<>o.department_id or not i.active or i.stock+p_quantity>100000000 then raise exception 'Invalid inventory balance' using errcode='23514';end if;
 insert into public.finance_drafts(department_id,direction,amount_minor,description,created_by) values(o.department_id,'payable',p_quantity::bigint*o.unit_minor,'Purchase receipt: '||o.id::text,a) returning id into d;
 update public.inventory_items set stock=stock+p_quantity where id=i.id;
 insert into public.inventory_movements(department_id,item_id,purchase_id,finance_draft_id,kind,quantity,balance_after,reference,request_key,created_by) values(o.department_id,i.id,o.id,d,'purchase_receipt',p_quantity,i.stock+p_quantity,trim(p_reference),p_key,a) returning * into m;
 update public.purchase_orders set received_quantity=received_quantity+p_quantity,status=case when received_quantity+p_quantity=quantity then 'received' else 'partially_received' end where id=o.id;
 insert into proguard_private.outbox(event_key,aggregate_id,event_type,payload) values(m.id::text||':received',m.id,'procurement.received',jsonb_build_object('purchase_id',o.id,'movement_id',m.id,'draft_id',d));
 return m.id;
end; $$;
create function proguard_private.move_inventory(p_item uuid,p_kind text,p_quantity integer,p_reference text,p_key uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare i public.inventory_items%rowtype; m public.inventory_movements%rowtype; n integer; a uuid:=auth.uid();
begin
 if a is null or p_kind is null or p_kind not in ('opening','issue','adjustment_in','adjustment_out') or p_quantity is null or p_quantity not between 1 and 1000000 or p_reference is null or char_length(trim(p_reference)) not between 2 and 500 or p_key is null then raise exception 'Invalid movement' using errcode='22023';end if;
 select * into i from public.inventory_items where id=p_item for update;
 if not found or not public.can_manage_catalog(i.department_id) then raise exception 'Access denied' using errcode='42501';end if;
 select * into m from public.inventory_movements where created_by=a and request_key=p_key;
 if found then if m.item_id<>i.id or m.kind<>p_kind or m.quantity<>p_quantity or m.reference<>trim(p_reference) then raise exception 'Idempotency conflict' using errcode='23505';end if;return m.id;end if;
 if not i.active or (p_kind='opening' and exists(select 1 from public.inventory_movements where item_id=i.id)) then raise exception 'Invalid opening or inactive item' using errcode='23514';end if;
 n:=i.stock+case when p_kind in ('opening','adjustment_in') then p_quantity else -p_quantity end;
 if n not between 0 and 100000000 then raise exception 'Invalid inventory balance' using errcode='23514';end if;
 update public.inventory_items set stock=n where id=i.id;
 insert into public.inventory_movements(department_id,item_id,kind,quantity,balance_after,reference,request_key,created_by) values(i.department_id,i.id,p_kind,p_quantity,n,trim(p_reference),p_key,a) returning * into m;
 return m.id;
end; $$;
revoke all on function proguard_private.procurement_master(text,jsonb) from public,anon,authenticated;
grant execute on function proguard_private.procurement_master(text,jsonb) to authenticated;
create function public.procurement_master(p_operation text,p_data jsonb) returns uuid language sql security invoker set search_path='' as $$ select proguard_private.procurement_master(p_operation,p_data); $$;
revoke all on function public.procurement_master(text,jsonb) from public,anon,authenticated;
grant execute on function public.procurement_master(text,jsonb) to authenticated;
revoke all on function proguard_private.request_purchase(uuid,uuid,integer,bigint,uuid) from public,anon,authenticated;
grant execute on function proguard_private.request_purchase(uuid,uuid,integer,bigint,uuid) to authenticated;
create function public.request_purchase(p_supplier uuid,p_item uuid,p_quantity integer,p_unit_minor bigint,p_key uuid) returns uuid language sql security invoker set search_path='' as $$ select proguard_private.request_purchase(p_supplier,p_item,p_quantity,p_unit_minor,p_key); $$;
revoke all on function public.request_purchase(uuid,uuid,integer,bigint,uuid) from public,anon,authenticated;
grant execute on function public.request_purchase(uuid,uuid,integer,bigint,uuid) to authenticated;
revoke all on function proguard_private.review_purchase(uuid,text,text) from public,anon,authenticated;
grant execute on function proguard_private.review_purchase(uuid,text,text) to authenticated;
create function public.review_purchase(p_id uuid,p_decision text,p_reason text) returns text language sql security invoker set search_path='' as $$ select proguard_private.review_purchase(p_id,p_decision,p_reason); $$;
revoke all on function public.review_purchase(uuid,text,text) from public,anon,authenticated;
grant execute on function public.review_purchase(uuid,text,text) to authenticated;
revoke all on function proguard_private.receive_purchase(uuid,integer,text,uuid) from public,anon,authenticated;
grant execute on function proguard_private.receive_purchase(uuid,integer,text,uuid) to authenticated;
create function public.receive_purchase(p_id uuid,p_quantity integer,p_reference text,p_key uuid) returns uuid language sql security invoker set search_path='' as $$ select proguard_private.receive_purchase(p_id,p_quantity,p_reference,p_key); $$;
revoke all on function public.receive_purchase(uuid,integer,text,uuid) from public,anon,authenticated;
grant execute on function public.receive_purchase(uuid,integer,text,uuid) to authenticated;
revoke all on function proguard_private.move_inventory(uuid,text,integer,text,uuid) from public,anon,authenticated;
grant execute on function proguard_private.move_inventory(uuid,text,integer,text,uuid) to authenticated;
create function public.move_inventory(p_item uuid,p_kind text,p_quantity integer,p_reference text,p_key uuid) returns uuid language sql security invoker set search_path='' as $$ select proguard_private.move_inventory(p_item,p_kind,p_quantity,p_reference,p_key); $$;
revoke all on function public.move_inventory(uuid,text,integer,text,uuid) from public,anon,authenticated;
grant execute on function public.move_inventory(uuid,text,integer,text,uuid) to authenticated;