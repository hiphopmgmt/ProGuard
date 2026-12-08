
-- One checkout per approved non-booking receivable; no automatic ledger write.
create table proguard_private.payment_checkouts(
 id uuid primary key default gen_random_uuid(),obligation_id uuid not null unique references public.finance_obligations(id),
 department_id uuid not null references public.departments(id),amount_minor bigint not null check(amount_minor between 100 and 99999999),
 created_by uuid not null,created_at timestamptz not null default clock_timestamp(),
 status text not null default 'pending' check(status in ('pending','approved','creating','open','paid','expired','uncertain','cancelled')),
 approved_by uuid, approved_at timestamptz, lease uuid, lease_until timestamptz,
 session_id text unique check(session_id ~ '^cs_(test|live)_[A-Za-z0-9]{1,200}$'),
 payment_intent text unique check(payment_intent ~ '^pi_[A-Za-z0-9]{1,200}$'),
 checkout_url text check(char_length(checkout_url)<=4096 and checkout_url ~ '^https://checkout[.]stripe[.]com/'),
 live boolean,expires_at timestamptz,paid_at timestamptz,
 settlement_id uuid unique references public.finance_settlement_requests(id),
 check(approved_by is null or approved_by<>created_by)
);
create table proguard_private.payment_checkout_events(
 event_id text primary key check(event_id ~ '^evt_[A-Za-z0-9]{1,200}$'),
 checkout_id uuid not null references proguard_private.payment_checkouts(id),
 session_id text not null,kind text not null check(kind in ('paid','expired')),
 received_at timestamptz not null default clock_timestamp()
);
alter table proguard_private.payment_checkouts enable row level security;
alter table proguard_private.payment_checkout_events enable row level security;
revoke all on proguard_private.payment_checkouts,proguard_private.payment_checkout_events from public,anon,authenticated,service_role;
create function proguard_private.checkout_balance(p_obligation uuid) returns numeric language sql stable security invoker set search_path='' as $$
 select o.amount_minor-coalesce((select sum(c.amount_minor) from public.finance_cash_movements c where c.obligation_id=o.id),0) from public.finance_obligations o where o.id=p_obligation and o.direction='receivable' and o.currency='BRL' and not exists(select 1 from proguard_private.booking_payment_terms t where t.draft_id=o.draft_id)
 and not exists(select 1 from public.finance_settlement_requests s where s.obligation_id=o.id and s.status='pending')
$$;
revoke all on function proguard_private.checkout_balance(uuid) from public,anon,authenticated,service_role;
create function proguard_private.request_payment_checkout(p_obligation uuid) returns uuid language plpgsql security definer set search_path='' as $$ 
declare o public.finance_obligations%rowtype;i uuid;b numeric;
begin
 select * into o from public.finance_obligations where id=p_obligation for update;
 if auth.uid() is null or not found or not public.can_access_finance(o.department_id) then raise exception 'Finance access denied' using errcode='42501';end if;
 select id into i from proguard_private.payment_checkouts where obligation_id=o.id;if found then return i;end if;
 b:=proguard_private.checkout_balance(o.id);
 if b is null or b not between 100 and 99999999 then raise exception 'Receivable not eligible' using errcode='23514';end if;
 insert into proguard_private.payment_checkouts(obligation_id,department_id,amount_minor,created_by) values(o.id,o.department_id,b,auth.uid()) returning id into i;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),i,'payment_checkout','requested');return i;
end; $$;
revoke all on function proguard_private.request_payment_checkout(uuid) from public,anon,authenticated,service_role;
grant execute on function proguard_private.request_payment_checkout(uuid) to authenticated;
create function public.request_payment_checkout(p_obligation uuid) returns uuid language sql security invoker set search_path='' as $$ select proguard_private.request_payment_checkout(p_obligation); $$;
revoke all on function public.request_payment_checkout(uuid) from public,anon,authenticated,service_role;
grant execute on function public.request_payment_checkout(uuid) to authenticated;
create function proguard_private.review_payment_checkout(p_id uuid,p_approve boolean) returns boolean language plpgsql security definer set search_path='' as $$ 
declare c proguard_private.payment_checkouts%rowtype;
begin
 select * into c from proguard_private.payment_checkouts where id=p_id for update;
 if auth.uid() is null or not found or not public.can_access_finance(c.department_id) or auth.uid()=c.created_by then raise exception 'Independent review required' using errcode='42501';end if;
 if p_approve is null or c.status<>'pending' then return false;end if;
 if p_approve and proguard_private.checkout_balance(c.obligation_id) is distinct from c.amount_minor::numeric then raise exception 'Balance changed' using errcode='23514';end if;
 update proguard_private.payment_checkouts set status=case when p_approve then 'approved' else 'cancelled' end,approved_by=auth.uid(),approved_at=clock_timestamp() where id=c.id;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),c.id,'payment_checkout',case when p_approve then 'approved' else 'cancelled' end);return true;
end; $$;
revoke all on function proguard_private.review_payment_checkout(uuid,boolean) from public,anon,authenticated,service_role;
grant execute on function proguard_private.review_payment_checkout(uuid,boolean) to authenticated;
create function public.review_payment_checkout(p_id uuid,p_approve boolean) returns boolean language sql security invoker set search_path='' as $$ select proguard_private.review_payment_checkout(p_id,p_approve); $$;
revoke all on function public.review_payment_checkout(uuid,boolean) from public,anon,authenticated,service_role;
grant execute on function public.review_payment_checkout(uuid,boolean) to authenticated;
create function proguard_private.claim_payment_checkout(p_live boolean) returns jsonb language plpgsql security definer set search_path='' as $$ 
declare c proguard_private.payment_checkouts%rowtype;l uuid;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Service required' using errcode='42501';end if;
 if p_live is null then raise exception 'Invalid mode' using errcode='22023';end if;
 update proguard_private.payment_checkouts set status='uncertain',lease=null,lease_until=null where status='creating' and lease_until<=clock_timestamp();
 for c in select * from proguard_private.payment_checkouts where status='approved' order by created_at,id limit 10 for update skip locked loop
 if c.approved_at<clock_timestamp()-interval '30 minutes' or proguard_private.checkout_balance(c.obligation_id) is distinct from c.amount_minor::numeric or not exists(select 1 from public.memberships m where m.user_id=c.created_by and m.active and (m.role='admin' or (m.role='finance' and m.department_id=c.department_id))) or not exists(select 1 from public.memberships m where m.user_id=c.approved_by and m.active and (m.role='admin' or (m.role='finance' and m.department_id=c.department_id))) then
 update proguard_private.payment_checkouts set status='cancelled' where id=c.id;continue;end if;
 l:=gen_random_uuid();
 update proguard_private.payment_checkouts set status='creating',live=p_live,lease=l,lease_until=clock_timestamp()+interval '2 minutes' where id=c.id;
 return jsonb_build_object('id',c.id,'lease',l,'amount_minor',c.amount_minor::text,'live',p_live);
 end loop;return null;
end; $$;
revoke all on function proguard_private.claim_payment_checkout(boolean) from public,anon,authenticated,service_role;
grant execute on function proguard_private.claim_payment_checkout(boolean) to service_role;
create function public.claim_payment_checkout(p_live boolean) returns jsonb language sql security invoker set search_path='' as $$ select proguard_private.claim_payment_checkout(p_live); $$;
revoke all on function public.claim_payment_checkout(boolean) from public,anon,authenticated,service_role;
grant execute on function public.claim_payment_checkout(boolean) to service_role;
create function proguard_private.finish_payment_checkout(p_id uuid,p_lease uuid,p_session text,p_url text,p_expires timestamptz) returns boolean language plpgsql security definer set search_path='' as $$ 
declare c proguard_private.payment_checkouts%rowtype;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Service required' using errcode='42501';end if;
 select * into c from proguard_private.payment_checkouts where id=p_id for update;
 if not found or c.status<>'creating' or p_lease is null or c.lease is distinct from p_lease then return false;end if;
 if p_session is null and p_url is null and p_expires is null then
 update proguard_private.payment_checkouts set status='uncertain',lease=null,lease_until=null where id=c.id;return true;end if;
 if p_session is null or p_session !~ (case when c.live then '^cs_live_[A-Za-z0-9]{1,200}$' else '^cs_test_[A-Za-z0-9]{1,200}$' end) or p_url is null or p_url !~ '^https://checkout[.]stripe[.]com/c/pay/' or p_expires is null or p_expires<=clock_timestamp() or p_expires>clock_timestamp()+interval '2 hours' then raise exception 'Invalid provider checkout' using errcode='22023';end if;
 update proguard_private.payment_checkouts set status='open',session_id=p_session,checkout_url=p_url,expires_at=p_expires,lease=null,lease_until=null where id=c.id;return true;
end; $$;
revoke all on function proguard_private.finish_payment_checkout(uuid,uuid,text,text,timestamptz) from public,anon,authenticated,service_role;
grant execute on function proguard_private.finish_payment_checkout(uuid,uuid,text,text,timestamptz) to service_role;
create function public.finish_payment_checkout(p_id uuid,p_lease uuid,p_session text,p_url text,p_expires timestamptz) returns boolean language sql security invoker set search_path='' as $$ select proguard_private.finish_payment_checkout(p_id,p_lease,p_session,p_url,p_expires); $$;
revoke all on function public.finish_payment_checkout(uuid,uuid,text,text,timestamptz) from public,anon,authenticated,service_role;
grant execute on function public.finish_payment_checkout(uuid,uuid,text,text,timestamptz) to service_role;
create function proguard_private.record_payment_checkout_event(p_event text,p_id uuid,p_session text,p_kind text,p_live boolean,p_amount bigint,p_intent text,p_paid_at timestamptz) returns boolean language plpgsql security definer set search_path='' as $$ 
declare c proguard_private.payment_checkouts%rowtype;e proguard_private.payment_checkout_events%rowtype;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Service required' using errcode='42501';end if;
 select * into c from proguard_private.payment_checkouts where id=p_id for update;
 if not found then return false;end if;
 if p_event is null or p_event !~ '^evt_[A-Za-z0-9]{1,200}$' or p_session is null or p_session !~ (case when c.live then '^cs_live_[A-Za-z0-9]{1,200}$' else '^cs_test_[A-Za-z0-9]{1,200}$' end) or p_live is null or c.live is distinct from p_live or p_amount is distinct from c.amount_minor or p_kind is null or p_kind not in ('paid','expired') or (c.session_id is not null and c.session_id<>p_session) then raise exception 'Provider correlation failed' using errcode='23514';end if;
 select * into e from proguard_private.payment_checkout_events where event_id=p_event;
 if found then if (e.checkout_id,e.session_id,e.kind) is distinct from (c.id,p_session,p_kind) then raise exception 'Event replay conflict' using errcode='23505';end if;return true;end if;
 if c.status not in ('creating','open','uncertain','expired','paid') then raise exception 'Invalid state' using errcode='23514';end if;
 if p_kind='paid' then
 if p_intent is null or p_intent !~ '^pi_[A-Za-z0-9]{1,200}$' or p_paid_at is null or p_paid_at>clock_timestamp() or p_paid_at<c.created_at or (c.payment_intent is not null and c.payment_intent<>p_intent) then raise exception 'Invalid payment evidence' using errcode='23514';end if;
 update proguard_private.payment_checkouts set status='paid',session_id=p_session,payment_intent=p_intent,paid_at=coalesce(paid_at,p_paid_at),checkout_url=null,lease=null,lease_until=null where id=c.id;
 elsif c.status<>'paid' then update proguard_private.payment_checkouts set status='expired',session_id=p_session,checkout_url=null,lease=null,lease_until=null where id=c.id;end if;
 insert into proguard_private.payment_checkout_events(event_id,checkout_id,session_id,kind) values(p_event,c.id,p_session,p_kind);return true;
end; $$;
revoke all on function proguard_private.record_payment_checkout_event(text,uuid,text,text,boolean,bigint,text,timestamptz) from public,anon,authenticated,service_role;
grant execute on function proguard_private.record_payment_checkout_event(text,uuid,text,text,boolean,bigint,text,timestamptz) to service_role;
create function public.record_payment_checkout_event(p_event text,p_id uuid,p_session text,p_kind text,p_live boolean,p_amount bigint,p_intent text,p_paid_at timestamptz) returns boolean language sql security invoker set search_path='' as $$ select proguard_private.record_payment_checkout_event(p_event,p_id,p_session,p_kind,p_live,p_amount,p_intent,p_paid_at); $$;
revoke all on function public.record_payment_checkout_event(text,uuid,text,text,boolean,bigint,text,timestamptz) from public,anon,authenticated,service_role;
grant execute on function public.record_payment_checkout_event(text,uuid,text,text,boolean,bigint,text,timestamptz) to service_role;
create function proguard_private.submit_checkout_settlement(p_id uuid) returns uuid language plpgsql security definer set search_path='' as $$ 
declare c proguard_private.payment_checkouts%rowtype;i uuid;
begin
 select * into c from proguard_private.payment_checkouts where id=p_id for update;
 if auth.uid() is null or not found or not public.can_access_finance(c.department_id) then raise exception 'Finance access denied' using errcode='42501';end if;
 if c.settlement_id is not null then return c.settlement_id;end if;
 if c.status<>'paid' or c.live is distinct from true or proguard_private.checkout_balance(c.obligation_id) is distinct from c.amount_minor::numeric then raise exception 'Payment requires manual reconciliation' using errcode='23514';end if;
 i:=proguard_private.submit_settlement(c.obligation_id,c.amount_minor,(c.paid_at at time zone 'America/Fortaleza')::date,'card','Stripe verified checkout: '||c.payment_intent,c.id);
 update proguard_private.payment_checkouts set settlement_id=i where id=c.id;return i;
end; $$;
revoke all on function proguard_private.submit_checkout_settlement(uuid) from public,anon,authenticated,service_role;
grant execute on function proguard_private.submit_checkout_settlement(uuid) to authenticated;
create function public.submit_checkout_settlement(p_id uuid) returns uuid language sql security invoker set search_path='' as $$ select proguard_private.submit_checkout_settlement(p_id); $$;
revoke all on function public.submit_checkout_settlement(uuid) from public,anon,authenticated,service_role;
grant execute on function public.submit_checkout_settlement(uuid) to authenticated;
create function proguard_private.staff_payment_checkouts() returns jsonb language plpgsql stable security definer set search_path='' as $$ 
begin
 if auth.uid() is null or not exists(select 1 from public.departments d where public.can_access_finance(d.id)) then raise exception 'Finance access denied' using errcode='42501';end if;
 return (select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc),'[]'::jsonb) from (select c.id,c.obligation_id,o.description,c.amount_minor::text amount_minor,c.status,c.live,case when c.status='open' and c.expires_at>now() and proguard_private.checkout_balance(c.obligation_id)=c.amount_minor then c.checkout_url else null end checkout_url,c.expires_at,c.paid_at,c.settlement_id,c.created_by=auth.uid() own_request,c.created_at from proguard_private.payment_checkouts c join public.finance_obligations o on o.id=c.obligation_id where public.can_access_finance(c.department_id) order by c.created_at desc limit 100)x);
end; $$;
revoke all on function proguard_private.staff_payment_checkouts() from public,anon,authenticated,service_role;
grant execute on function proguard_private.staff_payment_checkouts() to authenticated;
create function public.staff_payment_checkouts() returns jsonb language sql stable security invoker set search_path='' as $$ select proguard_private.staff_payment_checkouts(); $$;
revoke all on function public.staff_payment_checkouts() from public,anon,authenticated,service_role;
grant execute on function public.staff_payment_checkouts() to authenticated;
