-- M17. Provider events are claims only. A verified RECEIVED response, two
-- distinct authenticated finance staff and current allocations are required
-- before the original ERP settlement path records a single live movement.
begin;
set local lock_timeout='3s';

create unique index mary_pix_one_event on proguard_private.mary_pix_events(mode,provider_payment_id)
  where status='processing';

create function proguard_private.mary_pix_enqueue_event(p_mode text,p_event text,p_provider text,p_kind text)
returns boolean language plpgsql security invoker set search_path='' as $$
declare e proguard_private.mary_pix_events%rowtype;
begin
  -- Serialize a dispute with a competing final settlement for the same provider ID.
  perform 1 from proguard_private.mary_pix_charges where mode=p_mode and provider_payment_id=p_provider for update;
  insert into proguard_private.mary_pix_events(mode,event_id,provider_payment_id,kind)
    values(p_mode,p_event,p_provider,p_kind) on conflict(mode,event_id) do nothing;
  select * into e from proguard_private.mary_pix_events where mode=p_mode and event_id=p_event;
  if (e.provider_payment_id,e.kind) is distinct from (p_provider,p_kind) then
    raise exception 'Conflicting Pix event replay' using errcode='23505';
  end if;
  return true;
end; $$;

create function proguard_private.mary_pix_claim_event(p_mode text)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare e proguard_private.mary_pix_events%rowtype; c proguard_private.mary_pix_charges%rowtype;
  token uuid:=gen_random_uuid();
begin
  update proguard_private.mary_pix_events set lease=null,lease_until=null,
      status=case when attempts>=3 then 'review_required' else 'queued' end
    where mode=p_mode and status='processing' and lease_until<=clock_timestamp();
  -- An authenticated event may beat the charge commit. Keep it durable and
  -- flag orphaned mappings after the approval window instead of discarding it.
  update proguard_private.mary_pix_events ev set status='review_required'
    where mode=p_mode and status='queued' and received_at<clock_timestamp()-interval '30 minutes'
      and not exists(select 1 from proguard_private.mary_pix_charges ch where ch.mode=p_mode
          and ch.provider_payment_id=ev.provider_payment_id);
  update proguard_private.mary_pix_charges ch set status='review_required'
    where ch.mode=p_mode and ch.status<>'review_required' and exists
      (select 1 from proguard_private.mary_pix_events ev where ev.mode=p_mode
        and ev.provider_payment_id=ch.provider_payment_id and ev.status='review_required');
  select ev.* into e from proguard_private.mary_pix_events ev
    join proguard_private.mary_pix_charges ch on ch.mode=ev.mode and ch.provider_payment_id=ev.provider_payment_id
    where ev.mode=p_mode and ev.status='queued' and ev.attempts<3
      and not exists(select 1 from proguard_private.mary_pix_events prior where prior.mode=p_mode
        and prior.provider_payment_id=ev.provider_payment_id and prior.status='processing')
    order by ev.received_at,ev.event_id limit 1 for update of ch,ev skip locked;
  if not found then return null; end if;
  select * into strict c from proguard_private.mary_pix_charges where mode=p_mode and provider_payment_id=e.provider_payment_id;
  update proguard_private.mary_pix_events set status='processing',lease=token,lease_until=clock_timestamp()+interval '2 minutes',
    attempts=attempts+1 where mode=p_mode and event_id=e.event_id;
  return jsonb_build_object('lease',token,
    'event',jsonb_build_object('event_id',e.event_id,'kind',e.kind,'mode',e.mode,'provider_payment_id',e.provider_payment_id),
    'job',jsonb_build_object('id',c.id,'mode',c.mode,'customer_id',c.provider_customer,
      'provider_payment_id',c.provider_payment_id,'amount_minor',c.amount_minor,'due_date',c.due_date));
end; $$;

create function proguard_private.mary_pix_finish_event(p_mode text,p_event text,p_lease uuid,p_status text,p_amount bigint,p_paid_on date)
returns boolean language plpgsql security invoker set search_path='' as $$
declare e proguard_private.mary_pix_events%rowtype; c proguard_private.mary_pix_charges%rowtype;
  review boolean:=false;
begin
  if p_status is null or p_status not in ('observed','receipt_evidence','retry','review_required') then
    raise exception 'Invalid verification outcome' using errcode='22023';
  end if;
  select ch.* into c from proguard_private.mary_pix_charges ch
    join proguard_private.mary_pix_events ev on ev.mode=ch.mode and ev.provider_payment_id=ch.provider_payment_id
    where ev.mode=p_mode and ev.event_id=p_event and ev.status='processing' and ev.lease=p_lease for update of ch;
  if not found then return false; end if;
  select * into e from proguard_private.mary_pix_events where mode=p_mode and event_id=p_event
    and status='processing' and lease=p_lease and lease_until>clock_timestamp() for update;
  if not found then return false; end if;
  if p_status='retry' and e.attempts<3 then
    update proguard_private.mary_pix_events set status='queued',lease=null,lease_until=null
      where mode=p_mode and event_id=p_event;
    return true;
  elsif p_status='observed' then
    if e.kind<>'PAYMENT_CONFIRMED' or p_amount is not null or p_paid_on is not null then
      raise exception 'Invalid preliminary event' using errcode='23514';
    end if;
  elsif p_status='receipt_evidence' and e.kind='PAYMENT_RECEIVED' and p_amount=c.amount_minor
      and p_paid_on between (c.requested_at at time zone 'America/Fortaleza')::date
      and least(c.due_date,(clock_timestamp() at time zone 'America/Fortaleza')::date) then
    if c.status='pending' and proguard_private.mary_pix_current(c.id) then
      update proguard_private.mary_pix_charges set status='receipt_evidence',paid_on=p_paid_on where id=c.id;
    elsif c.status not in ('receipt_evidence','submitted','settled') or c.paid_on is distinct from p_paid_on then
      review:=true;
    end if;
  else
    review:=true;
  end if;
  if review then
    update proguard_private.mary_pix_charges set status='review_required' where id=c.id;
  end if;
  update proguard_private.mary_pix_events set status=case when review then 'review_required' else 'processed' end,
    processed_at=clock_timestamp(),lease=null,lease_until=null where mode=p_mode and event_id=p_event;
  return true;
end; $$;
revoke all on function proguard_private.mary_pix_enqueue_event(text,text,text,text),
  proguard_private.mary_pix_claim_event(text),proguard_private.mary_pix_finish_event(text,text,uuid,text,bigint,date)
  from public,anon,authenticated,service_role;

-- No independent transfer, refund, bank operation or booking confirmation.
create function proguard_private.mary_pix_submit(p_charge uuid) returns boolean
language plpgsql security definer set search_path='' as $$
declare c proguard_private.mary_pix_charges%rowtype;
begin
  select * into c from proguard_private.mary_pix_charges where id=p_charge for update;
  if not found or auth.uid() is null or not public.can_access_finance(c.department_id) or c.mode<>'live' then
    raise exception 'Finance access denied' using errcode='42501';
  end if;
  if c.status='submitted' and c.submitted_by=auth.uid() then return true; end if;
  if c.status<>'receipt_evidence' or not proguard_private.mary_pix_current(c.id)
      or proguard_private.mary_finance_clearance(c.customer_id,c.department_id)<>'due' then
    raise exception 'Evidence unavailable' using errcode='23514';
  end if;
  update proguard_private.mary_pix_charges set status='submitted',submitted_by=auth.uid(),submitted_at=clock_timestamp()
    where id=c.id;
  return true;
end; $$;

create function proguard_private.mary_pix_reconcile(p_charge uuid,p_approve boolean,p_note text)
returns boolean language plpgsql security definer set search_path='' as $$
declare c proguard_private.mary_pix_charges%rowtype; l proguard_private.mary_pix_allocations%rowtype;
  request_id uuid;
begin
  select * into c from proguard_private.mary_pix_charges where id=p_charge for update;
  if not found or auth.uid() is null or not public.can_access_finance(c.department_id)
    or c.mode<>'live' or c.submitted_by=auth.uid() then
    raise exception 'Independent reconciliation required' using errcode='42501';
  end if;
  if p_approve is null or p_note is null or char_length(trim(p_note)) not between 3 and 500 then
    raise exception 'Invalid reconciliation' using errcode='22023';
  end if;
  if c.status='settled' then
    return p_approve and c.reviewed_by=auth.uid() and c.review_note=trim(p_note);
  end if;
  if c.status<>'submitted' then raise exception 'Reconciliation unavailable' using errcode='23514'; end if;
  if not p_approve then
    update proguard_private.mary_pix_charges set status='review_required',reviewed_by=auth.uid(),
      reviewed_at=clock_timestamp(),review_note=trim(p_note) where id=c.id;
    return true;
  end if;
  perform 1 from public.finance_obligations o join proguard_private.mary_pix_allocations a on a.obligation_id=o.id
    where a.charge_id=c.id order by o.id for update of o;
  if not proguard_private.mary_pix_current(c.id) or proguard_private.mary_finance_clearance(c.customer_id,c.department_id)<>'due'
    or not exists(select 1 from proguard_private.mary_pix_events e where e.mode=c.mode
      and e.provider_payment_id=c.provider_payment_id and e.kind='PAYMENT_RECEIVED' and e.status='processed') then
    raise exception 'Reconciliation changed' using errcode='23514';
  end if;
  update proguard_private.mary_pix_charges set status='reconciling' where id=c.id;
  -- Lines remain exclusively reserved through the whole transaction. Record
  -- both real actors, then let the original review operation verify each line.
  for l in select * from proguard_private.mary_pix_allocations where charge_id=c.id order by obligation_id for update loop
    insert into public.finance_settlement_requests(obligation_id,department_id,amount_minor,settlement_date,method,
      evidence_reference,request_key,created_by,created_at)
      values(l.obligation_id,c.department_id,l.amount_minor,c.paid_on,'pix','asaas:'||c.id::text,
        gen_random_uuid(),c.submitted_by,c.submitted_at) returning id into request_id;
    perform proguard_private.review_settlement(request_id,'verified',p_note);
    update proguard_private.mary_pix_allocations set settlement_id=request_id
      where charge_id=c.id and obligation_id=l.obligation_id;
  end loop;
  update proguard_private.mary_pix_charges set status='settled',reviewed_by=auth.uid(),
    reviewed_at=clock_timestamp(),review_note=trim(p_note) where id=c.id;
  insert into proguard_private.outbox(event_key,aggregate_id,event_type,payload)
    values(c.id::text||':pix_settled',c.id,'finance.pix_settled',
      jsonb_build_object('charge_id',c.id,'customer_id',c.customer_id,'department_id',c.department_id));
  return true;
end; $$;
create function public.mary_pix_submit(p_charge uuid) returns boolean
language sql security invoker set search_path='' as $$select proguard_private.mary_pix_submit(p_charge);$$;
create function public.mary_pix_reconcile(p_charge uuid,p_approve boolean,p_note text) returns boolean
language sql security invoker set search_path='' as $$select proguard_private.mary_pix_reconcile(p_charge,p_approve,p_note);$$;
revoke all on function proguard_private.mary_pix_submit(uuid),public.mary_pix_submit(uuid),
  proguard_private.mary_pix_reconcile(uuid,boolean,text),public.mary_pix_reconcile(uuid,boolean,text)
  from public,anon,authenticated,service_role;
grant execute on function proguard_private.mary_pix_submit(uuid),public.mary_pix_submit(uuid),
  proguard_private.mary_pix_reconcile(uuid,boolean,text),public.mary_pix_reconcile(uuid,boolean,text) to authenticated;

create function proguard_private.mary_pix_receipt(p_thread uuid,p_charge uuid) returns jsonb
language plpgsql stable security invoker set search_path='' as $$
declare customer uuid:=proguard_private.mary_finance_identity(p_thread,'live'); c proguard_private.mary_pix_charges%rowtype;
begin
  select * into c from proguard_private.mary_pix_charges where id=p_charge and customer_id=customer
    and mode='live' and status='settled';
  if not found or exists(select 1 from proguard_private.mary_pix_events e where e.mode=c.mode
      and e.provider_payment_id=c.provider_payment_id and e.status<>'processed' and e.kind<>'PAYMENT_CONFIRMED')
      or c.amount_minor<>(select coalesce(sum(cm.amount_minor),0) from proguard_private.mary_pix_allocations l
        join public.finance_cash_movements cm on cm.settlement_id=l.settlement_id and cm.obligation_id=l.obligation_id
          and cm.department_id=c.department_id and cm.amount_minor=l.amount_minor and cm.direction='receivable'
        where l.charge_id=c.id) then
    raise exception 'Receipt unavailable' using errcode='42501';
  end if;
  return jsonb_build_object('reference',c.id,'amount_minor',c.amount_minor,'currency','BRL','paid_on',c.paid_on);
end; $$;
revoke all on function proguard_private.mary_pix_receipt(uuid,uuid) from public,anon,authenticated,service_role;

-- Staff console. Only departments with finance access are visible. Customer
-- names stay under the original CRM policy. No raw provider or login data.
create function proguard_private.mary_pix_workspace(p_customer uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare d uuid; a proguard_private.mary_pix_accounts%rowtype; snapshot jsonb;
begin
  if auth.uid() is null or not exists(select 1 from public.departments dep where public.can_access_finance(dep.id)) then
    raise exception 'Finance access denied' using errcode='42501';
  end if;
  if p_customer is not null then
    d:=proguard_private.mary_finance_department(p_customer);
    a:=proguard_private.mary_pix_account(p_customer,d);
    snapshot:=proguard_private.mary_finance_account(p_customer);
  end if;
  return jsonb_build_object(
    'customer_id',p_customer,'name',(select name from public.customers where id=p_customer and public.can_access_crm(d)),
    'mode',a.mode,'account',snapshot,
    'today',(clock_timestamp() at time zone 'America/Fortaleza')::date,
    'unassigned',(select coalesce(jsonb_agg(to_jsonb(q)),'[]') from (
      select o.id,o.description,o.amount_minor from public.finance_obligations o
      where o.department_id=d and o.direction='receivable'
        and not exists(select 1 from proguard_private.mary_receivable_links x where x.obligation_id=o.id
          and x.status in ('approved','pending'))
        and not exists(select 1 from proguard_private.nautical_finance_links x where x.obligation_id=o.id)
        and not exists(select 1 from proguard_private.booking_payment_terms x where x.draft_id=o.draft_id)
        and not exists(select 1 from proguard_private.mary_onsite_terms x where x.draft_id=o.draft_id)
      order by o.created_at,o.id limit 100) q),
    'assignments',(select coalesce(jsonb_agg(to_jsonb(q)),'[]') from (
      select l.id,l.customer_id,l.evidence_ref,l.proposed_by=auth.uid() own_request,o.description,o.amount_minor
      from proguard_private.mary_receivable_links l join public.finance_obligations o on o.id=l.obligation_id
      where (p_customer is null or l.customer_id=p_customer) and l.status='pending' and public.can_access_finance(l.department_id)
      order by l.proposed_at,l.id limit 100) q),
    'charges',(select coalesce(jsonb_agg(to_jsonb(q)),'[]') from (
      select c.id,c.customer_id,c.status,c.requested_by=auth.uid() own_request,c.submitted_by=auth.uid() own_submission,
        c.mode,c.amount_minor,c.due_date,c.paid_on,c.single_obligation,
        case when c.status in ('draft','receipt_evidence','submitted') then proguard_private.mary_pix_current(c.id)
          and proguard_private.mary_finance_clearance(c.customer_id,c.department_id)='due' else false end eligible,
        (select jsonb_agg(jsonb_build_object('description',o.description,'amount_minor',l.amount_minor)
            order by l.obligation_id) from proguard_private.mary_pix_allocations l
          join public.finance_obligations o on o.id=l.obligation_id where l.charge_id=c.id) lines
      from proguard_private.mary_pix_charges c where (p_customer is null or c.customer_id=p_customer)
        and public.can_access_finance(c.department_id)
      order by (c.status in ('draft','receipt_evidence','submitted','uncertain','review_required')) desc,c.requested_at desc,c.id
      limit 100) q));
end; $$;
create function public.mary_pix_workspace(p_customer uuid default null) returns jsonb
language sql stable security invoker set search_path='' as $$select proguard_private.mary_pix_workspace(p_customer);$$;
revoke all on function proguard_private.mary_pix_workspace(uuid),public.mary_pix_workspace(uuid) from public,anon,authenticated,service_role;
grant execute on function proguard_private.mary_pix_workspace(uuid),public.mary_pix_workspace(uuid) to authenticated;
commit;
