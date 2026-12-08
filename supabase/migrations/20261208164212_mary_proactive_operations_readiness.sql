
-- S27–S32: deterministic operational watch, internal-only maintenance and scoped diagnostics.
create table proguard_private.ops_alerts(
 department_id uuid not null references public.departments(id),
 kind text not null check(kind in ('booking_upcoming','payment_pending','quote_expiring','quote_expired','task_overdue','maintenance_overdue','inbox_waiting','delivery_uncertain','finance_overdue','settlement_pending')),
 occurrence_count bigint not null check(occurrence_count>=0),
 revision bigint not null default 1,
 state text not null check(state in ('open','acknowledged','escalated','resolved')),
 first_seen timestamptz not null default clock_timestamp(),updated_at timestamptz not null default clock_timestamp(),
 actor_id uuid, reviewed_at timestamptz,
 primary key(department_id,kind),check((state='resolved')=(occurrence_count=0))
);
create table proguard_private.ops_alert_events(
 id uuid primary key default gen_random_uuid(),department_id uuid not null references public.departments(id),kind text not null,revision bigint not null,operation text not null,actor_id uuid,created_at timestamptz not null default clock_timestamp()
);
create table proguard_private.ops_runs(
 id uuid primary key, source text not null check(source in ('worker','n8n')),created_at timestamptz not null default clock_timestamp(),result jsonb not null
);
create table proguard_private.ops_release_checks(
 check_key text primary key check(check_key in ('auth_browser','department_scope','catalog_policy','finance_acceptance','meta_test_accounts','provider_privacy','worker_host','scheduler','backup_restore','incident_runbook')),
 status text not null check(status in ('pending','passed','failed')),
 evidence text not null check(char_length(trim(evidence)) between 3 and 500),actor_id uuid not null,updated_at timestamptz not null default clock_timestamp()
);
alter table proguard_private.ops_alerts enable row level security; revoke all on proguard_private.ops_alerts from public,anon,authenticated,service_role;
alter table proguard_private.ops_alert_events enable row level security; revoke all on proguard_private.ops_alert_events from public,anon,authenticated,service_role;
alter table proguard_private.ops_runs enable row level security; revoke all on proguard_private.ops_runs from public,anon,authenticated,service_role;
alter table proguard_private.ops_release_checks enable row level security; revoke all on proguard_private.ops_release_checks from public,anon,authenticated,service_role;
create function proguard_private.ops_is_admin() returns boolean language sql stable security invoker set search_path='' as $$
 select exists(select 1 from public.memberships m where m.user_id=auth.uid() and m.active and m.role='admin' and auth.jwt()->>'aal'='aal2')
$$;
revoke all on function proguard_private.ops_is_admin() from public,anon,authenticated,service_role;
create function proguard_private.ops_alert_scope(p_dept uuid,p_kind text) returns boolean language sql stable security invoker set search_path='' as $$
 select case when p_kind in ('finance_overdue','settlement_pending') then public.can_access_finance(p_dept) else public.can_access_crm(p_dept) end
$$;
revoke all on function proguard_private.ops_alert_scope(uuid,text) from public,anon,authenticated,service_role;
create function proguard_private.ops_scan() returns integer language plpgsql security invoker set search_path='' as $$
declare r record;old proguard_private.ops_alerts%rowtype;n integer:=0;
begin
 for r in
 with candidates as (
 select department_id,'booking_upcoming' kind,count(*) n from proguard_private.bookings where status='CONFIRMED' and service_start>now() and service_start<=now()+interval '24 hours' group by department_id
 union all select department_id,'payment_pending',count(*) from proguard_private.bookings where status='PENDING_PAYMENT' and hold_expires_at>now() group by department_id
 union all select department_id,'quote_expiring',count(*) from proguard_private.mary_sales_quotes where status='offered' and expires_at>now() and expires_at<=now()+interval '10 minutes' group by department_id
 union all select department_id,'quote_expired',count(*) from proguard_private.mary_sales_quotes where status='offered' and expires_at<=now() and expires_at>now()-interval '24 hours' group by department_id
 union all select department_id,'task_overdue',count(*) from public.operational_tasks where status in ('open','in_progress') and due_at<now() group by department_id
 union all select department_id,'maintenance_overdue',count(*) from public.maintenance_orders where status in ('planned','in_progress') and planned_end<now() group by department_id
 union all select department_id,'inbox_waiting',count(*) from proguard_private.channel_inbox where department_id is not null and status in ('queued','review_required') and received_at<now()-interval '15 minutes' and not exists(select 1 from proguard_private.meta_outbound o where o.inbox_id=channel_inbox.id and o.status='accepted' and o.provider_status is distinct from 'failed') group by department_id
 union all select department_id,'delivery_uncertain',count(*) from proguard_private.meta_outbound where status='uncertain' group by department_id
 union all select department_id,'finance_overdue',count(*) from public.finance_obligations o where due_date<(now() at time zone 'America/Fortaleza')::date and amount_minor>coalesce((select sum(c.amount_minor) from public.finance_cash_movements c where c.obligation_id=o.id and c.department_id=o.department_id and c.direction=o.direction),0) group by department_id
 union all select department_id,'settlement_pending',count(*) from public.finance_settlement_requests where status='pending' group by department_id
 )
 select coalesce(c.department_id,a.department_id) department_id,coalesce(c.kind,a.kind) kind,coalesce(c.n,0) n from candidates c full join proguard_private.ops_alerts a on a.department_id=c.department_id and a.kind=c.kind
 loop
 select * into old from proguard_private.ops_alerts where department_id=r.department_id and kind=r.kind for update;
 if not found then
 insert into proguard_private.ops_alerts(department_id,kind,occurrence_count,state) values(r.department_id,r.kind,r.n,'open');
 insert into proguard_private.ops_alert_events(department_id,kind,revision,operation) values(r.department_id,r.kind,1,'opened');n:=n+1;
 elsif old.occurrence_count<>r.n then
 update proguard_private.ops_alerts set occurrence_count=r.n,revision=revision+1,state=case when r.n=0 then 'resolved' else 'open' end,updated_at=clock_timestamp(),actor_id=null,reviewed_at=null where department_id=r.department_id and kind=r.kind;
 insert into proguard_private.ops_alert_events(department_id,kind,revision,operation) values(r.department_id,r.kind,old.revision+1,case when r.n=0 then 'resolved' else 'changed' end);n:=n+1;
 end if;
 end loop;
 return n;
end; $$;
revoke all on function proguard_private.ops_scan() from public,anon,authenticated,service_role;
create function proguard_private.run_ops_tick(p_id uuid,p_source text) returns jsonb language plpgsql security definer set search_path='' as $$ declare v jsonb;n integer;e integer;c integer;l integer;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Service required' using errcode='42501';end if;
 if p_id is null or p_source is null or p_source not in ('worker','n8n') then raise exception 'Invalid run' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended('proguard-ops-tick',0));
 select result into v from proguard_private.ops_runs where id=p_id;if found then return v;end if;
 if exists(select 1 from proguard_private.ops_runs where created_at>clock_timestamp()-interval '30 seconds') then return jsonb_build_object('status','throttled');end if;
 e:=proguard_private.expire_booking_holds(100);
 update proguard_private.meta_outbound set status='uncertain',error_code='lease_expired',lease=null,lease_until=null where status='sending' and lease_until<=clock_timestamp();get diagnostics l=row_count;
 update proguard_private.meta_outbound set status='cancelled',error_code='queue_expired' where status in ('pending','queued') and expires_at<=clock_timestamp();get diagnostics c=row_count;
 n:=proguard_private.ops_scan();
 v:=jsonb_build_object('status','completed','expired_holds',e,'cancelled_messages',c,'uncertain_messages',l,'changed_alerts',n);
 insert into proguard_private.ops_runs(id,source,result) values(p_id,p_source,v);return v;
end; $$;
revoke all on function proguard_private.run_ops_tick(uuid,text) from public,anon,authenticated,service_role;
grant execute on function proguard_private.run_ops_tick(uuid,text) to service_role;
create function public.run_ops_tick(p_id uuid,p_source text) returns jsonb language sql security invoker set search_path='' as $$ select proguard_private.run_ops_tick(p_id,p_source); $$;
revoke all on function public.run_ops_tick(uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.run_ops_tick(uuid,text) to service_role;
create function proguard_private.staff_ops_alerts() returns jsonb language plpgsql stable security definer set search_path='' as $$ begin
 if auth.uid() is null then raise exception 'Access denied' using errcode='42501';end if;
 return (select jsonb_build_object('last_scan',(select max(created_at) from proguard_private.ops_runs),'alerts',coalesce(jsonb_agg(to_jsonb(x) order by x.updated_at desc),'[]'::jsonb)) from (select a.department_id,d.name department_name,a.kind,a.occurrence_count,a.state,a.revision,a.updated_at,a.reviewed_at,public.can_review_mary(a.department_id,case when a.kind in ('finance_overdue','settlement_pending') then 'financial_question' else 'answer_review' end) can_escalate from proguard_private.ops_alerts a join public.departments d on d.id=a.department_id where proguard_private.ops_alert_scope(a.department_id,a.kind) order by a.updated_at desc limit 200)x);
end; $$;
revoke all on function proguard_private.staff_ops_alerts() from public,anon,authenticated,service_role;
grant execute on function proguard_private.staff_ops_alerts() to authenticated;
create function public.staff_ops_alerts() returns jsonb language sql stable security invoker set search_path='' as $$ select proguard_private.staff_ops_alerts(); $$;
revoke all on function public.staff_ops_alerts() from public,anon,authenticated,service_role;
grant execute on function public.staff_ops_alerts() to authenticated;
create function proguard_private.review_ops_alert(p_dept uuid,p_kind text,p_revision bigint,p_action text) returns boolean language plpgsql security definer set search_path='' as $$ declare a proguard_private.ops_alerts%rowtype;
begin
 if auth.uid() is null or not proguard_private.ops_alert_scope(p_dept,p_kind) then raise exception 'Access denied' using errcode='42501';end if;
 select * into a from proguard_private.ops_alerts where department_id=p_dept and kind=p_kind for update;
 if not found or a.revision<>p_revision or a.state='resolved' or p_action not in ('acknowledge','escalate') or p_action is null then return false;end if;
 if p_action='escalate' and not public.can_review_mary(p_dept,case when p_kind in ('finance_overdue','settlement_pending') then 'financial_question' else 'answer_review' end) then raise exception 'Review denied' using errcode='42501';end if;
 if a.state='escalated' or (a.state='acknowledged' and p_action='acknowledge') then return true;end if;
 update proguard_private.ops_alerts set state=case when p_action='escalate' then 'escalated' else 'acknowledged' end,actor_id=auth.uid(),reviewed_at=clock_timestamp(),updated_at=clock_timestamp() where department_id=p_dept and kind=p_kind;
 insert into proguard_private.ops_alert_events(department_id,kind,revision,operation,actor_id) values(p_dept,p_kind,p_revision,p_action,auth.uid());return true;
end; $$;
revoke all on function proguard_private.review_ops_alert(uuid,text,bigint,text) from public,anon,authenticated,service_role;
grant execute on function proguard_private.review_ops_alert(uuid,text,bigint,text) to authenticated;
create function public.review_ops_alert(p_dept uuid,p_kind text,p_revision bigint,p_action text) returns boolean language sql security invoker set search_path='' as $$ select proguard_private.review_ops_alert(p_dept,p_kind,p_revision,p_action); $$;
revoke all on function public.review_ops_alert(uuid,text,bigint,text) from public,anon,authenticated,service_role;
grant execute on function public.review_ops_alert(uuid,text,bigint,text) to authenticated;
create function proguard_private.admin_ops_status() returns jsonb language plpgsql stable security definer set search_path='' as $$ begin
 if not proguard_private.ops_is_admin() then raise exception 'Admin required' using errcode='42501';end if;
 return jsonb_build_object('channels',(select coalesce(jsonb_agg(jsonb_build_object('channel',channel,'department_id',department_id,'active',active,'outbound_enabled',outbound_enabled)),'[]'::jsonb) from proguard_private.meta_channel_accounts),'runs',(select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc),'[]'::jsonb) from (select id,source,created_at,result from proguard_private.ops_runs order by created_at desc limit 20)x),'queues',jsonb_build_object('inbound_queued',(select count(*) from proguard_private.channel_inbox where status='queued'),'outbound_queued',(select count(*) from proguard_private.meta_outbound where status='queued'),'outbound_uncertain',(select count(*) from proguard_private.meta_outbound where status='uncertain'),'outbox_pending',(select count(*) from proguard_private.outbox where status='pending')),'checks',(select coalesce(jsonb_agg(to_jsonb(c)),'[]'::jsonb) from proguard_private.ops_release_checks c));
end; $$;
revoke all on function proguard_private.admin_ops_status() from public,anon,authenticated,service_role;
grant execute on function proguard_private.admin_ops_status() to authenticated;
create function public.admin_ops_status() returns jsonb language sql stable security invoker set search_path='' as $$ select proguard_private.admin_ops_status(); $$;
revoke all on function public.admin_ops_status() from public,anon,authenticated,service_role;
grant execute on function public.admin_ops_status() to authenticated;
create function proguard_private.pause_ops_channel(p_channel text,p_dept uuid) returns integer language plpgsql security definer set search_path='' as $$ declare n integer;
begin
 if not proguard_private.ops_is_admin() then raise exception 'Admin required' using errcode='42501';end if;
 if p_channel is null or p_channel not in ('whatsapp','instagram') or p_dept is null then raise exception 'Invalid channel' using errcode='22023';end if;
 update proguard_private.meta_channel_accounts set outbound_enabled=false where channel=p_channel and department_id=p_dept and outbound_enabled;get diagnostics n=row_count;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),p_dept,'meta_channel','pause_'||p_channel);return n;
end; $$;
revoke all on function proguard_private.pause_ops_channel(text,uuid) from public,anon,authenticated,service_role;
grant execute on function proguard_private.pause_ops_channel(text,uuid) to authenticated;
create function public.pause_ops_channel(p_channel text,p_dept uuid) returns integer language sql security invoker set search_path='' as $$ select proguard_private.pause_ops_channel(p_channel,p_dept); $$;
revoke all on function public.pause_ops_channel(text,uuid) from public,anon,authenticated,service_role;
grant execute on function public.pause_ops_channel(text,uuid) to authenticated;
create function proguard_private.admin_ops_audit() returns jsonb language plpgsql stable security definer set search_path='' as $$ begin
 if not proguard_private.ops_is_admin() then raise exception 'Admin required' using errcode='42501';end if;
 return (select coalesce(jsonb_agg(to_jsonb(x) order by x.occurred_at desc),'[]'::jsonb) from (select id,entity_id,entity_type,operation,occurred_at from proguard_private.audit_events order by occurred_at desc,id limit 100)x);
end; $$;
revoke all on function proguard_private.admin_ops_audit() from public,anon,authenticated,service_role;
grant execute on function proguard_private.admin_ops_audit() to authenticated;
create function public.admin_ops_audit() returns jsonb language sql stable security invoker set search_path='' as $$ select proguard_private.admin_ops_audit(); $$;
revoke all on function public.admin_ops_audit() from public,anon,authenticated,service_role;
grant execute on function public.admin_ops_audit() to authenticated;
create function proguard_private.record_ops_check(p_key text,p_status text,p_evidence text) returns boolean language plpgsql security definer set search_path='' as $$ begin
 if not proguard_private.ops_is_admin() then raise exception 'Admin required' using errcode='42501';end if;
 if p_status is null or p_status not in ('pending','passed','failed') or p_evidence is null or char_length(trim(p_evidence)) not between 3 and 500 then raise exception 'Invalid check' using errcode='22023';end if;
 insert into proguard_private.ops_release_checks(check_key,status,evidence,actor_id) values(p_key,p_status,trim(p_evidence),auth.uid()) on conflict(check_key) do update set status=excluded.status,evidence=excluded.evidence,actor_id=excluded.actor_id,updated_at=clock_timestamp();
 insert into proguard_private.audit_events(actor_id,entity_type,operation) values(auth.uid(),'release_check',p_key||':'||p_status);return true;
end; $$;
revoke all on function proguard_private.record_ops_check(text,text,text) from public,anon,authenticated,service_role;
grant execute on function proguard_private.record_ops_check(text,text,text) to authenticated;
create function public.record_ops_check(p_key text,p_status text,p_evidence text) returns boolean language sql security invoker set search_path='' as $$ select proguard_private.record_ops_check(p_key,p_status,p_evidence); $$;
revoke all on function public.record_ops_check(text,text,text) from public,anon,authenticated,service_role;
grant execute on function public.record_ops_check(text,text,text) to authenticated;
