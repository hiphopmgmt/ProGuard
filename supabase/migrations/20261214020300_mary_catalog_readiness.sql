-- No commercial facts seeded. A service, tariff, resources, reviewer-approved
-- terms and staffing window are required for Mary to propose inventory.
begin;
set local lock_timeout='3s';

-- A positive advance is unchanged. Zero can only be published with a named
-- on-site method in the same transaction and never becomes a zero-value
-- finance entry. Existing positive booking_payment_terms stay untouched.
alter table proguard_private.mary_sales_policies
 drop constraint mary_sales_policies_deposit_bps_check,
 add constraint mary_sales_policies_deposit_bps_check check(deposit_bps between 0 and 10000);
alter table proguard_private.mary_sales_quotes
 drop constraint mary_sales_quotes_check,
 add constraint mary_sales_quotes_check check(required_minor between 0 and total_minor);

create table proguard_private.mary_service_terms (
 service_id uuid not null references proguard_private.services(id),
 version bigint not null check(version>0),
 payment_method text not null check(payment_method in ('pix_onsite','advance')),
 cancellation_minutes int not null check(cancellation_minutes between 0 and 525600),
 reschedule_minutes int not null check(reschedule_minutes between 0 and 525600),
 terms_reference text not null check(char_length(trim(terms_reference)) between 3 and 400),
 approved_by uuid not null references auth.users(id),
 approved_at timestamptz not null default clock_timestamp(),
 primary key(service_id,version)
);
create table proguard_private.mary_resource_shifts (
 id uuid primary key default gen_random_uuid(),
 service_id uuid not null,
 policy_version bigint not null,
 resource_id uuid not null references proguard_private.booking_resources(id),
 starts_at timestamptz not null, ends_at timestamptz not null,
 capacity integer not null check(capacity between 1 and 500),
 staffing_ref text not null check(char_length(trim(staffing_ref)) between 3 and 160),
 approved_by uuid not null references auth.users(id),
 approved_at timestamptz not null default clock_timestamp(),
 revoked_at timestamptz, revoked_by uuid references auth.users(id),
 foreign key(service_id,policy_version) references proguard_private.mary_service_terms(service_id,version),
 check((revoked_at is null)=(revoked_by is null)),
 check(isfinite(starts_at) and isfinite(ends_at) and ends_at>starts_at)
);
create index mary_shift_by_service on proguard_private.mary_resource_shifts(service_id,policy_version,resource_id,starts_at);
create index mary_shift_by_resource on proguard_private.mary_resource_shifts(resource_id);
alter table proguard_private.mary_service_terms enable row level security;
alter table proguard_private.mary_resource_shifts enable row level security;
revoke all on proguard_private.mary_service_terms,proguard_private.mary_resource_shifts from public,anon,authenticated,service_role;

-- The existing positive-deposit policy RPC cannot set zero. This versioned
-- entry point also captures the service-specific operational agreement.
create function proguard_private.mary_catalog_command(p_action text,p_data jsonb)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare
 s proguard_private.services%rowtype;
 current_policy proguard_private.mary_sales_policies%rowtype;
 method text:=p_data->>'payment_method';
 bps integer:=(p_data->>'deposit_bps')::integer;
 d integer:=(p_data->>'duration_step')::integer;
 mx integer:=(p_data->>'max_minutes')::integer;
 v_start timestamptz:=(p_data->>'starts_at')::timestamptz;
 v_end timestamptz:=(p_data->>'ends_at')::timestamptz;
 resource uuid:=(p_data->>'resource_id')::uuid;
 shift uuid;
begin
 select * into s from proguard_private.services where id=(p_data->>'service_id')::uuid for update;
 if not found or public.can_manage_catalog(s.department_id) is not true then
  raise exception 'Catalog authorization required' using errcode='42501';
 end if;
 select * into current_policy from proguard_private.mary_sales_policies where service_id=s.id for update;
 if coalesce(current_policy.version,0) is distinct from (p_data->>'version')::bigint
    or p_data->'confirmed' is distinct from 'true'::jsonb then
  raise exception 'Policy version conflict or unsigned review' using errcode='23514';
 end if;
 if p_action='policy' then
  if exists(select from jsonb_object_keys(p_data) k where k not in
        ('service_id','version','deposit_bps','max_party','duration_step','max_minutes','horizon_days','quote_minutes',
         'payment_method','cancellation_minutes','reschedule_minutes','terms_reference','confirmed'))
    or not s.active or s.pricing_unit not in ('hour','person','session','fixed')
    or method is null or method not in ('advance','pix_onsite') or bps is null
    or (method='pix_onsite')<>(bps=0)
    or (s.code='DRAFT-JETSKI' and (method<>'pix_onsite' or s.pricing_unit<>'hour' or s.minimum_minutes<60))
    or (s.code in ('DRAFT-VALENTINA','DRAFT-VIVA-VIDA','DRAFT-PEROLA','DRAFT-JEAN-MERMOZ')
        and (s.pricing_unit<>'session' or d<>360 or mx<>360))
    or d is null or mx is null or mx<greatest(d,coalesce(s.minimum_minutes,1))
    or coalesce(jsonb_typeof(p_data->'terms_reference'),'')<>'string'
    or (p_data->>'terms_reference')~'[[:cntrl:]]' then
     raise exception 'Review service duration, payment method and terms' using errcode='22023';
  end if;
  insert into proguard_private.mary_sales_policies(service_id,version,enabled,deposit_bps,max_party,duration_step,
    max_minutes,horizon_days,quote_minutes,terms_reference,approved_by)
    values(s.id,coalesce(current_policy.version,0)+1,true,bps,(p_data->>'max_party')::integer,d,mx,
       (p_data->>'horizon_days')::integer,(p_data->>'quote_minutes')::integer,trim(p_data->>'terms_reference'),auth.uid())
    on conflict(service_id) do update set version=excluded.version,enabled=true,deposit_bps=excluded.deposit_bps,
       max_party=excluded.max_party,duration_step=excluded.duration_step,max_minutes=excluded.max_minutes,
       horizon_days=excluded.horizon_days,quote_minutes=excluded.quote_minutes,terms_reference=excluded.terms_reference,
       approved_by=excluded.approved_by,updated_at=clock_timestamp() returning * into current_policy;
  insert into proguard_private.mary_service_terms(service_id,version,payment_method,cancellation_minutes,
       reschedule_minutes,terms_reference,approved_by)
   values(s.id,current_policy.version,method,(p_data->>'cancellation_minutes')::integer,
       (p_data->>'reschedule_minutes')::integer,current_policy.terms_reference,auth.uid());
 elsif p_action='disable_policy' then
  if current_policy.enabled is not true or exists(select from jsonb_object_keys(p_data) k
       where k not in ('service_id','version','confirmed')) then
   raise exception 'No active policy' using errcode='23514';
  end if;
  update proguard_private.mary_sales_policies set enabled=false,version=version+1,approved_by=auth.uid(),
   updated_at=clock_timestamp() where service_id=s.id returning * into current_policy;
 elsif p_action='shift' then
  if exists(select from jsonb_object_keys(p_data) k where k not in
        ('service_id','version','resource_id','starts_at','ends_at','capacity','staffing_ref','confirmed'))
     or not s.active or current_policy.enabled is not true
     or v_start is null or v_end is null or v_end<=clock_timestamp()
     or not isfinite(v_start) or not isfinite(v_end) or v_end<=v_start
     or coalesce(p_data->>'starts_at','') !~ 'T[0-9]{2}:[0-9]{2}.*(Z|[+-][0-9]{2}:[0-9]{2})$'
     or coalesce(p_data->>'ends_at','') !~ 'T[0-9]{2}:[0-9]{2}.*(Z|[+-][0-9]{2}:[0-9]{2})$'
     or (p_data->>'capacity')::integer>current_policy.max_party
     or coalesce(jsonb_typeof(p_data->'staffing_ref'),'')<>'string'
     or p_data->>'staffing_ref'~'[[:cntrl:]]' then
     raise exception 'Invalid shift' using errcode='22023';
  end if;
  perform 1 from proguard_private.service_resources sr
   join proguard_private.booking_resources br on br.id=sr.resource_id
   where sr.service_id=s.id and sr.resource_id=resource and br.active
      and br.kind=s.kind and br.department_id=s.department_id for share;
  if not found or exists(select from proguard_private.mary_resource_shifts i
       where i.service_id=s.id and i.resource_id=resource and i.policy_version=current_policy.version
         and i.revoked_at is null and i.starts_at<v_end and i.ends_at>v_start) then
    raise exception 'Incompatible resource or overlapping shift' using errcode='23514';
  end if;
  insert into proguard_private.mary_resource_shifts(service_id,policy_version,resource_id,starts_at,ends_at,capacity,
     staffing_ref,approved_by)
   values(s.id,current_policy.version,resource,v_start,v_end,(p_data->>'capacity')::integer,
     trim(p_data->>'staffing_ref'),auth.uid()) returning id into shift;
 elsif p_action='revoke_shift' then
  if exists(select from jsonb_object_keys(p_data) k where k not in ('service_id','version','shift_id','confirmed')) then
    raise exception 'Unexpected field' using errcode='22023';
  end if;
  update proguard_private.mary_resource_shifts set revoked_by=auth.uid(),revoked_at=clock_timestamp()
   where id=(p_data->>'shift_id')::uuid and service_id=s.id and policy_version=current_policy.version and revoked_at is null
   returning id into shift;
  if not found then raise exception 'Invalid shift' using errcode='23514';end if;
 else
    raise exception 'Unknown catalog command' using errcode='22023';
 end if;
 return jsonb_strip_nulls(jsonb_build_object('id',s.id,'version',current_policy.version,'shift_id',shift));
end;$$;
revoke all on function proguard_private.mary_catalog_command(text,jsonb) from public,anon,authenticated,service_role;

create function proguard_private.mary_can_allocate(p_service uuid,p_version bigint,p_resource uuid,
 p_start timestamptz,p_end timestamptz,p_party integer)
returns boolean language sql stable security invoker set search_path='' as $$
 select exists(
  select from proguard_private.mary_resource_shifts i
  join proguard_private.service_resources sr on sr.service_id=i.service_id and sr.resource_id=i.resource_id
  join proguard_private.services s on s.id=i.service_id and s.active
  join proguard_private.booking_resources r on r.id=i.resource_id and r.active
    and r.kind=s.kind and r.department_id=s.department_id
  where i.service_id=p_service and i.policy_version=p_version and i.resource_id=p_resource
    and i.revoked_at is null and p_party between 1 and i.capacity and p_start>=i.starts_at and p_end<=i.ends_at)
$$;
revoke all on function proguard_private.mary_can_allocate(uuid,bigint,uuid,timestamptz,timestamptz,integer)
 from public,anon,authenticated,service_role;

-- Preserve the ERP calculator's exact amounts, date range, policy version
-- and ambiguous-price rejection. Narrow its candidates before any proposal.
create or replace function proguard_private.mary_sales_availability(
 p_service uuid,p_start timestamptz,p_end timestamptz,p_party integer)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v jsonb; method text; resources jsonb;
begin
 v:=proguard_private.mary_sales_calculate(p_service,p_start,p_end,p_party);
 if v->>'status' is distinct from 'priced' then return v;end if;
 select r.payment_method into method from proguard_private.mary_service_terms r
  where r.service_id=p_service and r.version=(v->>'policy_version')::bigint
    and r.terms_reference=v->>'terms_reference';
 if not found or (method='pix_onsite')<>((v->>'required_minor')::bigint=0) then
    return jsonb_build_object('status','manual_review','reason','operating_terms_missing');
 end if;
 perform proguard_private.mary_expire_department((v->>'department_id')::uuid);
 select coalesce(jsonb_agg(to_jsonb(x) order by x.name,x.id),'[]'::jsonb) into resources
 from proguard_private.find_exclusive_resources(p_service,p_start,p_end)x
 where proguard_private.mary_can_allocate(p_service,(v->>'policy_version')::bigint,x.id,p_start,p_end,p_party);
 if jsonb_array_length(resources)=0 and not exists(
    select from proguard_private.service_resources sr where sr.service_id=p_service and
      proguard_private.mary_can_allocate(p_service,(v->>'policy_version')::bigint,sr.resource_id,p_start,p_end,p_party)) then
    return jsonb_build_object('status','manual_review','reason','staffed_resource_missing');
 end if;
 return v||jsonb_build_object('payment_method',method,'resources',resources,'checked_at',clock_timestamp(),
    'status',case when jsonb_array_length(resources)>0 then 'candidate' else 'unavailable' end);
end; $$;

create or replace function proguard_private.mary_sales_identity(p_thread uuid,p_customer uuid,p_dept uuid)
returns boolean language sql stable security invoker set search_path='' as $$
 select p_thread is null or exists (
   select from proguard_private.mary_threads t
    where t.id=p_thread and t.department_id=p_dept
      and proguard_private.mary_verified_customer(t.id)=p_customer)
$$;

-- Staff inventory includes inactive services but never exposes private
-- schedule evidence or contacts to a customer or public reader.
create function proguard_private.mary_service_readiness()
returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(to_jsonb(data) order by data.name),'[]'::jsonb) from (
   select s.id service_id,s.name,s.kind,s.code,s.pricing_unit,s.minimum_minutes,s.active,
     coalesce(p.version,0) version,coalesce(p.enabled,false) enabled,
     p.deposit_bps,p.max_party,p.duration_step,p.max_minutes,p.horizon_days,p.quote_minutes,p.terms_reference,
     t.payment_method,t.cancellation_minutes,t.reschedule_minutes,
     (select count(*) from proguard_private.service_prices pr where pr.service_id=s.id and pr.amount_minor>0
        and pr.valid_from<=statement_timestamp() and (pr.valid_until is null or pr.valid_until>statement_timestamp())) price_count,
     coalesce((select jsonb_agg(jsonb_build_object('id',r.id,'name',r.name) order by r.name,r.id)
       from proguard_private.service_resources sr join proguard_private.booking_resources r on r.id=sr.resource_id
       where sr.service_id=s.id and r.active and r.kind=s.kind and r.department_id=s.department_id),'[]'::jsonb) resources,
     coalesce((select jsonb_agg(jsonb_build_object('id',i.id,'resource_id',i.resource_id,'starts_at',i.starts_at,
       'ends_at',i.ends_at,'capacity',i.capacity) order by i.starts_at,i.id)
       from proguard_private.mary_resource_shifts i where i.service_id=s.id and i.policy_version=p.version
        and i.revoked_at is null and i.ends_at>statement_timestamp()),'[]'::jsonb) shifts
    from proguard_private.services s
    left join proguard_private.mary_sales_policies p on p.service_id=s.id
    left join proguard_private.mary_service_terms t on t.service_id=p.service_id and t.version=p.version
   where auth.uid() is not null and public.can_manage_catalog(s.department_id)
   order by s.name,s.id limit 500
 ) data
$$;
create function public.mary_service_readiness() returns jsonb language sql stable security invoker set search_path=''
 as $$select proguard_private.mary_service_readiness()$$;
revoke all on function public.mary_service_readiness(),proguard_private.mary_service_readiness() from public,anon,authenticated,service_role;
grant execute on function public.mary_service_readiness(),proguard_private.mary_service_readiness() to authenticated;
commit;
