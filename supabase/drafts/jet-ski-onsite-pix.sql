-- Review-only forward draft: offline Pix at the venue for authorized Jet Ski holds.
-- No live migration, payment provider, finance draft, cash movement or settlement.
create table proguard_private.jet_ski_onsite_policies(
 service_id uuid primary key references proguard_private.services(id),
 version bigint not null check(version>0), enabled boolean not null,
 max_party integer not null check(max_party between 1 and 500),
 max_minutes integer not null check(max_minutes between 60 and 43200),
 horizon_days integer not null check(horizon_days between 1 and 365),
 terms_reference text not null check(char_length(trim(terms_reference)) between 3 and 400),
 approved_by uuid not null, updated_at timestamptz not null default clock_timestamp()
);
create table proguard_private.booking_onsite_terms(
 booking_id uuid primary key references proguard_private.bookings(id),
 service_id uuid not null references proguard_private.services(id),
 policy_version bigint not null check(policy_version>0),
 price_id uuid not null references proguard_private.service_prices(id),
 total_minor bigint not null check(total_minor between 1 and 1000000000000),
 advance_minor bigint not null default 0 check(advance_minor=0),
 method text not null default 'pix' check(method='pix'),
 due_at timestamptz not null,
 party_size integer not null check(party_size between 1 and 500),
 terms_reference text not null,
 acceptance_ref text not null check(char_length(trim(acceptance_ref)) between 3 and 160),
 eligibility_ref text not null check(char_length(trim(eligibility_ref)) between 3 and 160),
 license_valid_through date not null,
 approved_by uuid not null, approved_from_version bigint not null,
 approved_at timestamptz not null default clock_timestamp()
);
alter table proguard_private.jet_ski_onsite_policies enable row level security;
alter table proguard_private.booking_onsite_terms enable row level security;
revoke all on proguard_private.jet_ski_onsite_policies,proguard_private.booking_onsite_terms from public,anon,authenticated,service_role;

-- Serialize with catalog and positive-deposit policy updates on the service row.
create function proguard_private.manage_jet_ski_onsite_policy(p_service uuid,p_expected_version bigint,p_enabled boolean,
 p_party integer,p_max_minutes integer,p_horizon integer,p_terms text) returns bigint
language plpgsql security definer set search_path='' as $$
declare s proguard_private.services%rowtype; v bigint; a uuid:=auth.uid();
begin
 select * into s from proguard_private.services where id=p_service for update;
 if not found or a is null or not public.can_manage_catalog(s.department_id) then
  raise exception 'Manager MFA required' using errcode='42501'; end if;
 if s.kind<>'jetski' or s.pricing_unit<>'hour' or p_expected_version is null or
    p_enabled is null or p_party is null or p_party not between 1 and 500 or
    p_max_minutes is null or p_max_minutes not between greatest(60,coalesce(s.minimum_minutes,60)) and 43200 or mod(p_max_minutes,60)<>0 or
    p_horizon is null or p_horizon not between 1 and 365 or
    p_terms is null or char_length(trim(p_terms)) not between 3 and 400 then
  raise exception 'Invalid Jet Ski policy' using errcode='22023'; end if;
 select version into v from proguard_private.jet_ski_onsite_policies where service_id=s.id;
 if coalesce(v,0)<>p_expected_version then raise exception 'Stale policy version' using errcode='23514'; end if;
 if p_enabled and (not s.active or exists(select 1 from proguard_private.mary_sales_policies where service_id=s.id and enabled)
   or exists(select 1 from proguard_private.mary_sales_quotes q left join proguard_private.bookings b on b.id=q.booking_id
       where q.service_id=s.id and ((q.status='offered' and q.expires_at>clock_timestamp())
                 or (q.status='converted' and b.status in ('HELD','PENDING_PAYMENT'))))
   or exists(select 1 from proguard_private.bookings b join proguard_private.booking_payment_terms t on t.booking_id=b.id
      where b.service_id=s.id and b.status in ('HELD','PENDING_PAYMENT'))) then
  raise exception 'Resolve existing advance-payment policy or offers first' using errcode='23514'; end if;
 insert into proguard_private.jet_ski_onsite_policies(service_id,version,enabled,max_party,max_minutes,horizon_days,terms_reference,approved_by)
 values(s.id,coalesce(v,0)+1,p_enabled,p_party,p_max_minutes,p_horizon,trim(p_terms),a)
 on conflict(service_id) do update set version=excluded.version,enabled=excluded.enabled,max_party=excluded.max_party,
 max_minutes=excluded.max_minutes,horizon_days=excluded.horizon_days,terms_reference=excluded.terms_reference,
 approved_by=excluded.approved_by,updated_at=clock_timestamp() returning version into v;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(a,s.id,'jet_ski_onsite_policy','update');
 return v;
end $$;

create function proguard_private.guard_onsite_deposit_policy() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 if new.enabled then
  perform 1 from proguard_private.services where id=new.service_id for update;
  if exists(select 1 from proguard_private.jet_ski_onsite_policies where service_id=new.service_id and enabled) then
   raise exception 'On-site policy enabled; advance policy forbidden' using errcode='23514'; end if;
 end if;
 return new;
end $$;
create trigger guard_onsite_deposit_policy before insert or update on proguard_private.mary_sales_policies
for each row execute function proguard_private.guard_onsite_deposit_policy();

-- Existing positive terms remain intact. New terms are denied, rolling back any draft created by set_booking_terms.
create function proguard_private.guard_onsite_advance_terms() returns trigger
language plpgsql security definer set search_path='' as $$
declare svc uuid;
begin
 select service_id into svc from proguard_private.bookings where id=new.booking_id;
 perform 1 from proguard_private.services where id=svc for share;
 if exists(select 1 from proguard_private.jet_ski_onsite_policies where service_id=svc and enabled)
   or exists(select 1 from proguard_private.booking_onsite_terms where booking_id=new.booking_id) then
  raise exception 'Advance payment forbidden for on-site bookings' using errcode='23514'; end if;
 return new;
end $$;
create trigger guard_onsite_advance_terms before insert on proguard_private.booking_payment_terms
for each row execute function proguard_private.guard_onsite_advance_terms();

create function proguard_private.confirm_jet_ski_onsite(p_id uuid,p_version bigint,p_policy_version bigint,
 p_price_id uuid,p_expected_total bigint,p_party integer,p_acceptance_ref text,p_eligibility_ref text,p_license_valid_through date)
returns jsonb language plpgsql security definer set search_path='' as $$
declare b proguard_private.bookings%rowtype; s proguard_private.services%rowtype;
 p proguard_private.jet_ski_onsite_policies%rowtype; pr proguard_private.service_prices%rowtype;
 t proguard_private.booking_onsite_terms%rowtype; al proguard_private.booking_allocations%rowtype;
 a uuid:=auth.uid(); v_now timestamptz; mins numeric; total numeric; n integer;
begin
 select * into b from proguard_private.bookings where id=p_id for update;
 if not found or a is null or not public.can_manage_catalog(b.department_id) then
  raise exception 'Manager MFA required' using errcode='42501'; end if;
 if p_version is null or p_policy_version is null or p_price_id is null or p_expected_total is null or
    p_party is null or p_acceptance_ref is null or char_length(trim(p_acceptance_ref)) not between 3 and 160
    or p_eligibility_ref is null or char_length(trim(p_eligibility_ref)) not between 3 and 160
    or p_license_valid_through is null or not isfinite(p_license_valid_through) then
  raise exception 'Explicit acceptance and Motonauta review required' using errcode='22023'; end if;
 select * into t from proguard_private.booking_onsite_terms where booking_id=b.id;
 if found then
  if (t.approved_from_version,t.policy_version,t.price_id,t.total_minor,t.party_size,t.acceptance_ref,t.eligibility_ref,t.license_valid_through)
     is distinct from (p_version,p_policy_version,p_price_id,p_expected_total,p_party,trim(p_acceptance_ref),trim(p_eligibility_ref),p_license_valid_through) then
   raise exception 'Confirmation replay conflict' using errcode='23505'; end if;
  return jsonb_build_object('id',b.id,'status',b.status,'version',b.version,'total_minor',t.total_minor,'advance_minor',0,'payment_verified',false);
 end if;
 v_now:=clock_timestamp();
 if b.status<>'HELD' or b.version<>p_version or b.kind<>'jetski' or b.hold_expires_at is null or
   b.hold_expires_at<=v_now or b.service_start<=v_now or p_license_valid_through<(b.service_end at time zone 'America/Fortaleza')::date
   or exists(select 1 from proguard_private.booking_payment_terms where booking_id=b.id)
   or exists(select 1 from proguard_private.mary_sales_quotes where booking_id=b.id) then
   raise exception 'Hold or eligibility requires review' using errcode='23514'; end if;
 select * into s from proguard_private.services where id=b.service_id and active and kind='jetski'
  and department_id=b.department_id and pricing_unit='hour' for share;
 if not found then raise exception 'Service not eligible' using errcode='23514'; end if;
 select * into p from proguard_private.jet_ski_onsite_policies where service_id=s.id and enabled for share;
 if not found or p.version<>p_policy_version or p_party not between 1 and p.max_party or
   b.service_end>v_now+make_interval(days=>p.horizon_days) or
   exists(select 1 from proguard_private.mary_sales_policies where service_id=s.id and enabled) then
   raise exception 'Policy changed or unavailable' using errcode='23514'; end if;
 mins:=extract(epoch from b.service_end-b.service_start)/60;
 if mins<greatest(60,coalesce(s.minimum_minutes,60)) or mins>p.max_minutes or mod(mins,60)<>0 then
  raise exception 'Whole-hour rental required' using errcode='23514'; end if;
 perform 1 from public.customers where id=b.customer_id and department_id=b.department_id and archived_at is null for share;
 if not found then raise exception 'Customer not eligible' using errcode='23514'; end if;
 select count(*) into n from proguard_private.booking_allocations where booking_id=b.id and reason='booking' and blocks;
 if n<>1 then raise exception 'Exactly one live allocation required' using errcode='23514'; end if;
 select * into al from proguard_private.booking_allocations where booking_id=b.id and reason='booking' and blocks for update;
 if not found or al.slot is distinct from tstzrange(b.service_start-make_interval(mins=>s.buffer_before_minutes),b.service_end+make_interval(mins=>s.buffer_after_minutes),'[)') then
  raise exception 'Allocation changed' using errcode='23514'; end if;
 perform 1 from proguard_private.booking_resources r join proguard_private.service_resources sr on sr.resource_id=r.id
 where r.id=al.resource_id and r.active and r.kind='jetski' and r.department_id=b.department_id and sr.service_id=s.id for share of r,sr;
 if not found then raise exception 'Resource not eligible' using errcode='23514'; end if;
 select count(*) into n from proguard_private.service_prices x where x.service_id=s.id and x.valid_from<=v_now and (x.valid_until is null or x.valid_until>=b.service_end);
 if n<>1 then raise exception 'Price missing or ambiguous' using errcode='23514'; end if;
 select * into pr from proguard_private.service_prices x where x.service_id=s.id and x.valid_from<=v_now and (x.valid_until is null or x.valid_until>=b.service_end) for share;
 if pr.id<>p_price_id or exists(select 1 from proguard_private.service_prices x where x.service_id=s.id and x.id<>pr.id
      and x.valid_from<b.service_end and (x.valid_until is null or x.valid_until>b.service_start)) then
  raise exception 'Price changed or ambiguous' using errcode='23514'; end if;
 total:=pr.amount_minor*(mins/60);
 if total not between 1 and 1000000000000 or total<>trunc(total) or total<>p_expected_total then
  raise exception 'Accepted amount changed' using errcode='23514'; end if;
 if b.hold_expires_at<=clock_timestamp() or b.service_start<=clock_timestamp() then
  raise exception 'Hold expired during review' using errcode='23514'; end if;
 insert into proguard_private.booking_onsite_terms(booking_id,service_id,policy_version,price_id,total_minor,due_at,party_size,
 terms_reference,acceptance_ref,eligibility_ref,license_valid_through,approved_by,approved_from_version)
 values(b.id,s.id,p.version,pr.id,total::bigint,b.service_start,p_party,p.terms_reference,trim(p_acceptance_ref),trim(p_eligibility_ref),p_license_valid_through,a,b.version);
 update proguard_private.bookings set status='CONFIRMED',version=version+1 where id=b.id returning * into b;
 insert into proguard_private.booking_events(booking_id,version,actor_id,event_type,prior_status,next_status,reason)
 values(b.id,b.version,a,'CONFIRM_ONSITE','HELD','CONFIRMED','Pix due at service; not paid');
 insert into proguard_private.outbox(event_key,aggregate_id,event_type,payload)
 values(b.id::text||':'||b.version,b.id,'booking.confirmed',jsonb_build_object('booking_id',b.id,'version',b.version,'payment_mode','pix_on_site','payment_verified',false));
 return jsonb_build_object('id',b.id,'status',b.status,'version',b.version,'total_minor',total::bigint,'advance_minor',0,'payment_verified',false);
end $$;

create function public.manage_jet_ski_onsite_policy(p_service uuid,p_expected_version bigint,p_enabled boolean,
 p_party integer,p_max_minutes integer,p_horizon integer,p_terms text) returns bigint language sql security invoker set search_path='' as $$
 select proguard_private.manage_jet_ski_onsite_policy(p_service,p_expected_version,p_enabled,p_party,p_max_minutes,p_horizon,p_terms)
$$;
create function public.confirm_jet_ski_onsite(p_id uuid,p_version bigint,p_policy_version bigint,p_price_id uuid,
 p_expected_total bigint,p_party integer,p_acceptance_ref text,p_eligibility_ref text,p_license_valid_through date)
returns jsonb language sql security invoker set search_path='' as $$
 select proguard_private.confirm_jet_ski_onsite(p_id,p_version,p_policy_version,p_price_id,p_expected_total,p_party,p_acceptance_ref,p_eligibility_ref,p_license_valid_through)
$$;
revoke all on function proguard_private.guard_onsite_deposit_policy(),proguard_private.guard_onsite_advance_terms() from public,anon,authenticated,service_role;
revoke all on function public.manage_jet_ski_onsite_policy(uuid,bigint,boolean,integer,integer,integer,text),
 proguard_private.manage_jet_ski_onsite_policy(uuid,bigint,boolean,integer,integer,integer,text),
 public.confirm_jet_ski_onsite(uuid,bigint,bigint,uuid,bigint,integer,text,text,date),
 proguard_private.confirm_jet_ski_onsite(uuid,bigint,bigint,uuid,bigint,integer,text,text,date) from public,anon,authenticated,service_role;
grant execute on function public.manage_jet_ski_onsite_policy(uuid,bigint,boolean,integer,integer,integer,text),
 proguard_private.manage_jet_ski_onsite_policy(uuid,bigint,boolean,integer,integer,integer,text),
 public.confirm_jet_ski_onsite(uuid,bigint,bigint,uuid,bigint,integer,text,text,date),
 proguard_private.confirm_jet_ski_onsite(uuid,bigint,bigint,uuid,bigint,integer,text,text,date) to authenticated;
