
-- S45: human escalation is persisted atomically with triage, without a fabricated staff actor.
create table proguard_private.mary_handoff_cases(
 id uuid primary key default gen_random_uuid(),inbox_id uuid not null unique references proguard_private.channel_inbox(id),thread_id uuid not null references proguard_private.mary_threads(id),department_id uuid not null references public.departments(id),
 intent text not null,priority text not null check(priority in ('attention','priority')),
 state text not null default 'pending' check(state in ('pending','owned','resolved')),
 owner_id uuid,created_at timestamptz not null default clock_timestamp(),updated_at timestamptz not null default clock_timestamp(),resolved_by uuid,resolution text,
 check((state='pending')=(owner_id is null)),check((state='resolved')=(resolved_by is not null and resolution is not null))
);
alter table proguard_private.mary_handoff_cases enable row level security;
revoke all on proguard_private.mary_handoff_cases from public,anon,authenticated,service_role;
create function proguard_private.mary_handoff_from_triage() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.intent in ('human_handoff','restricted','unknown','media','booking','customer_support') and new.draft is null then
 insert into proguard_private.mary_handoff_cases(inbox_id,thread_id,department_id,intent,priority)
 select new.inbox_id,new.thread_id,t.department_id,new.intent,case when new.intent in ('human_handoff','restricted') then 'priority' else 'attention' end
 from proguard_private.mary_threads t join proguard_private.channel_inbox i on i.id=new.inbox_id and i.department_id=t.department_id where t.id=new.thread_id and t.state='review_only'
 on conflict(inbox_id) do nothing;
 end if;return new;
end; $$;
revoke all on function proguard_private.mary_handoff_from_triage() from public,anon,authenticated,service_role;
create trigger mary_handoff_triage after insert on proguard_private.mary_inbound_drafts for each row execute function proguard_private.mary_handoff_from_triage();
create function proguard_private.staff_handoff_cases() returns jsonb language plpgsql stable security definer set search_path='' as $$ 
begin
 if auth.uid() is null or not exists(select 1 from public.departments d where public.can_manage_catalog(d.id)) then raise exception 'Manager MFA required' using errcode='42501';end if;
 return (select coalesce(jsonb_agg(to_jsonb(x) order by (x.state='resolved'),(x.priority='priority') desc,x.created_at),'[]'::jsonb) from (select c.id,c.inbox_id,c.thread_id,d.name department_name,i.channel,c.intent,c.priority,c.state,c.owner_id=auth.uid() own_case,t.state thread_state,t.owner_id=auth.uid() own_thread,c.created_at,c.updated_at,c.resolution from proguard_private.mary_handoff_cases c join public.departments d on d.id=c.department_id join proguard_private.channel_inbox i on i.id=c.inbox_id join proguard_private.mary_threads t on t.id=c.thread_id where public.can_manage_catalog(c.department_id) order by (c.state='resolved'),(c.priority='priority') desc,c.created_at limit 200)x);
end; $$;
revoke all on function proguard_private.staff_handoff_cases() from public,anon,authenticated,service_role;
grant execute on function proguard_private.staff_handoff_cases() to authenticated;
create function public.staff_handoff_cases() returns jsonb language sql stable security invoker set search_path='' as $$ select proguard_private.staff_handoff_cases(); $$;
revoke all on function public.staff_handoff_cases() from public,anon,authenticated,service_role;
grant execute on function public.staff_handoff_cases() to authenticated;
create function proguard_private.act_handoff_case(p_id uuid,p_action text,p_note text) returns boolean language plpgsql security definer set search_path='' as $$ 
declare c proguard_private.mary_handoff_cases%rowtype;t proguard_private.mary_threads%rowtype;
begin
 select * into c from proguard_private.mary_handoff_cases where id=p_id for update;
 if auth.uid() is null or not found or not public.can_manage_catalog(c.department_id) then raise exception 'Manager MFA required' using errcode='42501';end if;
 if p_action='take' and c.state='pending' then
 perform proguard_private.change_mary_thread(c.thread_id,'takeover');
 update proguard_private.mary_handoff_cases set state='owned',owner_id=auth.uid(),updated_at=clock_timestamp() where id=c.id;
 elsif p_action='resolve' and c.state='owned' and c.owner_id=auth.uid() and p_note is not null and char_length(trim(p_note)) between 3 and 400 then
 select * into t from proguard_private.mary_threads where id=c.thread_id for share;
 if t.state<>'human_owned' or t.owner_id is distinct from auth.uid() then raise exception 'Thread ownership changed' using errcode='23514';end if;
 update proguard_private.mary_handoff_cases set state='resolved',resolved_by=auth.uid(),resolution=trim(p_note),updated_at=clock_timestamp() where id=c.id;
 elsif p_action='release' and c.state='owned' and (c.owner_id=auth.uid() or proguard_private.ops_is_admin()) then
 update proguard_private.mary_handoff_cases set state='pending',owner_id=null,updated_at=clock_timestamp() where id=c.id;
 else return false;end if;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),c.id,'mary_handoff',p_action);return true;
end; $$;
revoke all on function proguard_private.act_handoff_case(uuid,text,text) from public,anon,authenticated,service_role;
grant execute on function proguard_private.act_handoff_case(uuid,text,text) to authenticated;
create function public.act_handoff_case(p_id uuid,p_action text,p_note text) returns boolean language sql security invoker set search_path='' as $$ select proguard_private.act_handoff_case(p_id,p_action,p_note); $$;
revoke all on function public.act_handoff_case(uuid,text,text) from public,anon,authenticated,service_role;
grant execute on function public.act_handoff_case(uuid,text,text) to authenticated;

-- S46: approved marketing plans and manually evidenced aggregate performance. No sending, billing or PII export.
create table proguard_private.marketing_plans(
 id uuid primary key default gen_random_uuid(),department_id uuid not null references public.departments(id),
 title text not null check(char_length(trim(title)) between 3 and 160),channel text not null check(channel in ('instagram','whatsapp','google','website','email','other')),
 objective text not null check(char_length(trim(objective)) between 3 and 400),start_on date not null,end_on date not null check(end_on>=start_on and end_on-start_on<=365),
 budget_minor bigint not null check(budget_minor between 0 and 1000000000000),
 status text not null default 'draft' check(status in ('draft','approved','completed','cancelled')),created_by uuid not null,request_key uuid not null,created_at timestamptz not null default clock_timestamp(),reviewed_by uuid,reviewed_at timestamptz,review_note text,
 unique(created_by,request_key),check(status='draft' or (reviewed_by is not null and reviewed_by<>created_by and reviewed_at is not null))
);
create table proguard_private.marketing_daily(
 id uuid primary key default gen_random_uuid(),plan_id uuid not null references proguard_private.marketing_plans(id),report_date date not null,
 spend_minor bigint not null check(spend_minor between 0 and 1000000000000),impressions bigint not null check(impressions between 0 and 1000000000000),clicks bigint not null check(clicks between 0 and 1000000000000),conversions bigint not null check(conversions between 0 and 1000000000000),
 evidence text not null check(char_length(trim(evidence)) between 3 and 400),created_by uuid not null,created_at timestamptz not null default clock_timestamp(),unique(plan_id,report_date)
);
alter table proguard_private.marketing_plans enable row level security;revoke all on proguard_private.marketing_plans from public,anon,authenticated,service_role;
alter table proguard_private.marketing_daily enable row level security;revoke all on proguard_private.marketing_daily from public,anon,authenticated,service_role;
create function proguard_private.create_marketing_plan(p_dept uuid,p_title text,p_channel text,p_objective text,p_start date,p_end date,p_budget bigint,p_key uuid) returns uuid language plpgsql security definer set search_path='' as $$ 
declare m proguard_private.marketing_plans%rowtype;
begin
 if auth.uid() is null or not public.can_manage_catalog(p_dept) then raise exception 'Manager MFA required' using errcode='42501';end if;
 if p_key is null or p_title is null or p_channel is null or p_objective is null or p_start is null or p_end is null or p_budget is null then raise exception 'Invalid plan' using errcode='22023';end if;
 insert into proguard_private.marketing_plans(department_id,title,channel,objective,start_on,end_on,budget_minor,created_by,request_key) values(p_dept,trim(p_title),p_channel,trim(p_objective),p_start,p_end,p_budget,auth.uid(),p_key) on conflict(created_by,request_key) do nothing returning * into m;
 if not found then select * into m from proguard_private.marketing_plans where created_by=auth.uid() and request_key=p_key;
 if (m.department_id,m.title,m.channel,m.objective,m.start_on,m.end_on,m.budget_minor) is distinct from (p_dept,trim(p_title),p_channel,trim(p_objective),p_start,p_end,p_budget) then raise exception 'Request conflict' using errcode='23505';end if;return m.id;end if;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),m.id,'marketing_plan','created');return m.id;
end; $$;
revoke all on function proguard_private.create_marketing_plan(uuid,text,text,text,date,date,bigint,uuid) from public,anon,authenticated,service_role;
grant execute on function proguard_private.create_marketing_plan(uuid,text,text,text,date,date,bigint,uuid) to authenticated;
create function public.create_marketing_plan(p_dept uuid,p_title text,p_channel text,p_objective text,p_start date,p_end date,p_budget bigint,p_key uuid) returns uuid language sql security invoker set search_path='' as $$ select proguard_private.create_marketing_plan(p_dept,p_title,p_channel,p_objective,p_start,p_end,p_budget,p_key); $$;
revoke all on function public.create_marketing_plan(uuid,text,text,text,date,date,bigint,uuid) from public,anon,authenticated,service_role;
grant execute on function public.create_marketing_plan(uuid,text,text,text,date,date,bigint,uuid) to authenticated;
create function proguard_private.review_marketing_plan(p_id uuid,p_action text,p_note text) returns boolean language plpgsql security definer set search_path='' as $$ 
declare m proguard_private.marketing_plans%rowtype;n text;
begin
 select * into m from proguard_private.marketing_plans where id=p_id for update;
 if auth.uid() is null or not found or m.created_by=auth.uid() or not public.can_manage_catalog(m.department_id) then raise exception 'Independent manager review required' using errcode='42501';end if;
 if p_note is null or char_length(trim(p_note)) not between 3 and 400 then raise exception 'Invalid note' using errcode='22023';end if;
 n:=case when m.status='draft' and p_action='approve' then 'approved' when m.status in ('draft','approved') and p_action='cancel' then 'cancelled' when m.status='approved' and p_action='complete' then 'completed' end;if n is null then return false;end if;
 update proguard_private.marketing_plans set status=n,reviewed_by=auth.uid(),reviewed_at=clock_timestamp(),review_note=trim(p_note) where id=m.id;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),m.id,'marketing_plan',n);return true;
end; $$;
revoke all on function proguard_private.review_marketing_plan(uuid,text,text) from public,anon,authenticated,service_role;
grant execute on function proguard_private.review_marketing_plan(uuid,text,text) to authenticated;
create function public.review_marketing_plan(p_id uuid,p_action text,p_note text) returns boolean language sql security invoker set search_path='' as $$ select proguard_private.review_marketing_plan(p_id,p_action,p_note); $$;
revoke all on function public.review_marketing_plan(uuid,text,text) from public,anon,authenticated,service_role;
grant execute on function public.review_marketing_plan(uuid,text,text) to authenticated;
create function proguard_private.record_marketing_daily(p_plan uuid,p_date date,p_spend bigint,p_impressions bigint,p_clicks bigint,p_conversions bigint,p_evidence text) returns uuid language plpgsql security definer set search_path='' as $$ 
declare m proguard_private.marketing_plans%rowtype;r proguard_private.marketing_daily%rowtype;
begin
 select * into m from proguard_private.marketing_plans where id=p_plan for update;
 if auth.uid() is null or not found or not public.can_manage_catalog(m.department_id) then raise exception 'Manager MFA required' using errcode='42501';end if;
 if m.status not in ('approved','completed') or p_date is null or p_date<m.start_on or p_date>m.end_on or p_date>(now() at time zone 'America/Fortaleza')::date or p_evidence is null then raise exception 'Invalid reporting date or state' using errcode='23514';end if;
 insert into proguard_private.marketing_daily(plan_id,report_date,spend_minor,impressions,clicks,conversions,evidence,created_by) values(m.id,p_date,p_spend,p_impressions,p_clicks,p_conversions,trim(p_evidence),auth.uid()) on conflict(plan_id,report_date) do nothing returning * into r;
 if not found then select * into r from proguard_private.marketing_daily where plan_id=m.id and report_date=p_date;
 if (r.spend_minor,r.impressions,r.clicks,r.conversions,r.evidence) is distinct from (p_spend,p_impressions,p_clicks,p_conversions,trim(p_evidence)) then raise exception 'Immutable daily observation' using errcode='23505';end if;return r.id;end if;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),r.id,'marketing_daily','recorded');return r.id;
end; $$;
revoke all on function proguard_private.record_marketing_daily(uuid,date,bigint,bigint,bigint,bigint,text) from public,anon,authenticated,service_role;
grant execute on function proguard_private.record_marketing_daily(uuid,date,bigint,bigint,bigint,bigint,text) to authenticated;
create function public.record_marketing_daily(p_plan uuid,p_date date,p_spend bigint,p_impressions bigint,p_clicks bigint,p_conversions bigint,p_evidence text) returns uuid language sql security invoker set search_path='' as $$ select proguard_private.record_marketing_daily(p_plan,p_date,p_spend,p_impressions,p_clicks,p_conversions,p_evidence); $$;
revoke all on function public.record_marketing_daily(uuid,date,bigint,bigint,bigint,bigint,text) from public,anon,authenticated,service_role;
grant execute on function public.record_marketing_daily(uuid,date,bigint,bigint,bigint,bigint,text) to authenticated;
create function proguard_private.staff_marketing_plans() returns jsonb language plpgsql stable security definer set search_path='' as $$ 
begin
 if auth.uid() is null or not exists(select 1 from public.departments d where public.can_manage_catalog(d.id)) then raise exception 'Manager MFA required' using errcode='42501';end if;
 return (select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc),'[]'::jsonb) from (select m.id,d.name department_name,m.title,m.channel,m.objective,m.start_on,m.end_on,m.status,m.budget_minor::text budget_minor,m.created_by=auth.uid() own_request,m.created_at,m.review_note,coalesce((select sum(r.spend_minor) from proguard_private.marketing_daily r where r.plan_id=m.id),0)::text spend_minor,coalesce((select sum(r.impressions) from proguard_private.marketing_daily r where r.plan_id=m.id),0)::text impressions,coalesce((select sum(r.clicks) from proguard_private.marketing_daily r where r.plan_id=m.id),0)::text clicks,coalesce((select sum(r.conversions) from proguard_private.marketing_daily r where r.plan_id=m.id),0)::text conversions,(select count(*) from proguard_private.marketing_daily r where r.plan_id=m.id) reported_days from proguard_private.marketing_plans m join public.departments d on d.id=m.department_id where public.can_manage_catalog(m.department_id) order by m.created_at desc limit 100)x);
end; $$;
revoke all on function proguard_private.staff_marketing_plans() from public,anon,authenticated,service_role;
grant execute on function proguard_private.staff_marketing_plans() to authenticated;
create function public.staff_marketing_plans() returns jsonb language sql stable security invoker set search_path='' as $$ select proguard_private.staff_marketing_plans(); $$;
revoke all on function public.staff_marketing_plans() from public,anon,authenticated,service_role;
grant execute on function public.staff_marketing_plans() to authenticated;

-- S47: scoped inventory of pre-approved official Meta assets, not public file hosting.
create function proguard_private.staff_media_inventory() returns jsonb language plpgsql stable security definer set search_path='' as $$ 
begin
 if auth.uid() is null or not exists(select 1 from public.departments d where public.can_manage_catalog(d.id)) then raise exception 'Manager MFA required' using errcode='42501';end if;
 return (select coalesce(jsonb_agg(to_jsonb(x) order by x.expires_at desc),'[]'::jsonb) from (select s.id,d.name department_name,s.kind,s.label,s.language,s.active,s.expires_at,(a.active and a.outbound_enabled) account_ready from proguard_private.meta_send_assets s join proguard_private.meta_channel_accounts a on a.channel=s.channel and a.provider_account_id=s.account_ref and a.provider_recipient_id=s.recipient_ref join public.departments d on d.id=a.department_id where public.can_manage_catalog(a.department_id) order by s.expires_at desc limit 200)x);
end; $$;
revoke all on function proguard_private.staff_media_inventory() from public,anon,authenticated,service_role;
grant execute on function proguard_private.staff_media_inventory() to authenticated;
create function public.staff_media_inventory() returns jsonb language sql stable security invoker set search_path='' as $$ select proguard_private.staff_media_inventory(); $$;
revoke all on function public.staff_media_inventory() from public,anon,authenticated,service_role;
grant execute on function public.staff_media_inventory() to authenticated;
