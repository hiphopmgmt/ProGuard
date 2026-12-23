-- Isolated evidence only. No cash, checkout, outbox or booking transition.
create table proguard_private.asaas_sandbox_events(
 event_id text primary key check(event_id ~ '^evt_[A-Za-z0-9_-]{1,180}$'),
 payment_id text not null check(payment_id ~ '^pay_[A-Za-z0-9_-]{1,100}$'),
 obligation_id uuid not null references public.finance_obligations(id),
 event_kind text not null check(event_kind in ('PAYMENT_CONFIRMED','PAYMENT_RECEIVED','PAYMENT_REFUNDED',
  'PAYMENT_PARTIALLY_REFUNDED','PAYMENT_CHARGEBACK_REQUESTED','PAYMENT_DELETED','PAYMENT_RECEIVED_IN_CASH_UNDONE')),
 provider_status text not null check(provider_status ~ '^[A-Z_]{2,60}$'),
 amount_minor bigint not null check(amount_minor between 1 and 1000000000000),
 finding text not null check(finding in ('reversal_review','amount_mismatch','matched_for_review','status_review')),
 observed_at timestamptz not null default clock_timestamp()
);
alter table proguard_private.asaas_sandbox_events enable row level security;
revoke all on proguard_private.asaas_sandbox_events from public,anon,authenticated,service_role;
grant select on proguard_private.asaas_sandbox_events to authenticated;
create policy sandbox_finance_read on proguard_private.asaas_sandbox_events for select to authenticated
 using(exists(select from public.finance_obligations o where o.id=obligation_id and public.can_access_finance(o.department_id)));

create function proguard_private.record_asaas_sandbox_evidence(p_event text,p_kind text,p_payment text,p_obligation uuid,p_amount bigint,p_status text)
returns boolean language plpgsql security definer set search_path='' as $$
declare expected bigint; result text;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Worker only' using errcode='42501'; end if;
 select amount_minor into expected from public.finance_obligations
  where id=p_obligation and direction='receivable' and currency='BRL';
 if not found then raise exception 'Unknown receivable' using errcode='23514'; end if;
 result:=case
  when p_kind not in ('PAYMENT_RECEIVED','PAYMENT_CONFIRMED') or p_status ~ '(REFUND|CHARGEBACK|DELETED)' then 'reversal_review'
  when p_amount<>expected then 'amount_mismatch'
  when p_status='RECEIVED' then 'matched_for_review'
  else 'status_review' end;
 insert into proguard_private.asaas_sandbox_events(event_id,payment_id,obligation_id,event_kind,provider_status,amount_minor,finding)
  values(p_event,p_payment,p_obligation,p_kind,p_status,p_amount,result) on conflict(event_id) do nothing;
 if not found then
  -- A later GET can observe a different current status for the same notification.
  if not exists(select from proguard_private.asaas_sandbox_events where event_id=p_event and
     (payment_id,obligation_id,event_kind,amount_minor)=(p_payment,p_obligation,p_kind,p_amount))
   then raise exception 'Conflicting notification' using errcode='23505'; end if;
 end if;
 return true;
end $$;
create function public.record_asaas_sandbox_evidence(p_event text,p_kind text,p_payment text,p_obligation uuid,p_amount bigint,p_status text)
returns boolean language sql security invoker set search_path='' as $$
 select proguard_private.record_asaas_sandbox_evidence(p_event,p_kind,p_payment,p_obligation,p_amount,p_status)
$$;
revoke all on function public.record_asaas_sandbox_evidence(text,text,text,uuid,bigint,text),
 proguard_private.record_asaas_sandbox_evidence(text,text,text,uuid,bigint,text) from public,anon,authenticated;
grant execute on function public.record_asaas_sandbox_evidence(text,text,text,uuid,bigint,text),
 proguard_private.record_asaas_sandbox_evidence(text,text,text,uuid,bigint,text) to service_role;
