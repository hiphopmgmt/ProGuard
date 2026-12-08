
create table public.business_partners(
 id uuid primary key default gen_random_uuid(),department_id uuid not null references public.departments(id),
 name text not null check(char_length(trim(name)) between 2 and 160),category text not null check(category in ('licensing','tourism','referral','service','other')),
 contact text check(char_length(contact)<=254),agreement_reference text check(char_length(agreement_reference)<=500),
 active boolean not null default true,created_by uuid not null,created_at timestamptz not null default now()
);
create table public.sales_opportunities(
 id uuid primary key default gen_random_uuid(),department_id uuid not null references public.departments(id),customer_id uuid not null references public.customers(id),partner_id uuid references public.business_partners(id),
 title text not null check(char_length(trim(title)) between 2 and 160),estimated_minor bigint check(estimated_minor between 0 and 1000000000000),
 stage text not null default 'new' check(stage in ('new','qualified','proposal','negotiation','won','lost')),
 next_followup date,version integer not null default 1 check(version>=1),created_by uuid not null,created_at timestamptz not null default now(),updated_at timestamptz not null default now(),request_key uuid not null,unique(created_by,request_key)
);
create table public.sales_stage_events(
 id uuid primary key default gen_random_uuid(),opportunity_id uuid not null references public.sales_opportunities(id),department_id uuid not null references public.departments(id),version integer not null,
 stage text not null check(stage in ('new','qualified','proposal','negotiation','won','lost')),note text not null check(char_length(trim(note)) between 2 and 1000),
 actor_id uuid not null,created_at timestamptz not null default now(),unique(opportunity_id,version)
);
create index partners_dept_idx on public.business_partners(department_id);
create index opportunities_dept_idx on public.sales_opportunities(department_id,stage);
create index opportunities_customer_idx on public.sales_opportunities(customer_id);
create index opportunities_partner_idx on public.sales_opportunities(partner_id);
create index sales_events_dept_idx on public.sales_stage_events(department_id);
alter table public.business_partners enable row level security;
alter table public.sales_opportunities enable row level security;
alter table public.sales_stage_events enable row level security;
revoke all on public.business_partners,public.sales_opportunities,public.sales_stage_events from public,anon,authenticated;
grant select on public.business_partners,public.sales_opportunities,public.sales_stage_events to authenticated;
create policy partners_read on public.business_partners for select to authenticated using(public.can_access_crm(department_id));
create policy sales_read on public.sales_opportunities for select to authenticated using(public.can_access_crm(department_id));
create policy sales_events_read on public.sales_stage_events for select to authenticated using(public.can_access_crm(department_id));
create trigger partner_audit after insert or update on public.business_partners for each row execute function proguard_private.erp_record_audit();
create trigger sales_audit after insert or update on public.sales_opportunities for each row execute function proguard_private.erp_record_audit();
create function proguard_private.manage_partner(p_operation text,p_data jsonb) returns uuid language plpgsql security definer set search_path='' as $$
declare d uuid;v uuid;a uuid:=auth.uid();
begin
 if a is null or jsonb_typeof(p_data) is distinct from 'object' then raise exception 'Invalid partner operation' using errcode='22023';end if;
 if p_operation='create' then
 d:=(p_data->>'department_id')::uuid;
 if not public.can_manage_catalog(d) then raise exception 'Access denied' using errcode='42501';end if;
 insert into public.business_partners(department_id,name,category,contact,agreement_reference,created_by) values(d,trim(p_data->>'name'),p_data->>'category',nullif(trim(p_data->>'contact'),''),nullif(trim(p_data->>'agreement_reference'),''),a) returning id into v;
 elsif p_operation='active' then
 select department_id into d from public.business_partners where id=(p_data->>'id')::uuid for update;
 if not found or not public.can_manage_catalog(d) then raise exception 'Access denied' using errcode='42501';end if;
 update public.business_partners set active=(p_data->>'active')::boolean where id=(p_data->>'id')::uuid returning id into v;
 else raise exception 'Invalid partner operation' using errcode='22023';end if;
 return v;
end; $$;
create function proguard_private.create_opportunity(p_customer uuid,p_partner uuid,p_title text,p_estimate bigint,p_followup date,p_key uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare c public.customers%rowtype;o public.sales_opportunities%rowtype;a uuid:=auth.uid();
begin
 if a is null or p_key is null or p_title is null then raise exception 'Invalid opportunity' using errcode='22023';end if;
 select * into c from public.customers where id=p_customer and archived_at is null;
 if not found or not public.can_access_crm(c.department_id) then raise exception 'Access denied' using errcode='42501';end if;
 if p_partner is not null and not exists(select 1 from public.business_partners where id=p_partner and department_id=c.department_id and active) then raise exception 'Incompatible partner' using errcode='23514';end if;
 insert into public.sales_opportunities(department_id,customer_id,partner_id,title,estimated_minor,next_followup,created_by,request_key) values(c.department_id,c.id,p_partner,trim(p_title),p_estimate,p_followup,a,p_key) on conflict(created_by,request_key) do nothing returning * into o;
 if not found then
 select * into o from public.sales_opportunities where created_by=a and request_key=p_key;
 if o.customer_id<>p_customer or o.partner_id is distinct from p_partner or o.title<>trim(p_title) or o.estimated_minor is distinct from p_estimate or o.next_followup is distinct from p_followup then raise exception 'Idempotency conflict' using errcode='23505';end if;
 return o.id;
 end if;
 insert into public.sales_stage_events(opportunity_id,department_id,version,stage,note,actor_id) values(o.id,o.department_id,1,'new','Opportunity created',a);
 return o.id;
end; $$;
create function proguard_private.advance_opportunity(p_id uuid,p_version integer,p_stage text,p_note text,p_followup date) returns text language plpgsql security definer set search_path='' as $$
declare o public.sales_opportunities%rowtype;a uuid:=auth.uid();
begin
 if a is null or p_stage is null or p_note is null or char_length(trim(p_note)) not between 2 and 1000 then raise exception 'Invalid transition' using errcode='22023';end if;
 select * into o from public.sales_opportunities where id=p_id for update;
 if not found or not public.can_access_crm(o.department_id) then raise exception 'Access denied' using errcode='42501';end if;
 if p_version is null or p_version<>o.version or o.stage in ('won','lost') then raise exception 'Invalid version or closed opportunity' using errcode='23514';end if;
 if not (p_stage='lost' or (o.stage='new' and p_stage='qualified') or (o.stage='qualified' and p_stage='proposal') or (o.stage='proposal' and p_stage='negotiation') or (o.stage='negotiation' and p_stage='won')) then raise exception 'Invalid stage transition' using errcode='23514';end if;
 update public.sales_opportunities set stage=p_stage,version=version+1,updated_at=now(),next_followup=case when p_stage in ('won','lost') then null else p_followup end where id=o.id;
 insert into public.sales_stage_events(opportunity_id,department_id,version,stage,note,actor_id) values(o.id,o.department_id,o.version+1,p_stage,trim(p_note),a);
 insert into proguard_private.outbox(event_key,aggregate_id,event_type,payload) values(o.id::text||':'||(o.version+1),o.id,'sales.'||p_stage,jsonb_build_object('opportunity_id',o.id,'version',o.version+1));
 return p_stage;
end; $$;
revoke all on function proguard_private.manage_partner(text,jsonb) from public,anon,authenticated;grant execute on function proguard_private.manage_partner(text,jsonb) to authenticated;create function public.manage_partner(p_operation text,p_data jsonb) returns uuid language sql security invoker set search_path='' as $$ select proguard_private.manage_partner(p_operation,p_data); $$;revoke all on function public.manage_partner(text,jsonb) from public,anon,authenticated;grant execute on function public.manage_partner(text,jsonb) to authenticated;
revoke all on function proguard_private.create_opportunity(uuid,uuid,text,bigint,date,uuid) from public,anon,authenticated;grant execute on function proguard_private.create_opportunity(uuid,uuid,text,bigint,date,uuid) to authenticated;create function public.create_opportunity(p_customer uuid,p_partner uuid,p_title text,p_estimate bigint,p_followup date,p_key uuid) returns uuid language sql security invoker set search_path='' as $$ select proguard_private.create_opportunity(p_customer,p_partner,p_title,p_estimate,p_followup,p_key); $$;revoke all on function public.create_opportunity(uuid,uuid,text,bigint,date,uuid) from public,anon,authenticated;grant execute on function public.create_opportunity(uuid,uuid,text,bigint,date,uuid) to authenticated;
revoke all on function proguard_private.advance_opportunity(uuid,integer,text,text,date) from public,anon,authenticated;grant execute on function proguard_private.advance_opportunity(uuid,integer,text,text,date) to authenticated;create function public.advance_opportunity(p_id uuid,p_version integer,p_stage text,p_note text,p_followup date) returns text language sql security invoker set search_path='' as $$ select proguard_private.advance_opportunity(p_id,p_version,p_stage,p_note,p_followup); $$;revoke all on function public.advance_opportunity(uuid,integer,text,text,date) from public,anon,authenticated;grant execute on function public.advance_opportunity(uuid,integer,text,text,date) to authenticated;