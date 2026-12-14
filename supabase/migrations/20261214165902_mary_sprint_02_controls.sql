begin;
set local lock_timeout='3s';

-- The existing command receipt is written once under the same transaction
-- as the domain write and audit. A replay returns the receipt without a new event.
create function proguard_private.mary_routine_outbox() returns trigger
language plpgsql set search_path='' as $$
begin
 insert into proguard_private.outbox(event_key,aggregate_id,event_type,payload)
 values ('mary.routine:'||new.actor_id||':'||new.request_key,
   (new.result->>'id')::uuid,'mary.erp.'||new.operation,
   jsonb_build_object('status',new.result->>'status'));
 return new;
end; $$;
revoke all on function proguard_private.mary_routine_outbox() from public,anon,authenticated,service_role;
create trigger mary_routine_outbox after insert on proguard_private.mary_routine_receipts
 for each row execute function proguard_private.mary_routine_outbox();

-- Long-term preferences remain separate from the two-hour conversation context.
-- Reuse the strict identity predicate for every read, including new threads.
create or replace function proguard_private.mary_personalization(p_thread uuid)
returns jsonb language sql stable security invoker set search_path='' as $$
 select jsonb_object_agg(p.field,p.value)
 from proguard_private.mary_threads t
 join proguard_private.mary_customer_preferences p on p.customer_id=proguard_private.mary_verified_customer(t.id)
 join proguard_private.mary_customer_consents c on c.customer_id=p.customer_id and c.channel=t.channel
  and c.purpose='personalization' and c.status='granted' and c.expires_at>now()
 where t.id=p_thread and p.field in ('language','treatment','format') and p.expires_at>now()
$$;

-- Retain the audit reference and process the already documented privacy request.
-- This only erases Mary's preferences. ERP records use their own workflows.
create function proguard_private.mary_erase_preferences() returns trigger
language plpgsql set search_path='' as $$
begin
 delete from proguard_private.mary_customer_preferences where customer_id=new.customer_id;
 return new;
end; $$;
revoke all on function proguard_private.mary_erase_preferences() from public,anon,authenticated,service_role;
create trigger mary_erase_preferences after insert on proguard_private.mary_privacy_requests
 for each row when (new.kind in ('deletion','anonymization'))
 execute function proguard_private.mary_erase_preferences();

-- Atomic ceiling for automated attempts. An unknown cost or zero budget
-- disables the account. Uncertain attempts still count against the budget.
create function proguard_private.mary_check_delivery_budget() returns trigger
language plpgsql set search_path='' as $$
declare policy proguard_private.mary_delivery_policies%rowtype;
 expected integer;
 reservation_count bigint;
 cost bigint;
begin
 select * into policy from proguard_private.mary_delivery_policies
 where (channel,account_ref,recipient_ref)=(new.channel,new.account_ref,new.recipient_ref) for update;
 select case kind when 'text' then policy.text_cost_minor when 'template' then policy.template_cost_minor end
 into expected from proguard_private.meta_outbound
 where id=new.outbound_id and (channel,account_ref,recipient_ref)=(new.channel,new.account_ref,new.recipient_ref);
 if policy.active is distinct from true or policy.expires_at<=clock_timestamp()
   or policy.budget_minor<=0 or expected is null or expected<>new.reserved_minor then
   raise exception 'Automated sending budget unavailable' using errcode='23514';
 end if;
 select count(*),coalesce(sum(reserved_minor),0) into reservation_count,cost
 from proguard_private.mary_delivery_attempts
 where (channel,account_ref,recipient_ref)=(new.channel,new.account_ref,new.recipient_ref)
 and created_at>clock_timestamp()-interval '24 hours';
 if reservation_count>=policy.daily_max or cost+expected>policy.budget_minor then
   raise exception 'Automated sending quota exceeded' using errcode='23514';
 end if;
 new.created_at:=clock_timestamp();
 return new;
end; $$;
revoke all on function proguard_private.mary_check_delivery_budget() from public,anon,authenticated,service_role;
create trigger mary_check_delivery_budget before insert on proguard_private.mary_delivery_attempts
 for each row execute function proguard_private.mary_check_delivery_budget();

create function proguard_private.mary_delivery_health() returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if not coalesce(proguard_private.mary_core_role() in ('manager','admin'),false) then
  raise exception 'Manager MFA required' using errcode='42501';
 end if;
 return (
 with outbound as (
  select o.id,o.provider_status,o.status,o.next_at,o.approved_at from proguard_private.meta_outbound o
   where public.can_manage_catalog(o.department_id)
 ), pending as (
  select j.due_at from proguard_private.mary_delivery_jobs j
  join proguard_private.mary_threads t on t.id=j.thread_id
  where j.state='scheduled' and public.can_manage_catalog(t.department_id)
 ), recent as (
  select distinct on (o.id,a.operation) o.id,a.operation,a.created_at,o.approved_at,o.provider_status
  from outbound o join proguard_private.meta_send_audit a on a.outbound_id=o.id
  where a.created_at>now()-interval '24 hours' and a.operation in ('accepted','failed')
  order by o.id,a.operation,a.created_at desc
 )
 select jsonb_build_object(
  'scheduled',(select count(*) from pending),
  'overdue',(select count(*) from pending where due_at<now()),
  'oldest_due_seconds',(select extract(epoch from now()-min(due_at))::integer from pending where due_at<now()),
  'queued',(select count(*) from outbound where status='queued'),
  'sending',(select count(*) from outbound where status='sending'),
  'uncertain',(select count(*) from outbound where status='uncertain'),
  'failed_24h',(select count(*) from recent where operation='failed'),
  'accepted_24h',(select count(*) from recent where operation='accepted'),
  'delivered_24h',(select count(*) from recent where operation='accepted' and provider_status in ('delivered','read')),
  'p95_accept_ms',(select percentile_cont(0.95) within group(order by extract(epoch from created_at-approved_at)*1000)
    from recent where operation='accepted' and created_at>=approved_at),
  'reserved_minor_24h',(select coalesce(sum(a.reserved_minor),0) from proguard_private.mary_delivery_attempts a
    join outbound o on o.id=a.outbound_id where a.created_at>now()-interval '24 hours'),
  'enabled_accounts',(select count(*) from proguard_private.mary_delivery_policies p
    where p.active and p.expires_at>now() and p.budget_minor>0 and public.can_manage_catalog(p.department_id))
 ));
end; $$;
create function public.mary_delivery_health() returns jsonb
language sql stable security invoker set search_path='' as $$select proguard_private.mary_delivery_health()$$;
revoke all on function proguard_private.mary_delivery_health(),public.mary_delivery_health() from public,anon,authenticated,service_role;
grant execute on function proguard_private.mary_delivery_health(),public.mary_delivery_health() to authenticated;

-- Legacy automatic replies share the same pause as scheduled messages.
-- Lock the scope while claiming a message so a pause/takeover can win the race.
create function proguard_private.mary_guard_automatic_claim() returns trigger
language plpgsql set search_path='' as $$
begin
 perform from proguard_private.mary_center_control where singleton for share nowait;
 perform from proguard_private.mary_threads where id=new.thread_id for share nowait;
 if not proguard_private.mary_automation_allowed(new.thread_id) then
  raise exception 'Mary automation paused for this conversation' using errcode='55000';
 end if;
 return new;
end; $$;
revoke all on function proguard_private.mary_guard_automatic_claim() from public,anon,authenticated,service_role;
create trigger mary_guard_automatic_claim before update of status on proguard_private.meta_outbound
 for each row when (new.status='sending' and (new.auto_public_topic is not null or new.auto_proactive_id is not null or new.mary_job_id is not null))
 execute function proguard_private.mary_guard_automatic_claim();

create function proguard_private.mary_cancel_legacy_queue() returns trigger
language plpgsql set search_path='' as $$
declare thread_filter uuid;
begin
 if tg_table_name='mary_threads' then thread_filter:=new.id; end if;
 with locked as (
  select id from proguard_private.meta_outbound
  where status='queued' and (auto_public_topic is not null or auto_proactive_id is not null)
   and (thread_filter is null or thread_id=thread_filter)
  for update skip locked
 ), changed as (
  update proguard_private.meta_outbound o set status='cancelled',error_code='dispatch_cancelled'
  from locked l where o.id=l.id returning o.id
 )
 insert into proguard_private.meta_send_audit(outbound_id,operation)
 select id,'dispatch_cancelled' from changed;
 return new;
end; $$;
revoke all on function proguard_private.mary_cancel_legacy_queue() from public,anon,authenticated,service_role;
create trigger mary_cancel_legacy_queue_on_pause after update of paused on proguard_private.mary_center_control
 for each row when (new.paused and not old.paused) execute function proguard_private.mary_cancel_legacy_queue();
create trigger mary_cancel_legacy_queue_on_takeover after update of state on proguard_private.mary_threads
 for each row when (new.state='human_owned' and old.state<>new.state) execute function proguard_private.mary_cancel_legacy_queue();
commit;
