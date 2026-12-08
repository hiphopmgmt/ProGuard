
-- S41: bind the payment environment at human request, not at worker claim.
alter table proguard_private.payment_checkouts add column intended_live boolean not null default false;
update proguard_private.payment_checkouts set intended_live=coalesce(live,false);
alter table proguard_private.payment_checkouts add constraint checkout_mode_matches check(live is null or live=intended_live);
create function proguard_private.request_payment_checkout_mode(p_obligation uuid,p_live boolean) returns uuid language plpgsql security definer set search_path='' as $$ 
declare o public.finance_obligations%rowtype;c proguard_private.payment_checkouts%rowtype;i uuid;b numeric;
begin
 select * into o from public.finance_obligations where id=p_obligation for update;
 if auth.uid() is null or not found or not public.can_access_finance(o.department_id) then raise exception 'Finance access denied' using errcode='42501';end if;
 if p_live is null then raise exception 'Mode required' using errcode='22023';end if;
 select * into c from proguard_private.payment_checkouts where obligation_id=o.id;
 if found then if c.intended_live<>p_live then raise exception 'Checkout mode conflict' using errcode='23505';end if;return c.id;end if;
 b:=proguard_private.checkout_balance(o.id);
 if b is null or b not between 100 and 99999999 then raise exception 'Receivable not eligible' using errcode='23514';end if;
 insert into proguard_private.payment_checkouts(obligation_id,department_id,amount_minor,created_by,intended_live) values(o.id,o.department_id,b,auth.uid(),p_live) returning id into i;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),i,'payment_checkout',case when p_live then 'requested_live' else 'requested_test' end);return i;
end; $$;
revoke all on function proguard_private.request_payment_checkout_mode(uuid,boolean) from public,anon,authenticated,service_role;
grant execute on function proguard_private.request_payment_checkout_mode(uuid,boolean) to authenticated;
create function public.request_payment_checkout_mode(p_obligation uuid,p_live boolean) returns uuid language sql security invoker set search_path='' as $$ select proguard_private.request_payment_checkout_mode(p_obligation,p_live); $$;
revoke all on function public.request_payment_checkout_mode(uuid,boolean) from public,anon,authenticated,service_role;
grant execute on function public.request_payment_checkout_mode(uuid,boolean) to authenticated;

create or replace function proguard_private.request_payment_checkout(p_obligation uuid) returns uuid language sql security definer set search_path='' as $$ select proguard_private.request_payment_checkout_mode(p_obligation,false); $$;
CREATE OR REPLACE FUNCTION proguard_private.claim_payment_checkout(p_live boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ 
declare c proguard_private.payment_checkouts%rowtype;l uuid;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Service required' using errcode='42501';end if;
 if p_live is null then raise exception 'Invalid mode' using errcode='22023';end if;
 update proguard_private.payment_checkouts set status='uncertain',lease=null,lease_until=null where status='creating' and lease_until<=clock_timestamp();
 for c in select * from proguard_private.payment_checkouts where status='approved' and intended_live=p_live order by created_at,id limit 10 for update skip locked loop
 if c.approved_at<clock_timestamp()-interval '30 minutes' or proguard_private.checkout_balance(c.obligation_id) is distinct from c.amount_minor::numeric or not exists(select 1 from public.memberships m where m.user_id=c.created_by and m.active and (m.role='admin' or (m.role='finance' and m.department_id=c.department_id))) or not exists(select 1 from public.memberships m where m.user_id=c.approved_by and m.active and (m.role='admin' or (m.role='finance' and m.department_id=c.department_id))) then
 update proguard_private.payment_checkouts set status='cancelled' where id=c.id;continue;end if;
 l:=gen_random_uuid();
 update proguard_private.payment_checkouts set status='creating',live=p_live,lease=l,lease_until=clock_timestamp()+interval '2 minutes' where id=c.id;
 return jsonb_build_object('id',c.id,'lease',l,'amount_minor',c.amount_minor::text,'live',p_live);
 end loop;return null;
end; $function$;
CREATE OR REPLACE FUNCTION proguard_private.staff_payment_checkouts()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$ 
begin
 if auth.uid() is null or not exists(select 1 from public.departments d where public.can_access_finance(d.id)) then raise exception 'Finance access denied' using errcode='42501';end if;
 return (select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc),'[]'::jsonb) from (select c.id,c.obligation_id,o.description,c.amount_minor::text amount_minor,c.status,c.intended_live as live,case when c.status='open' and c.expires_at>now() and proguard_private.checkout_balance(c.obligation_id)=c.amount_minor then c.checkout_url else null end checkout_url,c.expires_at,c.paid_at,c.settlement_id,c.created_by=auth.uid() own_request,c.created_at from proguard_private.payment_checkouts c join public.finance_obligations o on o.id=c.obligation_id where public.can_access_finance(c.department_id) order by c.created_at desc limit 100)x);
end; $function$;
-- S42: booking waitlist. No reservation or outbound message is implied by a request.
create table proguard_private.booking_waitlist(
 id uuid primary key default gen_random_uuid(),department_id uuid not null references public.departments(id),
 customer_id uuid not null references public.customers(id),service_id uuid not null references proguard_private.services(id),
 service_start timestamptz not null,service_end timestamptz not null check(service_end>service_start),
 party_size integer not null check(party_size between 1 and 500),
 status text not null default 'waiting' check(status in ('waiting','quoted','cancelled')),
 quote_id uuid unique references proguard_private.mary_sales_quotes(id),
 created_by uuid not null,request_key uuid not null,created_at timestamptz not null default clock_timestamp(),
 updated_at timestamptz not null default clock_timestamp(),note text not null check(char_length(note)<=400),
 unique(created_by,request_key),check((status='quoted')=(quote_id is not null))
);
create unique index booking_waitlist_active_unique on proguard_private.booking_waitlist(customer_id,service_id,service_start,service_end,party_size) where status='waiting';
alter table proguard_private.booking_waitlist enable row level security;
revoke all on proguard_private.booking_waitlist from public,anon,authenticated,service_role;
create function proguard_private.create_booking_waitlist(p_customer uuid,p_service uuid,p_start timestamptz,p_end timestamptz,p_party integer,p_note text,p_key uuid) returns uuid language plpgsql security definer set search_path='' as $$ 
declare s proguard_private.services%rowtype;w proguard_private.booking_waitlist%rowtype;i uuid;
begin
 select * into s from proguard_private.services where id=p_service and active;
 if auth.uid() is null or not found or not public.can_access_crm(s.department_id) or not exists(select 1 from public.customers c where c.id=p_customer and c.department_id=s.department_id and c.archived_at is null) then raise exception 'Access denied' using errcode='42501';end if;
 if p_key is null or p_start is null or p_end is null or p_party is null or p_party not between 1 and 500 or p_note is null or char_length(p_note)>400 then raise exception 'Invalid waitlist' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text||':'||p_key::text,0));
 select * into w from proguard_private.booking_waitlist where created_by=auth.uid() and request_key=p_key;
 if found then if (w.customer_id,w.service_id,w.service_start,w.service_end,w.party_size,w.note) is distinct from (p_customer,p_service,p_start,p_end,p_party,trim(p_note)) then raise exception 'Request conflict' using errcode='23505';end if;return w.id;end if;
 if p_start<=now() or p_end<=p_start or p_end>now()+interval '365 days' then raise exception 'Invalid interval' using errcode='22023';end if;
 insert into proguard_private.booking_waitlist(department_id,customer_id,service_id,service_start,service_end,party_size,note,created_by,request_key) values(s.department_id,p_customer,s.id,p_start,p_end,p_party,trim(p_note),auth.uid(),p_key) returning id into i;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),i,'booking_waitlist','created');return i;
end; $$;
revoke all on function proguard_private.create_booking_waitlist(uuid,uuid,timestamptz,timestamptz,integer,text,uuid) from public,anon,authenticated,service_role;
grant execute on function proguard_private.create_booking_waitlist(uuid,uuid,timestamptz,timestamptz,integer,text,uuid) to authenticated;
create function public.create_booking_waitlist(p_customer uuid,p_service uuid,p_start timestamptz,p_end timestamptz,p_party integer,p_note text,p_key uuid) returns uuid language sql security invoker set search_path='' as $$ select proguard_private.create_booking_waitlist(p_customer,p_service,p_start,p_end,p_party,p_note,p_key); $$;
revoke all on function public.create_booking_waitlist(uuid,uuid,timestamptz,timestamptz,integer,text,uuid) from public,anon,authenticated,service_role;
grant execute on function public.create_booking_waitlist(uuid,uuid,timestamptz,timestamptz,integer,text,uuid) to authenticated;
create function proguard_private.quote_booking_waitlist(p_id uuid,p_resource uuid,p_key uuid) returns uuid language plpgsql security definer set search_path='' as $$ 
declare w proguard_private.booking_waitlist%rowtype;i uuid;
begin
 select * into w from proguard_private.booking_waitlist where id=p_id for update;
 if auth.uid() is null or not found or not public.can_access_crm(w.department_id) then raise exception 'Access denied' using errcode='42501';end if;
 if w.status='quoted' then if not exists(select 1 from proguard_private.mary_sales_quotes q where q.id=w.quote_id and q.resource_id=p_resource) then raise exception 'Quote conflict' using errcode='23505';end if;return w.quote_id;end if;
 if w.status<>'waiting' or w.service_start<=now() then raise exception 'Waitlist not active' using errcode='23514';end if;
 i:=proguard_private.create_mary_quote(w.customer_id,w.service_id,p_resource,w.service_start,w.service_end,w.party_size,null,p_key);
 update proguard_private.booking_waitlist set status='quoted',quote_id=i,updated_at=clock_timestamp() where id=w.id;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),w.id,'booking_waitlist','quote_created');return i;
end; $$;
revoke all on function proguard_private.quote_booking_waitlist(uuid,uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function proguard_private.quote_booking_waitlist(uuid,uuid,uuid) to authenticated;
create function public.quote_booking_waitlist(p_id uuid,p_resource uuid,p_key uuid) returns uuid language sql security invoker set search_path='' as $$ select proguard_private.quote_booking_waitlist(p_id,p_resource,p_key); $$;
revoke all on function public.quote_booking_waitlist(uuid,uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.quote_booking_waitlist(uuid,uuid,uuid) to authenticated;
create function proguard_private.cancel_booking_waitlist(p_id uuid) returns boolean language plpgsql security definer set search_path='' as $$ 
declare w proguard_private.booking_waitlist%rowtype;
begin
 select * into w from proguard_private.booking_waitlist where id=p_id for update;
 if auth.uid() is null or not found or not public.can_access_crm(w.department_id) then raise exception 'Access denied' using errcode='42501';end if;
 if w.status='cancelled' then return true;end if;
 if w.status<>'waiting' then return false;end if;
 update proguard_private.booking_waitlist set status='cancelled',updated_at=clock_timestamp() where id=w.id;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),w.id,'booking_waitlist','cancelled');return true;
end; $$;
revoke all on function proguard_private.cancel_booking_waitlist(uuid) from public,anon,authenticated,service_role;
grant execute on function proguard_private.cancel_booking_waitlist(uuid) to authenticated;
create function public.cancel_booking_waitlist(p_id uuid) returns boolean language sql security invoker set search_path='' as $$ select proguard_private.cancel_booking_waitlist(p_id); $$;
revoke all on function public.cancel_booking_waitlist(uuid) from public,anon,authenticated,service_role;
grant execute on function public.cancel_booking_waitlist(uuid) to authenticated;
create function proguard_private.staff_booking_waitlist() returns jsonb language plpgsql stable security definer set search_path='' as $$ 
begin
 if auth.uid() is null or not exists(select 1 from public.departments d where public.can_access_crm(d.id)) then raise exception 'Access denied' using errcode='42501';end if;
 return (select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at),'[]'::jsonb) from (select w.id,w.department_id,w.customer_id,c.name customer_name,w.service_id,s.name service_name,w.service_start,w.service_end,w.party_size,case when w.status='waiting' and w.service_start<=now() then 'expired' else w.status end status,w.quote_id,w.note,w.created_at from proguard_private.booking_waitlist w join public.customers c on c.id=w.customer_id and c.department_id=w.department_id and c.archived_at is null join proguard_private.services s on s.id=w.service_id where public.can_access_crm(w.department_id) order by (w.status='waiting' and w.service_start>now()) desc,w.created_at limit 200)x);
end; $$;
revoke all on function proguard_private.staff_booking_waitlist() from public,anon,authenticated,service_role;
grant execute on function proguard_private.staff_booking_waitlist() to authenticated;
create function public.staff_booking_waitlist() returns jsonb language sql stable security invoker set search_path='' as $$ select proguard_private.staff_booking_waitlist(); $$;
revoke all on function public.staff_booking_waitlist() from public,anon,authenticated,service_role;
grant execute on function public.staff_booking_waitlist() to authenticated;

-- S43: existing auth users can be assigned staff memberships by an admin; no admin escalation or self-edit.
create function proguard_private.admin_staff_memberships() returns jsonb language plpgsql stable security definer set search_path='' as $$ 
begin
 if not proguard_private.ops_is_admin() then raise exception 'Admin MFA required' using errcode='42501';end if;
 return (select coalesce(jsonb_agg(to_jsonb(x) order by x.email),'[]'::jsonb) from (select m.user_id,u.email,m.role,m.department_id,m.active from public.memberships m join auth.users u on u.id=m.user_id order by u.email limit 500)x);
end; $$;
revoke all on function proguard_private.admin_staff_memberships() from public,anon,authenticated,service_role;
grant execute on function proguard_private.admin_staff_memberships() to authenticated;
create function public.admin_staff_memberships() returns jsonb language sql stable security invoker set search_path='' as $$ select proguard_private.admin_staff_memberships(); $$;
revoke all on function public.admin_staff_memberships() from public,anon,authenticated,service_role;
grant execute on function public.admin_staff_memberships() to authenticated;
create function proguard_private.admin_assign_staff(p_user uuid,p_role text,p_dept uuid,p_active boolean,p_expected text,p_evidence text) returns boolean language plpgsql security definer set search_path='' as $$ 
declare m public.memberships%rowtype;existing boolean;expected text;
begin
 if not proguard_private.ops_is_admin() or p_user is null or p_user=auth.uid() then raise exception 'Admin MFA required; self changes forbidden' using errcode='42501';end if;
 if p_role is null or p_role not in ('manager','finance','operator') or p_dept is null or p_active is null or p_expected is null or p_evidence is null or char_length(trim(p_evidence)) not between 3 and 400 then raise exception 'Invalid staff assignment' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended('staff:'||p_user::text,0));
 select * into m from public.memberships where user_id=p_user for update;existing:=found;
 if existing and m.role='admin' then raise exception 'Admin changes require separate procedure' using errcode='42501';end if;
 expected:=case when existing then m.role||':'||m.department_id::text||':'||m.active::text else 'new' end;
 if expected<>p_expected then raise exception 'Membership changed' using errcode='23514';end if;
 if not exists(select 1 from auth.users u where u.id=p_user and u.email_confirmed_at is not null and u.deleted_at is null) then raise exception 'Confirmed account required' using errcode='23514';end if;
 if existing and (m.role,m.department_id,m.active)=(p_role,p_dept,p_active) then return true;end if;
 insert into public.memberships(user_id,role,department_id,active) values(p_user,p_role,p_dept,p_active) on conflict(user_id) do update set role=excluded.role,department_id=excluded.department_id,active=excluded.active;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),p_user,'staff_membership',case when p_active then 'assigned_'||p_role else 'deactivated' end);
 insert into proguard_private.staff_assignment_evidence(user_id,actor_id,old_state,new_state,evidence) values(p_user,auth.uid(),expected,p_role||':'||p_dept::text||':'||p_active::text,trim(p_evidence));return true;
end; $$;
revoke all on function proguard_private.admin_assign_staff(uuid,text,uuid,boolean,text,text) from public,anon,authenticated,service_role;
grant execute on function proguard_private.admin_assign_staff(uuid,text,uuid,boolean,text,text) to authenticated;
create function public.admin_assign_staff(p_user uuid,p_role text,p_dept uuid,p_active boolean,p_expected text,p_evidence text) returns boolean language sql security invoker set search_path='' as $$ select proguard_private.admin_assign_staff(p_user,p_role,p_dept,p_active,p_expected,p_evidence); $$;
revoke all on function public.admin_assign_staff(uuid,text,uuid,boolean,text,text) from public,anon,authenticated,service_role;
grant execute on function public.admin_assign_staff(uuid,text,uuid,boolean,text,text) to authenticated;

create table proguard_private.staff_assignment_evidence(id uuid primary key default gen_random_uuid(),user_id uuid not null references auth.users(id),actor_id uuid not null,old_state text not null,new_state text not null,evidence text not null,created_at timestamptz not null default clock_timestamp());
alter table proguard_private.staff_assignment_evidence enable row level security;
revoke all on proguard_private.staff_assignment_evidence from public,anon,authenticated,service_role;
-- S44: bank statement reconciliation against verified existing cash movements only.
create table proguard_private.bank_statement_lines(
 id uuid primary key default gen_random_uuid(),department_id uuid not null references public.departments(id),account_ref text not null check(char_length(trim(account_ref)) between 3 and 80),
 external_ref text not null check(char_length(trim(external_ref)) between 3 and 160),posted_on date not null,
 direction text not null check(direction in ('payable','receivable')),amount_minor bigint not null check(amount_minor between 1 and 1000000000000),
 created_by uuid not null,created_at timestamptz not null default clock_timestamp(),
 unique(department_id,account_ref,external_ref)
);
create table proguard_private.bank_matches(
 id uuid primary key default gen_random_uuid(),line_id uuid not null references proguard_private.bank_statement_lines(id),movement_id uuid not null references public.finance_cash_movements(id),
 status text not null default 'pending' check(status in ('pending','verified','rejected')),
 created_by uuid not null,created_at timestamptz not null default clock_timestamp(),reviewed_by uuid,reviewed_at timestamptz,review_note text,
 check(status='pending' or (reviewed_by is not null and reviewed_by<>created_by and reviewed_at is not null))
);
create unique index bank_match_line_unique on proguard_private.bank_matches(line_id) where status in ('pending','verified');
create unique index bank_match_movement_unique on proguard_private.bank_matches(movement_id) where status in ('pending','verified');
alter table proguard_private.bank_statement_lines enable row level security;revoke all on proguard_private.bank_statement_lines from public,anon,authenticated,service_role;
alter table proguard_private.bank_matches enable row level security;revoke all on proguard_private.bank_matches from public,anon,authenticated,service_role;
create function proguard_private.record_bank_line(p_dept uuid,p_account text,p_ref text,p_date date,p_direction text,p_amount bigint) returns uuid language plpgsql security definer set search_path='' as $$ 
declare l proguard_private.bank_statement_lines%rowtype;
begin
 if auth.uid() is null or not public.can_access_finance(p_dept) then raise exception 'Finance access denied' using errcode='42501';end if;
 if p_account is null or p_ref is null or p_date is null or p_date>(now() at time zone 'America/Fortaleza')::date or p_direction is null or p_direction not in ('payable','receivable') or p_amount is null then raise exception 'Invalid statement line' using errcode='22023';end if;
 insert into proguard_private.bank_statement_lines(department_id,account_ref,external_ref,posted_on,direction,amount_minor,created_by) values(p_dept,trim(p_account),trim(p_ref),p_date,p_direction,p_amount,auth.uid()) on conflict do nothing returning * into l;
 if not found then select * into l from proguard_private.bank_statement_lines where department_id=p_dept and account_ref=trim(p_account) and external_ref=trim(p_ref);
 if (l.posted_on,l.direction,l.amount_minor) is distinct from (p_date,p_direction,p_amount) then raise exception 'Statement reference conflict' using errcode='23505';end if;return l.id;end if;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),l.id,'bank_statement','recorded');return l.id;
end; $$;
revoke all on function proguard_private.record_bank_line(uuid,text,text,date,text,bigint) from public,anon,authenticated,service_role;
grant execute on function proguard_private.record_bank_line(uuid,text,text,date,text,bigint) to authenticated;
create function public.record_bank_line(p_dept uuid,p_account text,p_ref text,p_date date,p_direction text,p_amount bigint) returns uuid language sql security invoker set search_path='' as $$ select proguard_private.record_bank_line(p_dept,p_account,p_ref,p_date,p_direction,p_amount); $$;
revoke all on function public.record_bank_line(uuid,text,text,date,text,bigint) from public,anon,authenticated,service_role;
grant execute on function public.record_bank_line(uuid,text,text,date,text,bigint) to authenticated;
create function proguard_private.propose_bank_match(p_line uuid,p_movement uuid) returns uuid language plpgsql security definer set search_path='' as $$ 
declare l proguard_private.bank_statement_lines%rowtype;c public.finance_cash_movements%rowtype;m proguard_private.bank_matches%rowtype;i uuid;
begin
 select * into l from proguard_private.bank_statement_lines where id=p_line for update;
 if auth.uid() is null or not found or not public.can_access_finance(l.department_id) then raise exception 'Finance access denied' using errcode='42501';end if;
 select * into c from public.finance_cash_movements where id=p_movement and department_id=l.department_id;
 if not found or c.currency<>'BRL' or c.amount_minor<>l.amount_minor or c.direction<>l.direction or c.settlement_date<>l.posted_on then raise exception 'Exact date, direction, amount and department required' using errcode='23514';end if;
 select * into m from proguard_private.bank_matches where line_id=l.id and status in ('pending','verified');
 if found then if m.movement_id<>c.id then raise exception 'Match conflict' using errcode='23505';end if;return m.id;end if;
 insert into proguard_private.bank_matches(line_id,movement_id,created_by) values(l.id,c.id,auth.uid()) returning id into i;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),i,'bank_match','proposed');return i;
end; $$;
revoke all on function proguard_private.propose_bank_match(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function proguard_private.propose_bank_match(uuid,uuid) to authenticated;
create function public.propose_bank_match(p_line uuid,p_movement uuid) returns uuid language sql security invoker set search_path='' as $$ select proguard_private.propose_bank_match(p_line,p_movement); $$;
revoke all on function public.propose_bank_match(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.propose_bank_match(uuid,uuid) to authenticated;
create function proguard_private.review_bank_match(p_id uuid,p_approve boolean,p_note text) returns boolean language plpgsql security definer set search_path='' as $$ 
declare m proguard_private.bank_matches%rowtype;l proguard_private.bank_statement_lines%rowtype;
begin
 select * into m from proguard_private.bank_matches where id=p_id for update;
 if auth.uid() is null or not found or m.created_by=auth.uid() then raise exception 'Independent review required' using errcode='42501';end if;
 select * into l from proguard_private.bank_statement_lines where id=m.line_id;
 if not public.can_access_finance(l.department_id) then raise exception 'Finance access denied' using errcode='42501';end if;
 if m.status<>'pending' or p_approve is null or p_note is null or char_length(trim(p_note)) not between 3 and 400 then return false;end if;
 update proguard_private.bank_matches set status=case when p_approve then 'verified' else 'rejected' end,reviewed_by=auth.uid(),reviewed_at=clock_timestamp(),review_note=trim(p_note) where id=m.id;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),m.id,'bank_match',case when p_approve then 'verified' else 'rejected' end);return true;
end; $$;
revoke all on function proguard_private.review_bank_match(uuid,boolean,text) from public,anon,authenticated,service_role;
grant execute on function proguard_private.review_bank_match(uuid,boolean,text) to authenticated;
create function public.review_bank_match(p_id uuid,p_approve boolean,p_note text) returns boolean language sql security invoker set search_path='' as $$ select proguard_private.review_bank_match(p_id,p_approve,p_note); $$;
revoke all on function public.review_bank_match(uuid,boolean,text) from public,anon,authenticated,service_role;
grant execute on function public.review_bank_match(uuid,boolean,text) to authenticated;
create function proguard_private.staff_bank_reconciliation() returns jsonb language plpgsql stable security definer set search_path='' as $$ 
begin
 if auth.uid() is null or not exists(select 1 from public.departments d where public.can_access_finance(d.id)) then raise exception 'Finance access denied' using errcode='42501';end if;
 return jsonb_build_object('lines',(select coalesce(jsonb_agg(to_jsonb(x) order by x.posted_on desc),'[]'::jsonb) from (select l.id,l.department_id,l.account_ref,l.external_ref,l.posted_on,l.direction,l.amount_minor::text amount_minor,m.id match_id,m.status,m.movement_id,m.created_by=auth.uid() own_request from proguard_private.bank_statement_lines l left join proguard_private.bank_matches m on m.line_id=l.id and m.status in ('pending','verified') where public.can_access_finance(l.department_id) order by l.posted_on desc,l.id limit 200)x),
 'movements',(select coalesce(jsonb_agg(to_jsonb(x) order by x.settlement_date desc),'[]'::jsonb) from (select c.id,c.department_id,c.direction,c.amount_minor::text amount_minor,c.settlement_date,o.description from public.finance_cash_movements c join public.finance_obligations o on o.id=c.obligation_id where public.can_access_finance(c.department_id) and not exists(select 1 from proguard_private.bank_matches m where m.movement_id=c.id and m.status in ('pending','verified')) order by c.settlement_date desc,c.id limit 500)x));
end; $$;
revoke all on function proguard_private.staff_bank_reconciliation() from public,anon,authenticated,service_role;
grant execute on function proguard_private.staff_bank_reconciliation() to authenticated;
create function public.staff_bank_reconciliation() returns jsonb language sql stable security invoker set search_path='' as $$ select proguard_private.staff_bank_reconciliation(); $$;
revoke all on function public.staff_bank_reconciliation() from public,anon,authenticated,service_role;
grant execute on function public.staff_bank_reconciliation() to authenticated;
