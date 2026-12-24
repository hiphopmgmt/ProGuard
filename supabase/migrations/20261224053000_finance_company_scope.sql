-- Company books for the financial dashboard. Existing records stay on ProGuard.
create table public.finance_companies(
 id uuid primary key,
 slug text not null unique check(slug ~ '^[a-z0-9]+(?:-[a-z0-9]+)*$'),
 name text not null unique check(char_length(trim(name)) between 1 and 80),
 sort_order smallint not null unique,
 is_default boolean not null default false
);
create unique index finance_companies_default_idx on public.finance_companies(is_default) where is_default;
insert into public.finance_companies(id,slug,name,sort_order,is_default) values
 ('7c0a1e10-0001-4000-8000-000000000001','proguard','ProGuard',1,true),
 ('7c0a1e10-0001-4000-8000-000000000002','compra-e-venda','Compra e Venda',2,false),
 ('7c0a1e10-0001-4000-8000-000000000003','porto-do-bonfim','Porto do Bonfim',3,false),
 ('7c0a1e10-0001-4000-8000-000000000004','proboats','ProBoats',4,false),
 ('7c0a1e10-0001-4000-8000-000000000005','pousada','Pousada',5,false);
alter table public.finance_companies enable row level security;
revoke all on public.finance_companies from public,anon,authenticated;
grant select on public.finance_companies to authenticated;
create policy finance_companies_read on public.finance_companies for select to authenticated
 using(exists(select 1 from public.departments d where public.can_access_finance(d.id)));

alter table public.finance_drafts add column company_id uuid references public.finance_companies(id);
alter table public.finance_obligations add column company_id uuid references public.finance_companies(id);
alter table public.finance_settlement_requests add column company_id uuid references public.finance_companies(id);
alter table public.finance_cash_movements add column company_id uuid references public.finance_companies(id);
update public.finance_drafts set company_id='7c0a1e10-0001-4000-8000-000000000001' where company_id is null;
update public.finance_obligations o set company_id=d.company_id from public.finance_drafts d where d.id=o.draft_id and o.company_id is null;
update public.finance_settlement_requests r set company_id=o.company_id from public.finance_obligations o where o.id=r.obligation_id and r.company_id is null;
update public.finance_cash_movements m set company_id=o.company_id from public.finance_obligations o where o.id=m.obligation_id and m.company_id is null;
alter table public.finance_drafts alter column company_id set default '7c0a1e10-0001-4000-8000-000000000001', alter column company_id set not null;
alter table public.finance_obligations alter column company_id set default '7c0a1e10-0001-4000-8000-000000000001', alter column company_id set not null;
alter table public.finance_settlement_requests alter column company_id set default '7c0a1e10-0001-4000-8000-000000000001', alter column company_id set not null;
alter table public.finance_cash_movements alter column company_id set default '7c0a1e10-0001-4000-8000-000000000001', alter column company_id set not null;
create index finance_drafts_company_idx on public.finance_drafts(company_id,created_at desc);
create index finance_obligations_company_idx on public.finance_obligations(company_id,due_date);
create index settlement_requests_company_idx on public.finance_settlement_requests(company_id,status);
create index cash_movements_company_idx on public.finance_cash_movements(company_id,settlement_date);
grant insert(company_id) on public.finance_drafts to authenticated;

create function proguard_private.finance_assign_company() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if tg_table_name='finance_obligations' then
  select d.company_id into new.company_id from public.finance_drafts d where d.id=new.draft_id;
 elsif tg_table_name='finance_settlement_requests' then
  select o.company_id into new.company_id from public.finance_obligations o where o.id=new.obligation_id;
 elsif tg_table_name='finance_cash_movements' then
  select o.company_id into new.company_id from public.finance_obligations o where o.id=new.obligation_id;
 end if;
 if new.company_id is null then raise exception 'Finance company required' using errcode='23502'; end if;
 return new;
end; $$;
revoke all on function proguard_private.finance_assign_company() from public,anon,authenticated;
create trigger finance_obligations_company before insert on public.finance_obligations for each row execute function proguard_private.finance_assign_company();
create trigger finance_settlements_company before insert on public.finance_settlement_requests for each row execute function proguard_private.finance_assign_company();
create trigger finance_movements_company before insert on public.finance_cash_movements for each row execute function proguard_private.finance_assign_company();

drop function public.finance_report(uuid,date,date);
drop function proguard_private.finance_report(uuid,date,date);
create function proguard_private.finance_report(p_dept uuid,p_from date,p_to date,p_company uuid default null) returns jsonb language plpgsql stable security definer set search_path='' as $$ declare today date:=(now() at time zone 'America/Fortaleza')::date; result jsonb;
begin
 if auth.uid() is null or not exists(select 1 from public.departments d where public.can_access_finance(d.id) and (p_dept is null or d.id=p_dept)) then raise exception 'Finance access denied' using errcode='42501';end if;
 if p_from is null or p_to is null or p_to<=p_from or p_to-p_from>366 or p_to>today+1 then raise exception 'Invalid reporting interval' using errcode='22023';end if;
 if p_company is not null and not exists(select 1 from public.finance_companies c where c.id=p_company) then raise exception 'Unknown finance company' using errcode='22023';end if;
 with scope as (select id,name from public.departments where public.can_access_finance(id) and (p_dept is null or id=p_dept)),
 cash as (select c.* from public.finance_cash_movements c join scope s on s.id=c.department_id where c.settlement_date>=p_from and c.settlement_date<p_to and (p_company is null or c.company_id=p_company)),
 prior_cash as (select c.* from public.finance_cash_movements c join scope s on s.id=c.department_id where c.settlement_date>=p_from-(p_to-p_from) and c.settlement_date<p_from and (p_company is null or c.company_id=p_company)),
 balances as (select o.id,o.direction,o.due_date,o.amount_minor-coalesce(sum(c.amount_minor),0) remaining from public.finance_obligations o join scope s on s.id=o.department_id left join public.finance_cash_movements c on c.obligation_id=o.id and c.department_id=o.department_id and c.direction=o.direction where (p_company is null or o.company_id=p_company) group by o.id),
 totals as (select coalesce(sum(amount_minor) filter(where direction='receivable'),0) incoming,coalesce(sum(amount_minor) filter(where direction='payable'),0) outgoing,count(*) movement_count from cash),
 previous as (select coalesce(sum(amount_minor) filter(where direction='receivable'),0) incoming,coalesce(sum(amount_minor) filter(where direction='payable'),0) outgoing,count(*) movement_count from prior_cash),
 pending as (select count(*) n from public.finance_settlement_requests r join scope s on s.id=r.department_id where r.status='pending' and (p_company is null or r.company_id=p_company)),
 drafts as (select count(*) n from public.finance_drafts f join scope s on s.id=f.department_id where f.status in ('draft','review_required') and (p_company is null or f.company_id=p_company)),
 duplicates as (select count(*) n from (select r.department_id,lower(trim(r.evidence_reference)) from public.finance_settlement_requests r join scope s on s.id=r.department_id where r.status in ('pending','verified') and (p_company is null or r.company_id=p_company) group by r.department_id,lower(trim(r.evidence_reference)) having count(*)>1)x),
 due as (select coalesce(sum(remaining) filter(where direction='receivable' and remaining>0),0) receivable,coalesce(sum(remaining) filter(where direction='payable' and remaining>0),0) payable,coalesce(sum(remaining) filter(where direction='receivable' and remaining>0 and due_date<today),0) overdue_receivable,coalesce(sum(remaining) filter(where direction='payable' and remaining>0 and due_date<today),0) overdue_payable,coalesce(sum(remaining) filter(where direction='receivable' and remaining>0 and due_date>=today and due_date<today+7),0) next_receivable,coalesce(sum(remaining) filter(where direction='payable' and remaining>0 and due_date>=today and due_date<today+7),0) next_payable,count(*) filter(where remaining>0 and due_date is null) undated from balances)
 select jsonb_build_object('from',p_from,'to_exclusive',p_to,'as_of',today,'currency','BRL','basis','erp_verified_movements','departments',(select coalesce(jsonb_agg(jsonb_build_object('id',id,'name',name) order by name,id),'[]'::jsonb) from scope),
 'cash',jsonb_build_object('incoming_minor',t.incoming::text,'outgoing_minor',t.outgoing::text,'net_minor',(t.incoming-t.outgoing)::text,'count',t.movement_count),
 'previous',jsonb_build_object('incoming_minor',pr.incoming::text,'outgoing_minor',pr.outgoing::text,'count',pr.movement_count),
 'open',jsonb_build_object('receivable_minor',du.receivable::text,'payable_minor',du.payable::text,'overdue_receivable_minor',du.overdue_receivable::text,'overdue_payable_minor',du.overdue_payable::text,'next7_receivable_minor',du.next_receivable::text,'next7_payable_minor',du.next_payable::text,'undated_count',du.undated),
 'pending',jsonb_build_object('settlements',pe.n,'drafts',dr.n,'duplicate_evidence_groups',di.n),
 'daily',(select coalesce(jsonb_agg(jsonb_build_object('date',x.report_date,'incoming_minor',x.incoming::text,'outgoing_minor',x.outgoing::text) order by x.report_date),'[]'::jsonb) from (select settlement_date as report_date,coalesce(sum(amount_minor) filter(where direction='receivable'),0) incoming,coalesce(sum(amount_minor) filter(where direction='payable'),0) outgoing from cash group by settlement_date)x),
 'by_department',(select coalesce(jsonb_agg(jsonb_build_object('id',x.id,'name',x.name,'incoming_minor',x.incoming::text,'outgoing_minor',x.outgoing::text,'count',x.n) order by x.name,x.id),'[]'::jsonb) from (select s.id,s.name,coalesce(sum(c.amount_minor) filter(where c.direction='receivable'),0) incoming,coalesce(sum(c.amount_minor) filter(where c.direction='payable'),0) outgoing,count(c.id) n from scope s left join cash c on c.department_id=s.id group by s.id,s.name)x),
 'alerts',to_jsonb(array_remove(array[
 case when du.overdue_payable>0 then 'overdue_payable' end,
 case when du.overdue_receivable>0 then 'overdue_receivable' end,
 case when pe.n>0 then 'settlement_review' end,
 case when dr.n>0 then 'draft_review' end,
 case when du.undated>0 then 'undated_obligation' end,
 case when di.n>0 then 'duplicate_evidence' end,
 case when p_to<=today and pr.movement_count>0 and t.movement_count>0 and pr.outgoing>0 and t.outgoing*100>=pr.outgoing*150 then 'outflow_increase' end,
 case when p_to<=today and pr.movement_count>0 and t.movement_count>0 and pr.incoming>0 and t.incoming*100<=pr.incoming*50 then 'inflow_decline' end
 ],null)))
 into result from totals t cross join previous pr cross join due du cross join pending pe cross join drafts dr cross join duplicates di;
 return result;
end; $$;
revoke all on function proguard_private.finance_report(uuid,date,date,uuid) from public,anon,authenticated,service_role;
grant execute on function proguard_private.finance_report(uuid,date,date,uuid) to authenticated;
create function public.finance_report(p_dept uuid,p_from date,p_to date,p_company uuid default null) returns jsonb language sql stable security invoker set search_path='' as $$ select proguard_private.finance_report(p_dept,p_from,p_to,p_company); $$;
revoke all on function public.finance_report(uuid,date,date,uuid) from public,anon,authenticated,service_role;
grant execute on function public.finance_report(uuid,date,date,uuid) to authenticated;

drop function public.finance_obligation_balances();
create function public.finance_obligation_balances(p_company uuid default null) returns table(id uuid,department_id uuid,direction text,description text,amount_minor bigint,settled_minor text,remaining_minor text,due_date date,company_id uuid)
language sql stable security invoker set search_path='' as $$
 select o.id,o.department_id,o.direction,o.description,o.amount_minor,coalesce(sum(c.amount_minor),0)::text,(o.amount_minor-coalesce(sum(c.amount_minor),0))::text,o.due_date,o.company_id from public.finance_obligations o left join public.finance_cash_movements c on c.obligation_id=o.id where p_company is null or o.company_id=p_company group by o.id order by o.due_date nulls last,o.id limit 500;
$$;
revoke all on function public.finance_obligation_balances(uuid) from public,anon,authenticated;
grant execute on function public.finance_obligation_balances(uuid) to authenticated;
