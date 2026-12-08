
-- Mary S19: aggregates are invoker-security and retain existing table RLS.
create function public.mary_task_summary(p_from date,p_to date) returns table(status text,task_count bigint)
language sql stable security invoker set search_path='' as $$
 select t.status,count(*) from public.operational_tasks t
 where p_to>p_from and p_to-p_from<=366 and t.due_at >= (p_from::timestamp at time zone 'America/Fortaleza') and t.due_at < (p_to::timestamp at time zone 'America/Fortaleza')
 group by t.status;
$$;
revoke all on function public.mary_task_summary(date,date) from public,anon,authenticated;
grant execute on function public.mary_task_summary(date,date) to authenticated;
create function public.mary_obligation_summary(p_from date,p_to date) returns table(direction text,currency text,obligation_count bigint,total_minor text)
language sql stable security invoker set search_path='' as $$
 select o.direction,o.currency,count(*),sum(o.amount_minor)::text from public.finance_obligations o
 where p_to>p_from and p_to-p_from<=366 and o.due_date>=p_from and o.due_date<p_to
 group by o.direction,o.currency;
$$;
revoke all on function public.mary_obligation_summary(date,date) from public,anon,authenticated;
grant execute on function public.mary_obligation_summary(date,date) to authenticated;
-- Atomic request budget; stores only actor and minute, never message contents.
create table proguard_private.mary_request_budgets(
 actor_id uuid not null references auth.users(id) on delete cascade,
 minute_bucket timestamptz not null,
 request_count integer not null check(request_count between 1 and 12),
 primary key(actor_id,minute_bucket)
);
create index mary_request_budgets_minute_idx on proguard_private.mary_request_budgets(minute_bucket);
alter table proguard_private.mary_request_budgets enable row level security;
revoke all on proguard_private.mary_request_budgets from public,anon,authenticated;
create function proguard_private.consume_mary_request() returns boolean
language plpgsql security definer set search_path='' as $$
declare a uuid:=auth.uid(); n integer; m timestamptz:=date_trunc('minute',clock_timestamp());
begin
 if a is null or not exists(select 1 from public.memberships x where x.user_id=a and x.active and (x.role='operator' or (x.role in ('admin','finance','manager') and (select auth.jwt()->>'aal')='aal2'))) then raise exception 'Mary access denied' using errcode='42501';end if;
 insert into proguard_private.mary_request_budgets(actor_id,minute_bucket,request_count) values(a,m,1)
 on conflict(actor_id,minute_bucket) do update set request_count=proguard_private.mary_request_budgets.request_count+1
 where proguard_private.mary_request_budgets.request_count<12 returning request_count into n;
 return n is not null;
end; $$;
revoke all on function proguard_private.consume_mary_request() from public,anon,authenticated;
grant execute on function proguard_private.consume_mary_request() to authenticated;
create function public.consume_mary_request() returns boolean language sql security invoker set search_path='' as $$ select proguard_private.consume_mary_request(); $$;
revoke all on function public.consume_mary_request() from public,anon,authenticated;
grant execute on function public.consume_mary_request() to authenticated;
-- Maintenance function is not callable by client roles. Scheduling remains a release gate.
create function proguard_private.prune_mary_request_budgets() returns bigint language plpgsql security invoker set search_path='' as $$
declare n bigint;
begin delete from proguard_private.mary_request_budgets where minute_bucket<now()-interval '2 days';get diagnostics n=row_count;return n;end; $$;
revoke all on function proguard_private.prune_mary_request_budgets() from public,anon,authenticated;
