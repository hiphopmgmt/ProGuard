insert into proguard_private.nautical_technical_fields(field_key,kind,options) values
('garage_plan','select','["Avulso — R$ 600,00 por mês","Anual — R$ 420,00 por mês"]'::jsonb),
('berth_block','text','[]'::jsonb),
('fuel_request','select','["Não","Solicitado"]'::jsonb)
on conflict (field_key) do nothing;

create table proguard_private.nautical_owner_billing(
 customer_id uuid primary key references public.customers(id) on delete cascade,
 document text not null check(document ~ '^[0-9]{11}$' or document ~ '^[0-9]{14}$'),
 address text not null check(char_length(trim(address)) between 5 and 300),
 first_payment boolean not null default false,
 pay_method text not null check(pay_method in ('boleto','pix')),
 pay_day smallint not null default 1 check(pay_day between 1 and 28),
 updated_at timestamptz not null default now()
);
alter table proguard_private.nautical_owner_billing enable row level security;
revoke all on proguard_private.nautical_owner_billing from public,anon,authenticated;

create table proguard_private.nautical_berth_blocks(
 code text primary key check(code ~ '^[A-Z]$'),
 created_at timestamptz not null default now()
);
create table proguard_private.nautical_slips(
 code text primary key check(code ~ '^[A-Z][0-9]{1,3}$'),
 block_code text not null references proguard_private.nautical_berth_blocks(code),
 vessel_id uuid unique references proguard_private.nautical_vessels(id) on delete set null,
 check(left(code,1)=block_code)
);
alter table proguard_private.nautical_berth_blocks enable row level security;
alter table proguard_private.nautical_slips enable row level security;
revoke all on proguard_private.nautical_berth_blocks,proguard_private.nautical_slips from public,anon,authenticated;
insert into proguard_private.nautical_berth_blocks(code) values ('A'),('B'),('C'),('D'),('E') on conflict (code) do nothing;

create function proguard_private.nautical_staff() returns boolean
language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and exists(select 1 from public.departments d where proguard_private.nautical_access(d.id))
$$;
revoke execute on function proguard_private.nautical_staff() from public,anon,authenticated;

create function proguard_private.nautical_owner_billing_put(p_customer uuid,p_document text,p_address text,p_first boolean,p_method text,p_day integer) returns void
language plpgsql security definer set search_path='' as $$
declare v_dept uuid; digits text:=regexp_replace(coalesce(p_document,''),'\D','','g');
begin
 if auth.uid() is null then raise exception 'Access denied' using errcode='42501';end if;
 select department_id into v_dept from public.customers where id=p_customer and archived_at is null;
 if v_dept is null or not proguard_private.nautical_access(v_dept) then raise exception 'Access denied' using errcode='42501';end if;
 if digits !~ '^[0-9]{11}$' and digits !~ '^[0-9]{14}$' then raise exception 'Invalid document' using errcode='22023';end if;
 if char_length(trim(coalesce(p_address,''))) not between 5 and 300 then raise exception 'Invalid address' using errcode='22023';end if;
 if p_method not in ('boleto','pix') or p_day is null or p_day not between 1 and 28 then raise exception 'Invalid payment' using errcode='22023';end if;
 insert into proguard_private.nautical_owner_billing(customer_id,document,address,first_payment,pay_method,pay_day)
 values(p_customer,digits,trim(p_address),coalesce(p_first,false),p_method,p_day)
 on conflict (customer_id) do update set document=excluded.document,address=excluded.address,first_payment=excluded.first_payment,pay_method=excluded.pay_method,pay_day=excluded.pay_day,updated_at=now();
end $$;
revoke execute on function proguard_private.nautical_owner_billing_put(uuid,text,text,boolean,text,integer) from public,anon,authenticated;

create function proguard_private.nautical_berth_add_block(p_code text) returns text
language plpgsql security definer set search_path='' as $$
declare letter text:=upper(trim(coalesce(p_code,'')));
begin
 if not proguard_private.nautical_staff() then raise exception 'Access denied' using errcode='42501';end if;
 if letter !~ '^[A-Z]$' then raise exception 'Invalid block' using errcode='22023';end if;
 insert into proguard_private.nautical_berth_blocks(code) values(letter) on conflict (code) do nothing;
 return letter;
end $$;
revoke execute on function proguard_private.nautical_berth_add_block(text) from public,anon,authenticated;

create function proguard_private.nautical_slip_assign(p_vessel uuid,p_block text,p_code text) returns boolean
language plpgsql security definer set search_path='' as $$
declare v proguard_private.nautical_vessels%rowtype; block text:=upper(trim(coalesce(p_block,''))); code text:=upper(trim(coalesce(p_code,'')));
begin
 select * into v from proguard_private.nautical_vessels where id=p_vessel;
 if not found or not proguard_private.nautical_can_vessel(v.department_id,v.department_ids) then raise exception 'Access denied' using errcode='42501';end if;
 if block='' and code='' then
  update proguard_private.nautical_slips set vessel_id=null where vessel_id=p_vessel;
  return true;
 end if;
 if block !~ '^[A-Z]$' or code !~ '^[A-Z][0-9]{1,3}$' or left(code,1)<>block then raise exception 'Invalid berth' using errcode='22023';end if;
 if not exists(select 1 from proguard_private.nautical_berth_blocks where nautical_berth_blocks.code=block) then raise exception 'Unknown block' using errcode='22023';end if;
 if exists(select 1 from proguard_private.nautical_slips where nautical_slips.code=code and vessel_id is not null and vessel_id<>p_vessel) then raise exception 'Occupied berth' using errcode='23505';end if;
 update proguard_private.nautical_slips set vessel_id=null where vessel_id=p_vessel and nautical_slips.code<>code;
 insert into proguard_private.nautical_slips(code,block_code,vessel_id) values(code,block,p_vessel)
 on conflict (code) do update set block_code=excluded.block_code,vessel_id=excluded.vessel_id;
 return true;
end $$;
revoke execute on function proguard_private.nautical_slip_assign(uuid,text,text) from public,anon,authenticated;

create function proguard_private.nautical_garage_read() returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if not proguard_private.nautical_staff() then raise exception 'Access denied' using errcode='42501';end if;
 return jsonb_build_object(
  'blocks',(select coalesce(jsonb_agg(b.code order by b.code),'[]'::jsonb) from proguard_private.nautical_berth_blocks b),
  'slips',(select coalesce(jsonb_agg(jsonb_build_object(
    'code',s.code,'block',s.block_code,'occupied',s.vessel_id is not null,
    'vessel_id',case when v.id is not null and proguard_private.nautical_can_vessel(v.department_id,v.department_ids) then v.id end,
    'name',case when v.id is not null and proguard_private.nautical_can_vessel(v.department_id,v.department_ids) then v.name end,
    'registration',case when v.id is not null and proguard_private.nautical_can_vessel(v.department_id,v.department_ids) then v.registration end,
    'owner_name',case when v.id is not null and proguard_private.nautical_can_vessel(v.department_id,v.department_ids) then o.name end,
    'stage',case when v.id is not null and proguard_private.nautical_can_vessel(v.department_id,v.department_ids) then c.stage end,
    'fuel_percent',case when v.id is not null and proguard_private.nautical_can_vessel(v.department_id,v.department_ids) then v.fuel_percent end,
    'has_photo',case when v.id is not null and proguard_private.nautical_can_vessel(v.department_id,v.department_ids) then exists(select 1 from proguard_private.nautical_photos p where p.vessel_id=v.id) else false end,
    'version',case when v.id is not null and proguard_private.nautical_can_vessel(v.department_id,v.department_ids) then v.version end
   ) order by s.code),'[]'::jsonb)
   from proguard_private.nautical_slips s
   left join proguard_private.nautical_vessels v on v.id=s.vessel_id
   left join public.customers o on o.id=v.owner_id
   left join lateral (select stage from proguard_private.nautical_cycles c0 where c0.vessel_id=v.id order by c0.requested_at desc limit 1) c on true)
 );
end $$;
revoke execute on function proguard_private.nautical_garage_read() from public,anon,authenticated;

create function public.nautical_owner_billing_put(p_customer uuid,p_document text,p_address text,p_first boolean,p_method text,p_day integer) returns void
language sql security invoker set search_path='' as $$ select proguard_private.nautical_owner_billing_put(p_customer,p_document,p_address,p_first,p_method,p_day) $$;
create function public.nautical_berth_add_block(p_code text) returns text
language sql security invoker set search_path='' as $$ select proguard_private.nautical_berth_add_block(p_code) $$;
create function public.nautical_slip_assign(p_vessel uuid,p_block text,p_code text) returns boolean
language sql security invoker set search_path='' as $$ select proguard_private.nautical_slip_assign(p_vessel,p_block,p_code) $$;
create function public.nautical_garage_read() returns jsonb
language sql security invoker set search_path='' as $$ select proguard_private.nautical_garage_read() $$;
revoke execute on function public.nautical_owner_billing_put(uuid,text,text,boolean,text,integer),public.nautical_berth_add_block(text),public.nautical_slip_assign(uuid,text,text),public.nautical_garage_read() from public,anon;
grant execute on function
 proguard_private.nautical_staff(),proguard_private.nautical_owner_billing_put(uuid,text,text,boolean,text,integer),proguard_private.nautical_berth_add_block(text),proguard_private.nautical_slip_assign(uuid,text,text),proguard_private.nautical_garage_read(),
 public.nautical_owner_billing_put(uuid,text,text,boolean,text,integer),public.nautical_berth_add_block(text),public.nautical_slip_assign(uuid,text,text),public.nautical_garage_read()
to authenticated;
