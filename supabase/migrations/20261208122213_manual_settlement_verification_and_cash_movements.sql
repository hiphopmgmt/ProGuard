
-- Manual verification workflow; never executes a bank transfer. Evidence references are not proof until reviewed.
create table public.finance_settlement_requests(
 id uuid primary key default gen_random_uuid(),
 obligation_id uuid not null references public.finance_obligations(id),
 department_id uuid not null references public.departments(id),
 amount_minor bigint not null check(amount_minor between 1 and 1000000000000),
 settlement_date date not null,
 method text not null check(method in ('pix','card','cash','bank_transfer','voucher','wallet','other')),
 evidence_reference text not null check(char_length(trim(evidence_reference)) between 2 and 500),
 request_key uuid not null,
 status text not null default 'pending' check(status in ('pending','verified','rejected')),
 created_by uuid not null, created_at timestamptz not null default now(),
 reviewed_by uuid, reviewed_at timestamptz, review_reason text check(char_length(review_reason)<=1000),
 unique(created_by,request_key),
 check(status='pending' or (reviewed_by is not null and reviewed_by<>created_by and reviewed_at is not null))
);
create index settlement_requests_obligation_idx on public.finance_settlement_requests(obligation_id);
create index settlement_requests_department_idx on public.finance_settlement_requests(department_id,status);
alter table public.finance_settlement_requests enable row level security;
revoke all on public.finance_settlement_requests from public,anon,authenticated;
grant select on public.finance_settlement_requests to authenticated;
create policy settlement_requests_read on public.finance_settlement_requests for select to authenticated using(public.can_access_finance(department_id));
create trigger settlement_request_audit after insert or update on public.finance_settlement_requests for each row execute function proguard_private.erp_record_audit();
create table public.finance_cash_movements(
 id uuid primary key default gen_random_uuid(),
 settlement_id uuid not null unique references public.finance_settlement_requests(id),
 obligation_id uuid not null references public.finance_obligations(id),
 department_id uuid not null references public.departments(id),
 direction text not null check(direction in ('payable','receivable')),
 amount_minor bigint not null check(amount_minor between 1 and 1000000000000),
 currency text not null check(currency='BRL'),
 settlement_date date not null,
 verified_by uuid not null,
 created_at timestamptz not null default now()
);
create index cash_movements_obligation_idx on public.finance_cash_movements(obligation_id);
create index cash_movements_dept_date_idx on public.finance_cash_movements(department_id,settlement_date);
alter table public.finance_cash_movements enable row level security;
revoke all on public.finance_cash_movements from public,anon,authenticated;
grant select on public.finance_cash_movements to authenticated;
create policy cash_movements_read on public.finance_cash_movements for select to authenticated using(public.can_access_finance(department_id));
create trigger cash_movements_audit after insert on public.finance_cash_movements for each row execute function proguard_private.erp_record_audit();
create function proguard_private.submit_settlement(p_obligation uuid,p_amount bigint,p_date date,p_method text,p_evidence text,p_key uuid) returns uuid
language plpgsql security definer set search_path='' as $$
declare o public.finance_obligations%rowtype; r public.finance_settlement_requests%rowtype; a uuid:=auth.uid(); settled numeric;
begin
 if a is null or p_amount is null or p_amount<1 or p_amount>1000000000000 or p_date is null or p_date>(now() at time zone 'America/Fortaleza')::date or p_method not in ('pix','card','cash','bank_transfer','voucher','wallet','other') or p_evidence is null or char_length(trim(p_evidence)) not between 2 and 500 or p_key is null then raise exception 'Invalid settlement input' using errcode='22023';end if;
 select * into o from public.finance_obligations where id=p_obligation for update;
 if not found or not public.can_access_finance(o.department_id) then raise exception 'Finance access denied' using errcode='42501';end if;
 select * into r from public.finance_settlement_requests where created_by=a and request_key=p_key;
 if found then
  if r.obligation_id<>o.id or r.amount_minor<>p_amount or r.settlement_date<>p_date or r.method<>p_method or r.evidence_reference<>trim(p_evidence) then raise exception 'Idempotency conflict' using errcode='23505';end if;
  return r.id;
 end if;
 select coalesce(sum(amount_minor),0) into settled from public.finance_cash_movements where obligation_id=o.id;
 if settled+p_amount>o.amount_minor then raise exception 'Amount exceeds unverified balance' using errcode='23514';end if;
 insert into public.finance_settlement_requests(obligation_id,department_id,amount_minor,settlement_date,method,evidence_reference,request_key,created_by)
 values(o.id,o.department_id,p_amount,p_date,p_method,trim(p_evidence),p_key,a) returning * into r;
 return r.id;
end; $$;
revoke all on function proguard_private.submit_settlement(uuid,bigint,date,text,text,uuid) from public,anon,authenticated;
grant execute on function proguard_private.submit_settlement(uuid,bigint,date,text,text,uuid) to authenticated;
create function public.submit_settlement(p_obligation uuid,p_amount bigint,p_date date,p_method text,p_evidence text,p_key uuid) returns uuid language sql security invoker set search_path='' as $$ select proguard_private.submit_settlement(p_obligation,p_amount,p_date,p_method,p_evidence,p_key); $$;
revoke all on function public.submit_settlement(uuid,bigint,date,text,text,uuid) from public,anon,authenticated;
grant execute on function public.submit_settlement(uuid,bigint,date,text,text,uuid) to authenticated;
create function proguard_private.review_settlement(p_id uuid,p_decision text,p_reason text) returns jsonb language plpgsql security definer set search_path='' as $$
declare r public.finance_settlement_requests%rowtype; o public.finance_obligations%rowtype; c public.finance_cash_movements%rowtype; a uuid:=auth.uid(); settled numeric;
begin
 if a is null or p_decision not in ('verified','rejected') or p_reason is null or char_length(trim(p_reason)) not between 2 and 1000 then raise exception 'Invalid review' using errcode='22023';end if;
 select * into r from public.finance_settlement_requests where id=p_id for update;
 if not found or r.created_by=a or not public.can_access_finance(r.department_id) then raise exception 'Independent finance review required' using errcode='42501';end if;
 select * into o from public.finance_obligations where id=r.obligation_id for update;
 if r.status<>'pending' then
  if r.status<>p_decision or r.reviewed_by<>a then raise exception 'Review conflict' using errcode='23505';end if;
  select * into c from public.finance_cash_movements where settlement_id=r.id;
  return jsonb_build_object('id',r.id,'status',r.status,'movement_id',c.id);
 end if;
 if p_decision='verified' then
  select coalesce(sum(amount_minor),0) into settled from public.finance_cash_movements where obligation_id=o.id;
  if settled+r.amount_minor>o.amount_minor then raise exception 'Settlement exceeds obligation' using errcode='23514';end if;
  insert into public.finance_cash_movements(settlement_id,obligation_id,department_id,direction,amount_minor,currency,settlement_date,verified_by)
  values(r.id,o.id,o.department_id,o.direction,r.amount_minor,o.currency,r.settlement_date,a) returning * into c;
  insert into proguard_private.outbox(event_key,aggregate_id,event_type,payload) values(c.id::text||':verified',c.id,'finance.manual_settlement_verified',jsonb_build_object('movement_id',c.id,'obligation_id',o.id));
 end if;
 update public.finance_settlement_requests set status=p_decision,reviewed_by=a,reviewed_at=now(),review_reason=trim(p_reason) where id=r.id;
 return jsonb_build_object('id',r.id,'status',p_decision,'movement_id',c.id);
end; $$;
revoke all on function proguard_private.review_settlement(uuid,text,text) from public,anon,authenticated;
grant execute on function proguard_private.review_settlement(uuid,text,text) to authenticated;
create function public.review_settlement(p_id uuid,p_decision text,p_reason text) returns jsonb language sql security invoker set search_path='' as $$ select proguard_private.review_settlement(p_id,p_decision,p_reason); $$;
revoke all on function public.review_settlement(uuid,text,text) from public,anon,authenticated;
grant execute on function public.review_settlement(uuid,text,text) to authenticated;
create function public.mary_verified_cash_summary(p_from date,p_to date) returns table(direction text,currency text,movement_count bigint,total_minor text)
language sql stable security invoker set search_path='' as $$
 select c.direction,c.currency,count(*),sum(c.amount_minor)::text from public.finance_cash_movements c where p_to>p_from and p_to-p_from<=366 and c.settlement_date>=p_from and c.settlement_date<p_to group by c.direction,c.currency;
$$;
revoke all on function public.mary_verified_cash_summary(date,date) from public,anon,authenticated;
grant execute on function public.mary_verified_cash_summary(date,date) to authenticated;
create function public.finance_obligation_balances() returns table(id uuid,department_id uuid,direction text,description text,amount_minor bigint,settled_minor text,remaining_minor text,due_date date)
language sql stable security invoker set search_path='' as $$
 select o.id,o.department_id,o.direction,o.description,o.amount_minor,coalesce(sum(c.amount_minor),0)::text,(o.amount_minor-coalesce(sum(c.amount_minor),0))::text,o.due_date from public.finance_obligations o left join public.finance_cash_movements c on c.obligation_id=o.id group by o.id order by o.due_date nulls last,o.id limit 500;
$$;
revoke all on function public.finance_obligation_balances() from public,anon,authenticated;
grant execute on function public.finance_obligation_balances() to authenticated;
