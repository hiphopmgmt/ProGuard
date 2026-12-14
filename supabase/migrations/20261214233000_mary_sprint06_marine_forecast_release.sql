-- Sprint 06 local slice. Marine readings expire. Forecasts stay off without
-- history and a second reviewer. Release promotion stays closed.
begin;
set local lock_timeout='3s';

create table proguard_private.mary_marine_readings(
 id uuid primary key default gen_random_uuid(),
 department_id uuid not null references public.departments(id),
 kind text not null check(kind in ('weather','wind','tide','alert')),
 source_ref text not null check(char_length(trim(source_ref)) between 3 and 160),
 observed_at timestamptz not null,
 valid_until timestamptz not null,
 summary text not null check(char_length(trim(summary)) between 2 and 240),
 magnitude numeric(8,2),
 status text not null default 'pending' check(status in ('pending','approved','rejected','revoked')),
 recorded_by uuid not null,
 request_key uuid not null,
 reviewed_by uuid,
 reviewed_at timestamptz,
 unique(recorded_by,request_key),
 unique(department_id,kind,observed_at),
 check(valid_until>observed_at and valid_until<=observed_at+interval '6 hours'),
 check(magnitude is null or magnitude between 0 and 200),
 check((status='pending' and reviewed_by is null and reviewed_at is null)
   or (status<>'pending' and reviewed_by is not null and reviewed_by<>recorded_by and reviewed_at is not null))
);
create index mary_marine_current on proguard_private.mary_marine_readings(department_id,kind,valid_until desc);
alter table proguard_private.mary_marine_readings enable row level security;
revoke all on proguard_private.mary_marine_readings from public,anon,authenticated,service_role;

create table proguard_private.mary_demand_weeks(
 id uuid primary key default gen_random_uuid(),
 department_id uuid not null references public.departments(id),
 week_start date not null,
 booking_count integer not null check(booking_count between 0 and 100000),
 evidence_ref text not null check(char_length(trim(evidence_ref)) between 3 and 160),
 recorded_by uuid not null,
 request_key uuid not null,
 unique(department_id,week_start),
 unique(recorded_by,request_key),
 check(extract(dow from week_start)=1)
);
alter table proguard_private.mary_demand_weeks enable row level security;
revoke all on proguard_private.mary_demand_weeks from public,anon,authenticated,service_role;

create table proguard_private.mary_forecast_snapshots(
 id uuid primary key default gen_random_uuid(),
 department_id uuid not null references public.departments(id),
 holdout_week date not null,
 baseline_count numeric(12,2) not null check(baseline_count>=0),
 actual_count integer not null check(actual_count>=0),
 abs_error numeric(12,2) not null check(abs_error>=0),
 history_weeks integer not null check(history_weeks>=4),
 status text not null default 'pending' check(status in ('pending','approved','rejected')),
 created_by uuid not null,
 reviewed_by uuid,
 reviewed_at timestamptz,
 unique(department_id,holdout_week),
 check((status='pending' and reviewed_by is null and reviewed_at is null)
   or (status<>'pending' and reviewed_by is not null and reviewed_by<>created_by and reviewed_at is not null))
);
alter table proguard_private.mary_forecast_snapshots enable row level security;
revoke all on proguard_private.mary_forecast_snapshots from public,anon,authenticated,service_role;

create function proguard_private.mary_marine_fresh(p_department uuid,p_kind text)
returns boolean language sql stable set search_path='' as $$
 select exists(
  select 1 from proguard_private.mary_marine_readings r
  where r.department_id=p_department and r.kind=p_kind and r.status='approved'
    and r.observed_at<=clock_timestamp() and r.valid_until>clock_timestamp()
    and r.observed_at>clock_timestamp()-interval '6 hours');
$$;
revoke all on function proguard_private.mary_marine_fresh(uuid,text) from public,anon,authenticated,service_role;

create function proguard_private.mary_record_marine(p_department uuid,p_kind text,p_source text,p_observed timestamptz,p_hours numeric,p_summary text,p_magnitude numeric,p_key uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare prior proguard_private.mary_marine_readings%rowtype; created uuid; until_at timestamptz;
begin
 if auth.uid() is null or auth.jwt()->>'aal' is distinct from 'aal2' or not public.can_manage_catalog(p_department) or p_key is null then
  raise exception 'Marine record denied' using errcode='42501';
 end if;
 if p_kind is null or p_kind not in ('weather','wind','tide','alert') or p_source is null or p_summary is null
  or p_observed is null or p_observed>clock_timestamp() or p_observed<=clock_timestamp()-interval '6 hours'
  or p_hours is null or p_hours<=0 or p_hours>6 then
  raise exception 'Invalid marine reading' using errcode='22023';
 end if;
 until_at:=p_observed+make_interval(mins=>round(p_hours*60)::int);
 select * into prior from proguard_private.mary_marine_readings where recorded_by=auth.uid() and request_key=p_key;
 if found then
  if (prior.department_id,prior.kind,prior.observed_at,prior.summary) is distinct from (p_department,p_kind,p_observed,trim(p_summary)) then
   raise exception 'Reference changed' using errcode='23505';
  end if;
  return prior.id;
 end if;
 insert into proguard_private.mary_marine_readings(department_id,kind,source_ref,observed_at,valid_until,summary,magnitude,recorded_by,request_key)
 values(p_department,p_kind,trim(p_source),p_observed,until_at,trim(p_summary),p_magnitude,auth.uid(),p_key)
 returning id into created;
 return created;
end; $$;

create function proguard_private.mary_review_marine(p_id uuid,p_approve boolean)
returns text language plpgsql security definer set search_path='' as $$
declare row proguard_private.mary_marine_readings%rowtype; next_status text;
begin
 select * into row from proguard_private.mary_marine_readings where id=p_id for update;
 if not found or auth.uid() is null or auth.jwt()->>'aal' is distinct from 'aal2' or auth.uid()=row.recorded_by
  or not public.can_manage_catalog(row.department_id) or p_approve is null then
  raise exception 'Independent marine review required' using errcode='42501';
 end if;
 if row.status<>'pending' then return row.status; end if;
 next_status:=case when p_approve then 'approved' else 'rejected' end;
 update proguard_private.mary_marine_readings set status=next_status,reviewed_by=auth.uid(),reviewed_at=clock_timestamp() where id=row.id;
 return next_status;
end; $$;

create function proguard_private.mary_marine_customer(p_thread uuid)
returns text language plpgsql stable security definer set search_path='' as $$
declare dept uuid; actor uuid;
begin
 select t.department_id into dept from proguard_private.mary_threads t where t.id=p_thread;
 actor:=proguard_private.mary_verified_customer(p_thread);
 if dept is null or actor is null then return null; end if;
 if auth.jwt()->>'role' is distinct from 'service_role' and public.can_access_crm(dept) is not true then
  raise exception 'Marine read denied' using errcode='42501';
 end if;
 if proguard_private.mary_marine_fresh(dept,'alert')
  or not proguard_private.mary_marine_fresh(dept,'weather')
  or not proguard_private.mary_marine_fresh(dept,'wind')
  or not proguard_private.mary_marine_fresh(dept,'tide') then
  return 'Não tenho uma condição náutica atualizada para orientar a saída. Confirme com a equipe.';
 end if;
 return 'A equipe registrou condição náutica dentro do prazo. A decisão de saída continua com a equipe.';
end; $$;

create function proguard_private.mary_record_demand(p_department uuid,p_week date,p_count integer,p_evidence text,p_key uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare prior proguard_private.mary_demand_weeks%rowtype; created uuid;
begin
 if auth.uid() is null or auth.jwt()->>'aal' is distinct from 'aal2' or not public.can_access_crm(p_department) or p_key is null then
  raise exception 'Demand record denied' using errcode='42501';
 end if;
 if p_week is null or extract(dow from p_week)<>1 or p_week>(clock_timestamp() at time zone 'America/Fortaleza')::date
  or p_count is null or p_count not between 0 and 100000 or p_evidence is null or char_length(trim(p_evidence)) not between 3 and 160 then
  raise exception 'Invalid demand week' using errcode='22023';
 end if;
 select * into prior from proguard_private.mary_demand_weeks where recorded_by=auth.uid() and request_key=p_key;
 if found then
  if (prior.department_id,prior.week_start,prior.booking_count) is distinct from (p_department,p_week,p_count) then
   raise exception 'Reference changed' using errcode='23505';
  end if;
  return prior.id;
 end if;
 insert into proguard_private.mary_demand_weeks(department_id,week_start,booking_count,evidence_ref,recorded_by,request_key)
 values(p_department,p_week,p_count,trim(p_evidence),auth.uid(),p_key)
 returning id into created;
 return created;
end; $$;

create function proguard_private.mary_build_forecast(p_department uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare n integer; holdout date; actual integer; baseline numeric; created uuid; existing proguard_private.mary_forecast_snapshots%rowtype;
begin
 if auth.uid() is null or auth.jwt()->>'aal' is distinct from 'aal2' or not public.can_access_crm(p_department) then
  raise exception 'Forecast denied' using errcode='42501';
 end if;
 select count(*), max(week_start) into n, holdout from proguard_private.mary_demand_weeks where department_id=p_department;
 if n<4 or holdout is null then
  return jsonb_build_object('enabled',false,'reason','insufficient_history','promotion',false);
 end if;
 select booking_count into actual from proguard_private.mary_demand_weeks where department_id=p_department and week_start=holdout;
 select round(avg(booking_count),2) into baseline from proguard_private.mary_demand_weeks
  where department_id=p_department and week_start<holdout;
 select * into existing from proguard_private.mary_forecast_snapshots where department_id=p_department and holdout_week=holdout;
 if found then
  return jsonb_build_object('enabled',false,'reason','awaiting_review','id',existing.id,'promotion',false);
 end if;
 insert into proguard_private.mary_forecast_snapshots(department_id,holdout_week,baseline_count,actual_count,abs_error,history_weeks,created_by)
 values(p_department,holdout,baseline,actual,abs(baseline-actual),n,auth.uid())
 returning id into created;
 return jsonb_build_object('enabled',false,'reason','awaiting_review','id',created,'baseline',baseline,'abs_error',abs(baseline-actual),'promotion',false);
end; $$;

create function proguard_private.mary_review_forecast(p_id uuid,p_approve boolean)
returns text language plpgsql security definer set search_path='' as $$
declare row proguard_private.mary_forecast_snapshots%rowtype; next_status text;
begin
 select * into row from proguard_private.mary_forecast_snapshots where id=p_id for update;
 if not found or auth.uid() is null or auth.jwt()->>'aal' is distinct from 'aal2' or auth.uid()=row.created_by
  or not public.can_access_crm(row.department_id) or p_approve is null then
  raise exception 'Independent forecast review required' using errcode='42501';
 end if;
 if row.status<>'pending' then return row.status; end if;
 next_status:=case when p_approve then 'approved' else 'rejected' end;
 update proguard_private.mary_forecast_snapshots set status=next_status,reviewed_by=auth.uid(),reviewed_at=clock_timestamp() where id=row.id;
 return next_status;
end; $$;

create function proguard_private.mary_demand_recommendation(p_department uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare snap proguard_private.mary_forecast_snapshots%rowtype; newest date; n integer;
begin
 if auth.uid() is null or not public.can_access_crm(p_department) then
  raise exception 'Forecast denied' using errcode='42501';
 end if;
 select count(*), max(week_start) into n, newest from proguard_private.mary_demand_weeks where department_id=p_department;
 if n<4 then return jsonb_build_object('enabled',false,'reason','insufficient_history','advice',null,'promotion',false); end if;
 select * into snap from proguard_private.mary_forecast_snapshots
  where department_id=p_department and status='approved' order by holdout_week desc limit 1;
 if not found or snap.holdout_week is distinct from newest then
  return jsonb_build_object('enabled',false,'reason','stale_forecast','advice',null,'promotion',false);
 end if;
 return jsonb_build_object('enabled',true,'reason','reviewed_baseline','holdout_week',snap.holdout_week,
  'baseline',snap.baseline_count,'abs_error',snap.abs_error,'advice',
  'Linha de base revisada. Não é decisão de tripulação nem de preço.','promotion',false);
end; $$;

create function proguard_private.mary_release_decision()
returns jsonb language sql stable security definer set search_path='' as $$
 select case when auth.uid() is null then null
  else jsonb_build_object('decision','no_go','promotion',false,'reason','external_acceptance_open','sprint','06') end;
$$;

create function public.mary_record_marine(p_department uuid,p_kind text,p_source text,p_observed timestamptz,p_hours numeric,p_summary text,p_magnitude numeric,p_key uuid)
returns uuid language sql security invoker set search_path='' as $$select proguard_private.mary_record_marine(p_department,p_kind,p_source,p_observed,p_hours,p_summary,p_magnitude,p_key)$$;
create function public.mary_review_marine(p_id uuid,p_approve boolean)
returns text language sql security invoker set search_path='' as $$select proguard_private.mary_review_marine(p_id,p_approve)$$;
create function public.mary_marine_customer(p_thread uuid)
returns text language sql security invoker set search_path='' as $$select proguard_private.mary_marine_customer(p_thread)$$;
create function public.mary_record_demand(p_department uuid,p_week date,p_count integer,p_evidence text,p_key uuid)
returns uuid language sql security invoker set search_path='' as $$select proguard_private.mary_record_demand(p_department,p_week,p_count,p_evidence,p_key)$$;
create function public.mary_build_forecast(p_department uuid)
returns jsonb language sql security invoker set search_path='' as $$select proguard_private.mary_build_forecast(p_department)$$;
create function public.mary_review_forecast(p_id uuid,p_approve boolean)
returns text language sql security invoker set search_path='' as $$select proguard_private.mary_review_forecast(p_id,p_approve)$$;
create function public.mary_demand_recommendation(p_department uuid)
returns jsonb language sql stable security invoker set search_path='' as $$select proguard_private.mary_demand_recommendation(p_department)$$;
create function public.mary_release_decision()
returns jsonb language sql stable security invoker set search_path='' as $$select proguard_private.mary_release_decision()$$;

revoke all on function
 proguard_private.mary_record_marine(uuid,text,text,timestamptz,numeric,text,numeric,uuid),
 public.mary_record_marine(uuid,text,text,timestamptz,numeric,text,numeric,uuid),
 proguard_private.mary_review_marine(uuid,boolean), public.mary_review_marine(uuid,boolean),
 proguard_private.mary_marine_customer(uuid), public.mary_marine_customer(uuid),
 proguard_private.mary_record_demand(uuid,date,integer,text,uuid), public.mary_record_demand(uuid,date,integer,text,uuid),
 proguard_private.mary_build_forecast(uuid), public.mary_build_forecast(uuid),
 proguard_private.mary_review_forecast(uuid,boolean), public.mary_review_forecast(uuid,boolean),
 proguard_private.mary_demand_recommendation(uuid), public.mary_demand_recommendation(uuid),
 proguard_private.mary_release_decision(), public.mary_release_decision()
 from public,anon,authenticated,service_role;
grant execute on function
 proguard_private.mary_record_marine(uuid,text,text,timestamptz,numeric,text,numeric,uuid),
 public.mary_record_marine(uuid,text,text,timestamptz,numeric,text,numeric,uuid),
 proguard_private.mary_review_marine(uuid,boolean), public.mary_review_marine(uuid,boolean),
 proguard_private.mary_marine_customer(uuid), public.mary_marine_customer(uuid),
 proguard_private.mary_record_demand(uuid,date,integer,text,uuid), public.mary_record_demand(uuid,date,integer,text,uuid),
 proguard_private.mary_build_forecast(uuid), public.mary_build_forecast(uuid),
 proguard_private.mary_review_forecast(uuid,boolean), public.mary_review_forecast(uuid,boolean),
 proguard_private.mary_demand_recommendation(uuid), public.mary_demand_recommendation(uuid),
 proguard_private.mary_release_decision(), public.mary_release_decision()
 to authenticated;
grant execute on function proguard_private.mary_marine_customer(uuid), public.mary_marine_customer(uuid) to service_role;
commit;
