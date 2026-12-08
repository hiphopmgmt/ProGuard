CREATE OR REPLACE FUNCTION proguard_private.record_payment_checkout_event(p_event text, p_id uuid, p_session text, p_kind text, p_live boolean, p_amount bigint, p_intent text, p_paid_at timestamp with time zone)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ 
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
 if p_intent is null or p_intent !~ '^pi_[A-Za-z0-9]{1,200}$' or p_paid_at is null or p_paid_at>clock_timestamp() or p_paid_at<date_trunc('second',c.created_at) or (c.payment_intent is not null and c.payment_intent<>p_intent) then raise exception 'Invalid payment evidence' using errcode='23514';end if;
 update proguard_private.payment_checkouts set status='paid',session_id=p_session,payment_intent=p_intent,paid_at=coalesce(paid_at,p_paid_at),checkout_url=null,lease=null,lease_until=null where id=c.id;
 elsif c.status<>'paid' then update proguard_private.payment_checkouts set status='expired',session_id=p_session,checkout_url=null,lease=null,lease_until=null where id=c.id;end if;
 insert into proguard_private.payment_checkout_events(event_id,checkout_id,session_id,kind) values(p_event,c.id,p_session,p_kind);return true;
end; $function$
