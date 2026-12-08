
-- S48: management accrual classification, independent review, explicit scope and incomplete coverage.
-- No statutory accounting, no inferred categories, no cash mutation.
create table proguard_private.finance_classifications(
 id uuid primary key default gen_random_uuid(),obligation_id uuid not null references public.finance_obligations(id),
 department_id uuid not null references public.departments(id),version integer not null check(version>0),
 competence_on date not null,category text not null check(category in ('revenue','deduction','direct_cost','operating_expense','financial_income','financial_expense','income_tax','non_result')),
 evidence text not null check(char_length(trim(evidence)) between 3 and 500),
 status text not null default 'pending' check(status in ('pending','approved','rejected','superseded')),
 created_by uuid not null,created_at timestamptz not null default clock_timestamp(),reviewed_by uuid,reviewed_at timestamptz,review_note text,
 unique(obligation_id,version),check(status='pending' or (reviewed_by is not null and reviewed_by<>created_by and reviewed_at is not null))
);
create unique index classification_pending on proguard_private.finance_classifications(obligation_id) where status='pending';
create unique index classification_approved on proguard_private.finance_classifications(obligation_id) where status='approved';
create index classification_competence on proguard_private.finance_classifications(department_id,competence_on) where status='approved';
alter table proguard_private.finance_classifications enable row level security;
revoke all on proguard_private.finance_classifications from public,anon,authenticated,service_role;
create function proguard_private.request_finance_classification(p_obligation uuid,p_date date,p_category text,p_evidence text) returns uuid language plpgsql security definer set search_path='' as $$ 
declare o public.finance_obligations%rowtype;c proguard_private.finance_classifications%rowtype;n integer;i uuid;
begin
 select * into o from public.finance_obligations where id=p_obligation for update;
 if auth.uid() is null or not found or not public.can_access_finance(o.department_id) then raise exception 'Finance access denied' using errcode='42501';end if;
 if p_date is null or p_date<'2000-01-01'::date or p_date>(now() at time zone 'America/Fortaleza')::date or p_category is null or p_evidence is null or char_length(trim(p_evidence)) not between 3 and 500 then raise exception 'Invalid classification' using errcode='22023';end if;
 if not (p_category='non_result' or (o.direction='receivable' and p_category in ('revenue','financial_income')) or (o.direction='payable' and p_category in ('deduction','direct_cost','operating_expense','financial_expense','income_tax'))) then raise exception 'Category direction mismatch' using errcode='23514';end if;
 select * into c from proguard_private.finance_classifications where obligation_id=o.id and status='pending';
 if found then if (c.competence_on,c.category,c.evidence,c.created_by) is distinct from (p_date,p_category,trim(p_evidence),auth.uid()) then raise exception 'Pending classification conflict' using errcode='23505';end if;return c.id;end if;
 select * into c from proguard_private.finance_classifications where obligation_id=o.id and status='approved';
 if found and (c.competence_on,c.category,c.evidence)=(p_date,p_category,trim(p_evidence)) then return c.id;end if;
 select coalesce(max(version),0)+1 into n from proguard_private.finance_classifications where obligation_id=o.id;
 insert into proguard_private.finance_classifications(obligation_id,department_id,version,competence_on,category,evidence,created_by) values(o.id,o.department_id,n,p_date,p_category,trim(p_evidence),auth.uid()) returning id into i;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),i,'finance_classification','requested');return i;
end; $$;
revoke all on function proguard_private.request_finance_classification(uuid,date,text,text) from public,anon,authenticated,service_role;
grant execute on function proguard_private.request_finance_classification(uuid,date,text,text) to authenticated;
create function public.request_finance_classification(p_obligation uuid,p_date date,p_category text,p_evidence text) returns uuid language sql security invoker set search_path='' as $$ select proguard_private.request_finance_classification(p_obligation,p_date,p_category,p_evidence); $$;
revoke all on function public.request_finance_classification(uuid,date,text,text) from public,anon,authenticated,service_role;
grant execute on function public.request_finance_classification(uuid,date,text,text) to authenticated;
create function proguard_private.review_finance_classification(p_id uuid,p_approve boolean,p_note text) returns boolean language plpgsql security definer set search_path='' as $$ 
declare c proguard_private.finance_classifications%rowtype;ob uuid;
begin
 select obligation_id into ob from proguard_private.finance_classifications where id=p_id;
 if not found then raise exception 'Access denied' using errcode='42501';end if;
 perform 1 from public.finance_obligations where id=ob for update;
 select * into c from proguard_private.finance_classifications where id=p_id for update;
 if auth.uid() is null or not found or c.created_by=auth.uid() or not public.can_access_finance(c.department_id) then raise exception 'Independent finance review required' using errcode='42501';end if;
 if c.status<>'pending' or p_approve is null or p_note is null or char_length(trim(p_note)) not between 3 and 500 then return false;end if;
 if p_approve then update proguard_private.finance_classifications set status='superseded' where obligation_id=c.obligation_id and status='approved';end if;
 update proguard_private.finance_classifications set status=case when p_approve then 'approved' else 'rejected' end,reviewed_by=auth.uid(),reviewed_at=clock_timestamp(),review_note=trim(p_note) where id=c.id;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),c.id,'finance_classification',case when p_approve then 'approved' else 'rejected' end);return true;
end; $$;
revoke all on function proguard_private.review_finance_classification(uuid,boolean,text) from public,anon,authenticated,service_role;
grant execute on function proguard_private.review_finance_classification(uuid,boolean,text) to authenticated;
create function public.review_finance_classification(p_id uuid,p_approve boolean,p_note text) returns boolean language sql security invoker set search_path='' as $$ select proguard_private.review_finance_classification(p_id,p_approve,p_note); $$;
revoke all on function public.review_finance_classification(uuid,boolean,text) from public,anon,authenticated,service_role;
grant execute on function public.review_finance_classification(uuid,boolean,text) to authenticated;
create function proguard_private.staff_finance_classifications(p_dept uuid,p_from date,p_to date) returns jsonb language plpgsql stable security definer set search_path='' as $$ 
declare result jsonb;today date:=(now() at time zone 'America/Fortaleza')::date;
begin
 if auth.uid() is null or not exists(select 1 from public.departments d where public.can_access_finance(d.id) and (p_dept is null or d.id=p_dept)) then raise exception 'Finance access denied' using errcode='42501';end if;
 if p_from is null or p_to is null or p_to<=p_from or p_to-p_from>366 or p_to>today+1 then raise exception 'Invalid period' using errcode='22023';end if;
 with scope as (select id from public.departments where public.can_access_finance(id) and (p_dept is null or id=p_dept)),
 classified as (select c.category,o.amount_minor from proguard_private.finance_classifications c join public.finance_obligations o on o.id=c.obligation_id and o.department_id=c.department_id join scope s on s.id=c.department_id where c.status='approved' and c.competence_on>=p_from and c.competence_on<p_to),
 totals as (select count(*) n,coalesce(sum(amount_minor) filter(where category='revenue'),0) revenue,coalesce(sum(amount_minor) filter(where category='deduction'),0) deduction,coalesce(sum(amount_minor) filter(where category='direct_cost'),0) direct_cost,coalesce(sum(amount_minor) filter(where category='operating_expense'),0) operating_expense,coalesce(sum(amount_minor) filter(where category='financial_income'),0) financial_income,coalesce(sum(amount_minor) filter(where category='financial_expense'),0) financial_expense,coalesce(sum(amount_minor) filter(where category='income_tax'),0) income_tax,coalesce(sum(amount_minor) filter(where category='non_result'),0) non_result from classified),
 coverage as (select count(*) n,coalesce(sum(o.amount_minor) filter(where o.direction='receivable'),0) incoming,coalesce(sum(o.amount_minor) filter(where o.direction='payable'),0) outgoing from public.finance_obligations o join scope s on s.id=o.department_id where o.created_at>=p_from::timestamp at time zone 'America/Fortaleza' and o.created_at<p_to::timestamp at time zone 'America/Fortaleza' and not exists(select 1 from proguard_private.finance_classifications c where c.obligation_id=o.id and c.status='approved'))
 select jsonb_build_object('basis','approved_obligation_classifications','from',p_from,'to_exclusive',p_to,'count',t.n,'revenue',t.revenue::text,'deduction',t.deduction::text,'direct_cost',t.direct_cost::text,'operating_expense',t.operating_expense::text,'financial_income',t.financial_income::text,'financial_expense',t.financial_expense::text,'income_tax',t.income_tax::text,'non_result',t.non_result::text,'management_result',(t.revenue-t.deduction-t.direct_cost-t.operating_expense+t.financial_income-t.financial_expense-t.income_tax)::text,'unclassified_created_in_period',v.n,'unclassified_receivable',v.incoming::text,'unclassified_payable',v.outgoing::text,
 'obligations',(select coalesce(jsonb_agg(to_jsonb(x)),'[]'::jsonb) from (select o.id,o.description,o.direction,o.amount_minor::text amount_minor,o.department_id,c.id classification_id,c.competence_on,c.category,c.version from public.finance_obligations o join scope s on s.id=o.department_id left join proguard_private.finance_classifications c on c.obligation_id=o.id and c.status='approved' order by (c.id is null) desc,o.created_at desc limit 200)x),
 'pending',(select coalesce(jsonb_agg(to_jsonb(x)),'[]'::jsonb) from (select c.id,c.obligation_id,o.description,o.direction,o.amount_minor::text amount_minor,c.competence_on,c.category,c.evidence,c.version,c.created_by=auth.uid() own_request from proguard_private.finance_classifications c join public.finance_obligations o on o.id=c.obligation_id join scope s on s.id=c.department_id where c.status='pending' order by c.created_at desc limit 100)x))
 into result from totals t cross join coverage v;
 return result;
end; $$;
revoke all on function proguard_private.staff_finance_classifications(uuid,date,date) from public,anon,authenticated,service_role;
grant execute on function proguard_private.staff_finance_classifications(uuid,date,date) to authenticated;
create function public.staff_finance_classifications(p_dept uuid,p_from date,p_to date) returns jsonb language sql stable security invoker set search_path='' as $$ select proguard_private.staff_finance_classifications(p_dept,p_from,p_to); $$;
revoke all on function public.staff_finance_classifications(uuid,date,date) from public,anon,authenticated,service_role;
grant execute on function public.staff_finance_classifications(uuid,date,date) to authenticated;
