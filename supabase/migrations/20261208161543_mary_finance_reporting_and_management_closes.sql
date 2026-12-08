create function proguard_private.finance_report(p_dept uuid,p_from date,p_to date) returns jsonb language plpgsql stable security definer set search_path='' as $$ declare today date:=(now() at time zone 'America/Fortaleza')::date; result jsonb;
begin
 if auth.uid() is null or not exists(select 1 from public.departments d where public.can_access_finance(d.id) and (p_dept is null or d.id=p_dept)) then raise exception 'Finance access denied' using errcode='42501';end if;
 if p_from is null or p_to is null or p_to<=p_from or p_to-p_from>366 or p_to>today+1 then raise exception 'Invalid reporting interval' using errcode='22023';end if;
 with scope as (select id,name from public.departments where public.can_access_finance(id) and (p_dept is null or id=p_dept)),
 cash as (select c.* from public.finance_cash_movements c join scope s on s.id=c.department_id where c.settlement_date>=p_from and c.settlement_date<p_to),
 prior_cash as (select c.* from public.finance_cash_movements c join scope s on s.id=c.department_id where c.settlement_date>=p_from-(p_to-p_from) and c.settlement_date<p_from),
 balances as (select o.id,o.direction,o.due_date,o.amount_minor-coalesce(sum(c.amount_minor),0) remaining from public.finance_obligations o join scope s on s.id=o.department_id left join public.finance_cash_movements c on c.obligation_id=o.id and c.department_id=o.department_id and c.direction=o.direction group by o.id),
 totals as (select coalesce(sum(amount_minor) filter(where direction='receivable'),0) incoming,coalesce(sum(amount_minor) filter(where direction='payable'),0) outgoing,count(*) movement_count from cash),
 previous as (select coalesce(sum(amount_minor) filter(where direction='receivable'),0) incoming,coalesce(sum(amount_minor) filter(where direction='payable'),0) outgoing,count(*) movement_count from prior_cash),
 pending as (select count(*) n from public.finance_settlement_requests r join scope s on s.id=r.department_id where r.status='pending'),
 drafts as (select count(*) n from public.finance_drafts f join scope s on s.id=f.department_id where f.status in ('draft','review_required')),
 duplicates as (select count(*) n from (select r.department_id,lower(trim(r.evidence_reference)) from public.finance_settlement_requests r join scope s on s.id=r.department_id where r.status in ('pending','verified') group by r.department_id,lower(trim(r.evidence_reference)) having count(*)>1)x),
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
revoke all on function proguard_private.finance_report(uuid,date,date) from public,anon,authenticated,service_role;
grant execute on function proguard_private.finance_report(uuid,date,date) to authenticated;
create function public.finance_report(p_dept uuid,p_from date,p_to date) returns jsonb language sql stable security invoker set search_path='' as $$ select proguard_private.finance_report(p_dept,p_from,p_to); $$;
revoke all on function public.finance_report(uuid,date,date) from public,anon,authenticated,service_role;
grant execute on function public.finance_report(uuid,date,date) to authenticated;

create table proguard_private.finance_closes(
 id uuid primary key default gen_random_uuid(),department_id uuid not null references public.departments(id),
 period_from date not null,period_to date not null,version integer not null check(version>0),
 snapshot jsonb not null,fingerprint text not null check(fingerprint ~ '^[a-f0-9]{64}$'),
 status text not null default 'pending' check(status in ('pending','approved','rejected')),
 note text not null check(char_length(trim(note)) between 3 and 500),created_by uuid not null,created_at timestamptz not null default clock_timestamp(),
 reviewed_by uuid,reviewed_at timestamptz,review_note text,
 unique(department_id,period_from,period_to,version),check(period_to>period_from and period_to-period_from<=366),
 check(status='pending' or (reviewed_by is not null and reviewed_by<>created_by and reviewed_at is not null))
);
create unique index finance_close_pending on proguard_private.finance_closes(department_id,period_from,period_to) where status='pending';
alter table proguard_private.finance_closes enable row level security;
revoke all on proguard_private.finance_closes from public,anon,authenticated,service_role;
create function proguard_private.finance_close_data(p_dept uuid,p_from date,p_to date) returns jsonb language sql stable security invoker set search_path='' as $$
 select jsonb_build_object('incoming_minor',coalesce(sum(amount_minor) filter(where direction='receivable'),0)::text,'outgoing_minor',coalesce(sum(amount_minor) filter(where direction='payable'),0)::text,'net_minor',(coalesce(sum(amount_minor) filter(where direction='receivable'),0)-coalesce(sum(amount_minor) filter(where direction='payable'),0))::text,'count',count(*),'fingerprint',encode(sha256(convert_to(coalesce(string_agg(id::text||':'||direction||':'||amount_minor::text||':'||settlement_date::text,'|' order by id),''),'UTF8')),'hex'))
 from public.finance_cash_movements where department_id=p_dept and settlement_date>=p_from and settlement_date<p_to;
$$;
revoke all on function proguard_private.finance_close_data(uuid,date,date) from public,anon,authenticated,service_role;
create function proguard_private.create_finance_close(p_dept uuid,p_from date,p_to date,p_note text) returns uuid language plpgsql security definer set search_path='' as $$ declare v jsonb;n integer;i uuid;existing proguard_private.finance_closes%rowtype;
begin
 if auth.uid() is null or p_dept is null or not public.can_access_finance(p_dept) then raise exception 'Finance access denied' using errcode='42501';end if;
 if p_from is null or p_to is null or p_to<=p_from or p_to-p_from>366 or p_to>(now() at time zone 'America/Fortaleza')::date or p_note is null or char_length(trim(p_note)) not between 3 and 500 then raise exception 'Close requires completed period and note' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended(p_dept::text||':'||p_from::text||':'||p_to::text,0));
 v:=proguard_private.finance_close_data(p_dept,p_from,p_to);
 select * into existing from proguard_private.finance_closes where department_id=p_dept and period_from=p_from and period_to=p_to order by version desc limit 1;
 if found and existing.status='pending' then
 if existing.created_by=auth.uid() and existing.fingerprint=v->>'fingerprint' and existing.note=trim(p_note) then return existing.id;end if;
 raise exception 'Pending close requires review' using errcode='23514';end if;
 if existing.status='approved' and existing.fingerprint=v->>'fingerprint' then return existing.id;end if;
 n:=coalesce(existing.version,0)+1;
 insert into proguard_private.finance_closes(department_id,period_from,period_to,version,snapshot,fingerprint,note,created_by) values(p_dept,p_from,p_to,n,v,v->>'fingerprint',trim(p_note),auth.uid()) returning id into i;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),i,'finance_close','created');
 return i;
end; $$;
revoke all on function proguard_private.create_finance_close(uuid,date,date,text) from public,anon,authenticated,service_role;
grant execute on function proguard_private.create_finance_close(uuid,date,date,text) to authenticated;
create function public.create_finance_close(p_dept uuid,p_from date,p_to date,p_note text) returns uuid language sql security invoker set search_path='' as $$ select proguard_private.create_finance_close(p_dept,p_from,p_to,p_note); $$;
revoke all on function public.create_finance_close(uuid,date,date,text) from public,anon,authenticated,service_role;
grant execute on function public.create_finance_close(uuid,date,date,text) to authenticated;
create function proguard_private.review_finance_close(p_id uuid,p_decision text,p_note text) returns boolean language plpgsql security definer set search_path='' as $$ declare c proguard_private.finance_closes%rowtype;v jsonb;
begin
 select * into c from proguard_private.finance_closes where id=p_id for update;
 if auth.uid() is null or not found or not public.can_access_finance(c.department_id) or c.created_by=auth.uid() then raise exception 'Independent financial review required' using errcode='42501';end if;
 if p_decision is null or p_decision not in ('approved','rejected') or p_note is null or char_length(trim(p_note)) not between 3 and 500 then raise exception 'Invalid review' using errcode='22023';end if;
 if c.status<>'pending' then return c.status=p_decision and c.reviewed_by=auth.uid();end if;
 v:=proguard_private.finance_close_data(c.department_id,c.period_from,c.period_to);
 if p_decision='approved' and c.fingerprint is distinct from v->>'fingerprint' then raise exception 'Snapshot changed, reject and create new version' using errcode='23514';end if;
 update proguard_private.finance_closes set status=p_decision,reviewed_by=auth.uid(),reviewed_at=clock_timestamp(),review_note=trim(p_note) where id=c.id;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),c.id,'finance_close',p_decision);
 return true;
end; $$;
revoke all on function proguard_private.review_finance_close(uuid,text,text) from public,anon,authenticated,service_role;
grant execute on function proguard_private.review_finance_close(uuid,text,text) to authenticated;
create function public.review_finance_close(p_id uuid,p_decision text,p_note text) returns boolean language sql security invoker set search_path='' as $$ select proguard_private.review_finance_close(p_id,p_decision,p_note); $$;
revoke all on function public.review_finance_close(uuid,text,text) from public,anon,authenticated,service_role;
grant execute on function public.review_finance_close(uuid,text,text) to authenticated;
create function proguard_private.finance_closes_read(p_dept uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$ begin
 if auth.uid() is null or not exists(select 1 from public.departments d where public.can_access_finance(d.id) and (p_dept is null or d.id=p_dept)) then raise exception 'Finance access denied' using errcode='42501';end if;
 return (select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc),'[]'::jsonb) from (
 select c.id,c.department_id,d.name department_name,c.period_from,c.period_to,c.version,c.snapshot,c.status,c.note,c.created_at,c.reviewed_at,c.review_note,c.created_by=auth.uid() own_request,
 c.fingerprint is distinct from (proguard_private.finance_close_data(c.department_id,c.period_from,c.period_to)->>'fingerprint') stale
 from proguard_private.finance_closes c join public.departments d on d.id=c.department_id where public.can_access_finance(c.department_id) and (p_dept is null or c.department_id=p_dept) order by c.created_at desc,c.id limit 50)x);
end; $$;
revoke all on function proguard_private.finance_closes_read(uuid) from public,anon,authenticated,service_role;
grant execute on function proguard_private.finance_closes_read(uuid) to authenticated;
create function public.finance_closes_read(p_dept uuid) returns jsonb language sql stable security invoker set search_path='' as $$ select proguard_private.finance_closes_read(p_dept); $$;
revoke all on function public.finance_closes_read(uuid) from public,anon,authenticated,service_role;
grant execute on function public.finance_closes_read(uuid) to authenticated;
