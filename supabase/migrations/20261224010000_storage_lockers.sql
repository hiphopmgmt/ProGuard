-- Locker inventory is independent of berths and never participates in vessel moves.
create table proguard_private.storage_lockers(
 number smallint primary key check(number between 1 and 5),
 revision uuid not null default gen_random_uuid()
);
insert into proguard_private.storage_lockers(number) select generate_series(1,5);
create table proguard_private.storage_rentals(
 id uuid primary key default gen_random_uuid(),
 locker smallint not null references proguard_private.storage_lockers(number),
 customer_id uuid not null references public.customers(id),
 starts date not null,
 ends date not null check(ends>=starts),
 notes text not null default '' check(length(notes)<=1000),
 amount_minor bigint check(amount_minor between 1 and 1000000000000),
 draft_id uuid unique references public.finance_drafts(id),
 closed_at timestamptz,
 created_at timestamptz not null default now()
);
create unique index storage_one_active on proguard_private.storage_rentals(locker) where closed_at is null;
create index storage_history on proguard_private.storage_rentals(locker,created_at desc);
alter table proguard_private.storage_lockers enable row level security;
alter table proguard_private.storage_rentals enable row level security;
revoke all on proguard_private.storage_lockers, proguard_private.storage_rentals from public,anon,authenticated;
create trigger storage_rental_audit after insert or update on proguard_private.storage_rentals
 for each row execute function proguard_private.erp_record_audit();

create function proguard_private.garage_lockers(p_change jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
 dept uuid := (select id from public.departments where name='Garagem Náutica');
 finance boolean := public.can_access_finance(dept);
 manage boolean := exists(select 1 from public.memberships where user_id=auth.uid() and active and role in ('admin','manager'));
 action text := p_change->>'action';
 n smallint := (p_change->>'number')::smallint;
 rev uuid;
 r proguard_private.storage_rentals%rowtype;
 client uuid;
 draft uuid;
 today date := (now() at time zone 'America/Fortaleza')::date;
begin
 if not public.can_access_crm(dept) then raise insufficient_privilege; end if;
 if p_change is not null then
  if not manage then raise insufficient_privilege; end if;
  select revision into rev from proguard_private.storage_lockers where number=n for update;
  if not found or rev is distinct from (p_change->>'revision')::uuid then
   raise exception 'Stale locker' using errcode='40001';
  end if;
  select * into r from proguard_private.storage_rentals where locker=n and closed_at is null;
  if action='save' then
   client := (p_change->>'customer')::uuid;
   if not exists(select 1 from public.customers where id=client and archived_at is null
     and public.can_access_crm(department_id)) then raise insufficient_privilege; end if;
   if not finance and p_change->>'amount' is not null then raise insufficient_privilege; end if;
   if r.id is not null and client<>r.customer_id then raise exception 'Close first' using errcode='23505'; end if;
   if r.draft_id is not null and (r.starts is distinct from (p_change->>'starts')::date
     or r.ends is distinct from (p_change->>'ends')::date
     or (finance and r.amount_minor is distinct from (p_change->>'amount')::bigint)) then
     raise exception 'Billed rental' using errcode='23514';
   end if;
   if not isfinite((p_change->>'starts')::date) or not isfinite((p_change->>'ends')::date)
     or (p_change->>'ends')::date > date '9999-12-31' or (p_change->>'starts')::date < date '0001-01-01'
     then raise invalid_parameter_value; end if;
   insert into proguard_private.storage_rentals(locker,customer_id,starts,ends,notes,amount_minor)
    values(n,client,(p_change->>'starts')::date,(p_change->>'ends')::date,btrim(coalesce(p_change->>'notes','')),
      case when finance then (p_change->>'amount')::bigint else r.amount_minor end)
    on conflict(locker) where closed_at is null do update set starts=excluded.starts,ends=excluded.ends,
      notes=excluded.notes,amount_minor=excluded.amount_minor;
  elsif action='close' and r.id is not null then
   update proguard_private.storage_rentals set closed_at=now() where id=r.id;
  elsif action='bill' and r.id is not null and finance and r.amount_minor is not null then
   if r.draft_id is not null and not exists(select 1 from public.finance_drafts where id=r.draft_id and status='rejected')
     then raise unique_violation; end if;
   insert into public.finance_drafts(department_id,direction,amount_minor,description,due_date)
    select dept,'receivable',r.amount_minor,format('Box %s · %s · %s a %s',n,c.name,r.starts,r.ends),r.ends
    from public.customers c where c.id=r.customer_id returning id into draft;
   update proguard_private.storage_rentals set draft_id=draft where id=r.id;
  else raise invalid_parameter_value;
  end if;
  update proguard_private.storage_lockers set revision=gen_random_uuid() where number=n;
 end if;
 return jsonb_build_object('manage',manage,'finance',finance,'today',today,'boxes',(
  select jsonb_agg(jsonb_build_object('number',b.number,'revision',b.revision,'rentals',coalesce((
   select jsonb_agg(item order by created_at desc) from (
    select t.created_at,jsonb_build_object('id',t.id,'customer',c.id,'name',coalesce(c.name,'Cliente restrito'),
     'starts',t.starts,'ends',t.ends,'notes',case when c.id is not null then t.notes else '' end,'billed',t.draft_id is not null,'closed',t.closed_at,
     'amount',case when finance then t.amount_minor end,'status',d.status,
     'payments',coalesce((select jsonb_agg(jsonb_build_object('date',m.settlement_date,'amount',m.amount_minor)
      order by m.settlement_date desc) from public.finance_cash_movements m
      where m.obligation_id=f.id and m.department_id=dept),'[]'::jsonb)) item
    from proguard_private.storage_rentals t
    left join public.customers c on c.id=t.customer_id and public.can_access_crm(c.department_id)
    left join public.finance_drafts d on finance and d.id=t.draft_id and d.department_id=dept
    left join public.finance_obligations f on f.draft_id=d.id and f.department_id=dept
    where t.locker=b.number order by t.created_at desc limit 11
   ) history
  ),'[]'::jsonb)) order by b.number) from proguard_private.storage_lockers b));
end $$;
create function public.garage_lockers(p_change jsonb default null) returns jsonb
language sql security invoker set search_path='' as $$select proguard_private.garage_lockers(p_change)$$;
revoke all on function public.garage_lockers(jsonb),proguard_private.garage_lockers(jsonb) from public,anon;
grant execute on function public.garage_lockers(jsonb),proguard_private.garage_lockers(jsonb) to authenticated;
