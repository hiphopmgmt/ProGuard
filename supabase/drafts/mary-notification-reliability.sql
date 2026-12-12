-- Read-only reliability dashboard. Existing scope rules apply; no resend or settlement.
create function proguard_private.mary_notification_reliability(p_days integer default 7) returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not exists(select 1 from public.memberships m where m.user_id=auth.uid() and m.active) then raise exception 'Staff required' using errcode='42501';end if;
 if p_days is null or p_days not between 1 and 30 then raise exception 'Invalid period' using errcode='22023';end if;
 return (with scoped as (
  select j.id,j.kind,j.department_id,j.state,j.created_at from proguard_private.mary_proactive_jobs j
  where j.created_at>=now()-make_interval(days=>p_days) and j.created_at<=now()
  and case when j.kind in ('finance_overdue','settlement_pending','payment_pending') then public.can_access_finance(j.department_id) else public.can_access_crm(j.department_id) end
 ), delivery as (
  select j.id job_id,j.kind,j.department_id,o.id,o.created_at,o.status,o.provider_status,
  case when o.status='accepted' and o.provider_status in ('delivered','read') and exists(select 1 from proguard_private.meta_delivery_events e where (e.channel,e.account_ref,e.recipient_ref,e.provider_id,e.sender_ref)=(o.channel,o.account_ref,o.recipient_ref,o.provider_id,o.sender_ref) and e.status in ('delivered','read')) then 'delivered'
   when o.status='uncertain' or (o.status='sending' and o.lease_until<=now()) then 'uncertain'
   when o.status='failed' or o.provider_status='failed' then 'failed'
   when o.status='cancelled' then 'cancelled'
   when o.status='accepted' and o.created_at<now()-interval '15 minutes' then 'receipt_missing'
   when o.status='queued' and o.expires_at<=now() then 'queue_expired'
   else 'pending' end outcome
  from scoped j join proguard_private.meta_outbound o on o.auto_proactive_id=j.id
 ), summary as (
  select count(*) total,count(*) filter(where outcome='delivered') delivered,count(*) filter(where outcome='uncertain') uncertain,count(*) filter(where outcome='failed') failed,count(*) filter(where outcome='cancelled') cancelled,count(*) filter(where outcome='receipt_missing') receipt_missing,count(*) filter(where outcome='queue_expired') queue_expired,count(*) filter(where outcome='pending') pending from delivery
 ), grouped as (
  select d.kind,count(*) total,count(*) filter(where outcome='delivered') delivered,count(*) filter(where outcome in ('uncertain','failed','receipt_missing','queue_expired')) review from delivery d group by d.kind
 ), review_rows as (
  select d.id,d.job_id,d.kind,dep.name department,d.outcome,d.created_at from delivery d join public.departments dep on dep.id=d.department_id where d.outcome in ('uncertain','failed','receipt_missing','queue_expired') order by d.created_at,d.id limit 100
 )
 select jsonb_build_object('days',p_days,'as_of',now(),'events',(select count(*) from scoped),'without_send',(select count(*) from scoped j where not exists(select 1 from delivery d where d.job_id=j.id)),'totals',(select to_jsonb(s) from summary s),'by_kind',coalesce((select jsonb_agg(to_jsonb(g) order by g.review desc,g.kind) from grouped g),'[]'::jsonb),'review',coalesce((select jsonb_agg(to_jsonb(r) order by r.created_at,r.id) from review_rows r),'[]'::jsonb)));
end;$$;
create function public.mary_notification_reliability(p_days integer default 7) returns jsonb language sql stable security invoker set search_path='' as $$select proguard_private.mary_notification_reliability(p_days)$$;
revoke all on function proguard_private.mary_notification_reliability(integer),public.mary_notification_reliability(integer) from public,anon,authenticated,service_role;
grant execute on function proguard_private.mary_notification_reliability(integer),public.mary_notification_reliability(integer) to authenticated;
