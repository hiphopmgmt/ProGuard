-- Sprint 24: policy-backed commercial offers, staff-confirmed acceptance, atomic conversion.
create table proguard_private.mary_sales_policies(
 service_id uuid primary key references proguard_private.services(id),
 version bigint not null default 1 check(version>0),
 enabled boolean not null default false,
 deposit_bps integer not null check(deposit_bps between 1 and 10000),
 max_party integer not null check(max_party between 1 and 500),
 duration_step integer not null check(duration_step between 1 and 1440),
 max_minutes integer not null check(max_minutes between 1 and 43200),
 horizon_days integer not null check(horizon_days between 1 and 365),
 quote_minutes integer not null check(quote_minutes between 5 and 120),
 terms_reference text not null check(char_length(trim(terms_reference)) between 3 and 400),
 approved_by uuid not null,
 updated_at timestamptz not null default clock_timestamp()
);
alter table proguard_private.mary_sales_policies enable row level security;
revoke all on proguard_private.mary_sales_policies from public,anon,authenticated,service_role;
create table proguard_private.mary_sales_quotes(
 id uuid primary key default gen_random_uuid(),
 department_id uuid not null references public.departments(id),
 customer_id uuid not null references public.customers(id),
 service_id uuid not null references proguard_private.services(id),
 resource_id uuid not null references proguard_private.booking_resources(id),
 thread_id uuid references proguard_private.mary_threads(id),
 price_id uuid not null references proguard_private.service_prices(id),
 policy_version bigint not null,
 service_start timestamptz not null, service_end timestamptz not null,
 party_size integer not null check(party_size between 1 and 500),
 total_minor bigint not null check(total_minor between 1 and 1000000000000),
 required_minor bigint not null check(required_minor between 1 and total_minor),
 terms_reference text not null,
 status text not null default 'offered' check(status in ('offered','converted','withdrawn')),
 created_by uuid not null, request_key uuid not null,
 created_at timestamptz not null default clock_timestamp(),
 expires_at timestamptz not null,
 booking_id uuid unique references proguard_private.bookings(id),
 acceptance_ref text,
 accepted_by uuid,
 accepted_at timestamptz,
 unique(created_by,request_key),
 check(service_end>service_start),
 check((status='converted')=(booking_id is not null and acceptance_ref is not null and accepted_by is not null and accepted_at is not null))
);
alter table proguard_private.mary_sales_quotes enable row level security;
revoke all on proguard_private.mary_sales_quotes from public,anon,authenticated,service_role;
create index mary_sales_quotes_scope on proguard_private.mary_sales_quotes(department_id,created_at desc);
create index mary_sales_quotes_customer on proguard_private.mary_sales_quotes(customer_id,created_at desc);
create table proguard_private.mary_sales_events(
 id uuid primary key default gen_random_uuid(),
 quote_id uuid not null references proguard_private.mary_sales_quotes(id),
 actor_id uuid not null, operation text not null,
 occurred_at timestamptz not null default clock_timestamp()
);
alter table proguard_private.mary_sales_events enable row level security;
revoke all on proguard_private.mary_sales_events from public,anon,authenticated,service_role;
create function proguard_private.manage_mary_sales_policy(p_service uuid,p_enabled boolean,p_deposit integer,p_party integer,p_step integer,p_max integer,p_horizon integer,p_quote integer,p_terms text) returns bigint language plpgsql security definer set search_path='' as $$
declare s proguard_private.services%rowtype;v bigint;
begin
 select * into s from proguard_private.services where id=p_service for update;
 if auth.uid() is null or not found or not public.can_manage_catalog(s.department_id) then raise exception 'Policy access denied' using errcode='42501';end if;
 if p_enabled is null or p_deposit is null or p_deposit not between 1 and 10000 or p_party is null or p_party not between 1 and 500 or p_step is null or p_step not between 1 and 1440 or p_max is null or p_max not between p_step and 43200 or p_horizon is null or p_horizon not between 1 and 365 or p_quote is null or p_quote not between 5 and 120 or p_terms is null or char_length(trim(p_terms)) not between 3 and 400 then raise exception 'Invalid policy' using errcode='22023';end if;
 if p_enabled and (s.pricing_unit not in ('hour','person','session','fixed') or not s.active or p_max<coalesce(s.minimum_minutes,1)) then raise exception 'Service requires manual quotation or publication' using errcode='23514';end if;
 insert into proguard_private.mary_sales_policies(service_id,enabled,deposit_bps,max_party,duration_step,max_minutes,horizon_days,quote_minutes,terms_reference,approved_by)
 values(s.id,p_enabled,p_deposit,p_party,p_step,p_max,p_horizon,p_quote,trim(p_terms),auth.uid())
 on conflict(service_id) do update set version=proguard_private.mary_sales_policies.version+1,enabled=excluded.enabled,deposit_bps=excluded.deposit_bps,max_party=excluded.max_party,duration_step=excluded.duration_step,max_minutes=excluded.max_minutes,horizon_days=excluded.horizon_days,quote_minutes=excluded.quote_minutes,terms_reference=excluded.terms_reference,approved_by=auth.uid(),updated_at=clock_timestamp() returning version into v;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),s.id,'mary_sales_policy','update');
 return v;
end; $$;
revoke all on function proguard_private.manage_mary_sales_policy(uuid,boolean,integer,integer,integer,integer,integer,integer,text) from public,anon,authenticated,service_role;
grant execute on function proguard_private.manage_mary_sales_policy(uuid,boolean,integer,integer,integer,integer,integer,integer,text) to authenticated;
create function public.manage_mary_sales_policy(p_service uuid,p_enabled boolean,p_deposit integer,p_party integer,p_step integer,p_max integer,p_horizon integer,p_quote integer,p_terms text) returns bigint language sql security invoker set search_path='' as $$ select proguard_private.manage_mary_sales_policy(p_service,p_enabled,p_deposit,p_party,p_step,p_max,p_horizon,p_quote,p_terms); $$;
revoke all on function public.manage_mary_sales_policy(uuid,boolean,integer,integer,integer,integer,integer,integer,text) from public,anon,authenticated,service_role;
grant execute on function public.manage_mary_sales_policy(uuid,boolean,integer,integer,integer,integer,integer,integer,text) to authenticated;
create function proguard_private.mary_sales_policies_read() returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(to_jsonb(x) order by x.name),'[]'::jsonb) from (
 select s.id service_id,s.name,s.code,s.active,s.pricing_unit,p.version,p.enabled,p.deposit_bps,p.max_party,p.duration_step,p.max_minutes,p.horizon_days,p.quote_minutes,p.terms_reference
 from proguard_private.services s left join proguard_private.mary_sales_policies p on p.service_id=s.id where auth.uid() is not null and public.can_manage_catalog(s.department_id) order by s.name,s.id limit 500)x;
$$;
revoke all on function proguard_private.mary_sales_policies_read() from public,anon,authenticated,service_role;
grant execute on function proguard_private.mary_sales_policies_read() to authenticated;
create function public.mary_sales_policies_read() returns jsonb language sql stable security invoker set search_path='' as $$ select proguard_private.mary_sales_policies_read(); $$;
revoke all on function public.mary_sales_policies_read() from public,anon,authenticated,service_role;
grant execute on function public.mary_sales_policies_read() to authenticated;
-- On-demand, scoped expiry. The exclusion constraint remains authoritative, even if a locked row cannot be expired yet.
create function proguard_private.mary_expire_department(p_dept uuid) returns integer language plpgsql security definer set search_path='' as $$
declare b proguard_private.bookings%rowtype;n integer:=0;
begin
 if auth.uid() is null or not public.can_access_crm(p_dept) then raise exception 'Access denied' using errcode='42501';end if;
 for b in select * from proguard_private.bookings where department_id=p_dept and status in ('HELD','PENDING_PAYMENT') and hold_expires_at<=clock_timestamp() order by hold_expires_at,id limit 100 for update skip locked loop
 update proguard_private.bookings set status='EXPIRED',version=version+1 where id=b.id;
 update proguard_private.booking_allocations set blocks=false where booking_id=b.id and reason='booking';
 insert into proguard_private.booking_events(booking_id,version,actor_id,event_type,prior_status,next_status) values(b.id,b.version+1,auth.uid(),'EXPIRE',b.status,'EXPIRED');
 insert into proguard_private.outbox(event_key,aggregate_id,event_type,payload) values(b.id::text||':'||(b.version+1),b.id,'booking.expired',jsonb_build_object('booking_id',b.id,'version',b.version+1));
 n:=n+1;
 end loop;
 return n;
end; $$;
revoke all on function proguard_private.mary_expire_department(uuid) from public,anon,authenticated,service_role;
-- Exact prices only. No discounts, rounding of durations, estimated nights, overlapping prices, or invented conditions.
create function proguard_private.mary_sales_calculate(p_service uuid,p_start timestamptz,p_end timestamptz,p_party integer) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare s proguard_private.services%rowtype;p proguard_private.mary_sales_policies%rowtype;pr proguard_private.service_prices%rowtype;n integer;mins numeric;units numeric;total numeric;required numeric;
begin
 select * into s from proguard_private.services where id=p_service and active;
 if auth.uid() is null or not found or not public.can_access_crm(s.department_id) then raise exception 'Service access denied' using errcode='42501';end if;
 select * into p from proguard_private.mary_sales_policies where service_id=s.id and enabled;
 if not found or s.pricing_unit not in ('hour','person','session','fixed') then return jsonb_build_object('status','manual_review','reason','policy_missing_or_manual_pricing');end if;
 if p_start is null or p_end is null or p_party is null or p_party not between 1 and p.max_party or p_start<=now() or p_end<=p_start or p_end>now()+make_interval(days=>p.horizon_days) then return jsonb_build_object('status','manual_review','reason','interval_or_capacity');end if;
 mins:=extract(epoch from (p_end-p_start))/60;
 if mins<>trunc(mins) or mins<coalesce(s.minimum_minutes,1) or mins>p.max_minutes or mod(mins,p.duration_step)<>0 then return jsonb_build_object('status','manual_review','reason','duration');end if;
 select count(*) into n from proguard_private.service_prices x where x.service_id=s.id and x.valid_from<=now() and (x.valid_until is null or x.valid_until>=p_end);
 if n<>1 then return jsonb_build_object('status','manual_review','reason','price_missing_or_ambiguous');end if;
 select * into pr from proguard_private.service_prices x where x.service_id=s.id and x.valid_from<=now() and (x.valid_until is null or x.valid_until>=p_end);
 units:=case s.pricing_unit when 'hour' then mins/60 when 'person' then p_party else 1 end;
 total:=pr.amount_minor*units;
 if total<>trunc(total) or total not between 1 and 1000000000000 then return jsonb_build_object('status','manual_review','reason','amount_requires_review');end if;
 required:=ceil(total*p.deposit_bps/10000);
 return jsonb_build_object('status','priced','service_id',s.id,'department_id',s.department_id,'service_name',s.name,'price_id',pr.id,'policy_version',p.version,'total_minor',total::bigint,'required_minor',required::bigint,'currency','BRL','terms_reference',p.terms_reference,'quote_minutes',p.quote_minutes,'pricing_unit',s.pricing_unit);
end; $$;
revoke all on function proguard_private.mary_sales_calculate(uuid,timestamptz,timestamptz,integer) from public,anon,authenticated,service_role;
create function proguard_private.mary_sales_availability(p_service uuid,p_start timestamptz,p_end timestamptz,p_party integer) returns jsonb language plpgsql security definer set search_path='' as $$
declare v jsonb;d uuid;resources jsonb;
begin
 v:=proguard_private.mary_sales_calculate(p_service,p_start,p_end,p_party);
 if v->>'status'<>'priced' then return v;end if;
 d:=(v->>'department_id')::uuid;
 perform proguard_private.mary_expire_department(d);
 select coalesce(jsonb_agg(to_jsonb(x)),'[]'::jsonb) into resources from proguard_private.find_exclusive_resources(p_service,p_start,p_end)x;
 return v||jsonb_build_object('resources',resources,'checked_at',clock_timestamp(),'status',case when jsonb_array_length(resources)>0 then 'candidate' else 'unavailable' end);
end; $$;
revoke all on function proguard_private.mary_sales_availability(uuid,timestamptz,timestamptz,integer) from public,anon,authenticated,service_role;
grant execute on function proguard_private.mary_sales_availability(uuid,timestamptz,timestamptz,integer) to authenticated;
create function public.mary_sales_availability(p_service uuid,p_start timestamptz,p_end timestamptz,p_party integer) returns jsonb language sql security invoker set search_path='' as $$ select proguard_private.mary_sales_availability(p_service,p_start,p_end,p_party); $$;
revoke all on function public.mary_sales_availability(uuid,timestamptz,timestamptz,integer) from public,anon,authenticated,service_role;
grant execute on function public.mary_sales_availability(uuid,timestamptz,timestamptz,integer) to authenticated;
-- A thread is an optional staff-side attribution, not authority to perform a customer action.
create function proguard_private.mary_sales_identity(p_thread uuid,p_customer uuid,p_dept uuid) returns boolean language sql stable security invoker set search_path='' as $$
 select p_thread is null or exists(select 1 from proguard_private.mary_threads t join proguard_private.mary_customer_links l on l.thread_id=t.id and l.state='verified' and l.expires_at>now() and l.customer_id=p_customer
 where t.id=p_thread and t.department_id=p_dept and (t.state='review_only' or t.owner_id=auth.uid() or public.can_manage_catalog(p_dept)));
$$;
revoke all on function proguard_private.mary_sales_identity(uuid,uuid,uuid) from public,anon,authenticated,service_role;
create function proguard_private.create_mary_quote(p_customer uuid,p_service uuid,p_resource uuid,p_start timestamptz,p_end timestamptz,p_party integer,p_thread uuid,p_key uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare s proguard_private.services%rowtype;q proguard_private.mary_sales_quotes%rowtype;v jsonb;v_id uuid;
begin
 if auth.uid() is null or p_key is null then raise exception 'Invalid quote' using errcode='22023';end if;
 select * into s from proguard_private.services where id=p_service for share;
 if not found or not public.can_access_crm(s.department_id) then raise exception 'Access denied' using errcode='42501';end if;
 if not exists(select 1 from public.customers c where c.id=p_customer and c.department_id=s.department_id and c.archived_at is null) or not proguard_private.mary_sales_identity(p_thread,p_customer,s.department_id) then raise exception 'Customer identity or scope invalid' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text||':'||p_key::text,0));
 select * into q from proguard_private.mary_sales_quotes where created_by=auth.uid() and request_key=p_key;
 if found then
 if (q.customer_id,q.service_id,q.resource_id,q.service_start,q.service_end,q.party_size,q.thread_id) is distinct from (p_customer,p_service,p_resource,p_start,p_end,p_party,p_thread) then raise exception 'Idempotency conflict' using errcode='23505';end if;
 return q.id;end if;
 v:=proguard_private.mary_sales_availability(p_service,p_start,p_end,p_party);
 if v->>'status'<>'candidate' or not exists(select 1 from jsonb_array_elements(v->'resources')x where x->>'id'=p_resource::text) then raise exception 'Offer needs review or resource unavailable' using errcode='23514';end if;
 insert into proguard_private.mary_sales_quotes(department_id,customer_id,service_id,resource_id,thread_id,price_id,policy_version,service_start,service_end,party_size,total_minor,required_minor,terms_reference,created_by,request_key,expires_at)
 values(s.department_id,p_customer,s.id,p_resource,p_thread,(v->>'price_id')::uuid,(v->>'policy_version')::bigint,p_start,p_end,p_party,(v->>'total_minor')::bigint,(v->>'required_minor')::bigint,v->>'terms_reference',auth.uid(),p_key,least(clock_timestamp()+make_interval(mins=>(v->>'quote_minutes')::int),p_start)) returning id into v_id;
 insert into proguard_private.mary_sales_events(quote_id,actor_id,operation) values(v_id,auth.uid(),'offer_created');
 return v_id;
end; $$;
revoke all on function proguard_private.create_mary_quote(uuid,uuid,uuid,timestamptz,timestamptz,integer,uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function proguard_private.create_mary_quote(uuid,uuid,uuid,timestamptz,timestamptz,integer,uuid,uuid) to authenticated;
create function public.create_mary_quote(p_customer uuid,p_service uuid,p_resource uuid,p_start timestamptz,p_end timestamptz,p_party integer,p_thread uuid,p_key uuid) returns uuid language sql security invoker set search_path='' as $$ select proguard_private.create_mary_quote(p_customer,p_service,p_resource,p_start,p_end,p_party,p_thread,p_key); $$;
revoke all on function public.create_mary_quote(uuid,uuid,uuid,timestamptz,timestamptz,integer,uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.create_mary_quote(uuid,uuid,uuid,timestamptz,timestamptz,integer,uuid,uuid) to authenticated;
create function proguard_private.convert_mary_quote(p_id uuid,p_evidence text) returns jsonb language plpgsql security definer set search_path='' as $$
declare q proguard_private.mary_sales_quotes%rowtype;v jsonb;b jsonb;s uuid;
begin
 select * into q from proguard_private.mary_sales_quotes where id=p_id for update;
 if auth.uid() is null or not found or not public.can_access_crm(q.department_id) then raise exception 'Access denied' using errcode='42501';end if;
 if p_evidence is null or char_length(trim(p_evidence)) not between 3 and 160 then raise exception 'Acceptance evidence required' using errcode='22023';end if;
 if q.status='converted' then
 if q.acceptance_ref<>trim(p_evidence) then raise exception 'Acceptance conflict' using errcode='23505';end if;
 select jsonb_build_object('id',b0.id,'status',b0.status,'version',b0.version,'hold_expires_at',b0.hold_expires_at) into b from proguard_private.bookings b0 where b0.id=q.booking_id;return b;end if;
 if q.status<>'offered' or q.expires_at<=clock_timestamp() then raise exception 'Offer expired or withdrawn' using errcode='23514';end if;
 if not exists(select 1 from public.customers c where c.id=q.customer_id and c.department_id=q.department_id and c.archived_at is null) or not proguard_private.mary_sales_identity(q.thread_id,q.customer_id,q.department_id) then raise exception 'Identity invalid' using errcode='42501';end if;
 select id into s from proguard_private.services where id=q.service_id for share;
 v:=proguard_private.mary_sales_availability(q.service_id,q.service_start,q.service_end,q.party_size);
 if v->>'status'<>'candidate' or (v->>'policy_version')::bigint is distinct from q.policy_version or (v->>'price_id')::uuid is distinct from q.price_id or (v->>'total_minor')::bigint is distinct from q.total_minor or (v->>'required_minor')::bigint is distinct from q.required_minor or not exists(select 1 from jsonb_array_elements(v->'resources')x where x->>'id'=q.resource_id::text) then raise exception 'Offer changed or unavailable; requote' using errcode='23514';end if;
 b:=proguard_private.create_booking_hold(q.customer_id,q.service_id,q.resource_id,q.service_start,q.service_end,'maryquote-'||q.id::text);
 update proguard_private.mary_sales_quotes set status='converted',booking_id=(b->>'id')::uuid,acceptance_ref=trim(p_evidence),accepted_by=auth.uid(),accepted_at=clock_timestamp() where id=q.id;
 insert into proguard_private.mary_sales_events(quote_id,actor_id,operation) values(q.id,auth.uid(),'accepted_hold');
 return b;
end; $$;
revoke all on function proguard_private.convert_mary_quote(uuid,text) from public,anon,authenticated,service_role;
grant execute on function proguard_private.convert_mary_quote(uuid,text) to authenticated;
create function public.convert_mary_quote(p_id uuid,p_evidence text) returns jsonb language sql security invoker set search_path='' as $$ select proguard_private.convert_mary_quote(p_id,p_evidence); $$;
revoke all on function public.convert_mary_quote(uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.convert_mary_quote(uuid,text) to authenticated;
-- Do not allow manual terms to silently change a converted quote.
create function proguard_private.mary_guard_quote_terms() returns trigger language plpgsql security definer set search_path='' as $$
declare q proguard_private.mary_sales_quotes%rowtype;
begin
 select * into q from proguard_private.mary_sales_quotes where booking_id=new.booking_id;
 if found and (new.total_minor<>q.total_minor or new.required_minor<>q.required_minor or new.terms_reference<>q.terms_reference) then raise exception 'Quoted terms cannot be overridden' using errcode='23514';end if;
 return new;
end; $$;
revoke all on function proguard_private.mary_guard_quote_terms() from public,anon,authenticated,service_role;
create trigger mary_guard_quote_terms before insert or update on proguard_private.booking_payment_terms for each row execute function proguard_private.mary_guard_quote_terms();
create function proguard_private.approve_mary_quote_terms(p_id uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare q proguard_private.mary_sales_quotes%rowtype;b proguard_private.bookings%rowtype;
begin
 select * into q from proguard_private.mary_sales_quotes where id=p_id;
 if auth.uid() is null or not found or not public.can_manage_catalog(q.department_id) then raise exception 'Access denied' using errcode='42501';end if;
 if q.status<>'converted' then raise exception 'No accepted hold' using errcode='23514';end if;
 select * into b from proguard_private.bookings where id=q.booking_id;
 return proguard_private.set_booking_terms(b.id,b.version,q.total_minor,q.required_minor,q.terms_reference);
end; $$;
revoke all on function proguard_private.approve_mary_quote_terms(uuid) from public,anon,authenticated,service_role;
grant execute on function proguard_private.approve_mary_quote_terms(uuid) to authenticated;
create function public.approve_mary_quote_terms(p_id uuid) returns jsonb language sql security invoker set search_path='' as $$ select proguard_private.approve_mary_quote_terms(p_id); $$;
revoke all on function public.approve_mary_quote_terms(uuid) from public,anon,authenticated,service_role;
grant execute on function public.approve_mary_quote_terms(uuid) to authenticated;
create function proguard_private.withdraw_mary_quote(p_id uuid) returns boolean language plpgsql security definer set search_path='' as $$
declare q proguard_private.mary_sales_quotes%rowtype;
begin
 select * into q from proguard_private.mary_sales_quotes where id=p_id for update;
 if auth.uid() is null or not found or not public.can_access_crm(q.department_id) then raise exception 'Access denied' using errcode='42501';end if;
 if q.status='withdrawn' then return true;end if;
 if q.status<>'offered' then raise exception 'Booking already created' using errcode='23514';end if;
 update proguard_private.mary_sales_quotes set status='withdrawn' where id=q.id;
 insert into proguard_private.mary_sales_events(quote_id,actor_id,operation) values(q.id,auth.uid(),'withdrawn');return true;
end; $$;
revoke all on function proguard_private.withdraw_mary_quote(uuid) from public,anon,authenticated,service_role;
grant execute on function proguard_private.withdraw_mary_quote(uuid) to authenticated;
create function public.withdraw_mary_quote(p_id uuid) returns boolean language sql security invoker set search_path='' as $$ select proguard_private.withdraw_mary_quote(p_id); $$;
revoke all on function public.withdraw_mary_quote(uuid) from public,anon,authenticated,service_role;
grant execute on function public.withdraw_mary_quote(uuid) to authenticated;
create function proguard_private.mary_sales_quotes_read(p_customer uuid default null,p_thread uuid default null) returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc),'[]'::jsonb) from (
 select q.id,q.customer_id,c.name customer_name,q.thread_id,q.service_id,s.name service_name,r.name resource_name,q.service_start,q.service_end,q.party_size,q.total_minor,q.required_minor,q.terms_reference,case when q.status='offered' and q.expires_at<=now() then 'expired' else q.status end status,q.expires_at,q.booking_id,b.status booking_status,b.hold_expires_at,bc.code booking_code,t.draft_id is not null payment_terms_registered,q.created_at,public.can_manage_catalog(q.department_id) can_manage
 from proguard_private.mary_sales_quotes q join public.customers c on c.id=q.customer_id and c.archived_at is null join proguard_private.services s on s.id=q.service_id join proguard_private.booking_resources r on r.id=q.resource_id
 left join proguard_private.bookings b on b.id=q.booking_id left join proguard_private.booking_codes bc on bc.booking_id=b.id and bc.is_current left join proguard_private.booking_payment_terms t on t.booking_id=b.id
 where auth.uid() is not null and public.can_access_crm(q.department_id) and (p_customer is null or q.customer_id=p_customer) and (p_thread is null or q.thread_id=p_thread) order by q.created_at desc,q.id limit 100)x;
$$;
revoke all on function proguard_private.mary_sales_quotes_read(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function proguard_private.mary_sales_quotes_read(uuid,uuid) to authenticated;
create function public.mary_sales_quotes_read(p_customer uuid default null,p_thread uuid default null) returns jsonb language sql stable security invoker set search_path='' as $$ select proguard_private.mary_sales_quotes_read(p_customer,p_thread); $$;
revoke all on function public.mary_sales_quotes_read(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.mary_sales_quotes_read(uuid,uuid) to authenticated;
