-- Preserve all existing rows. The previous actor-only key evicted other tabs.
begin;
set local lock_timeout = '3s';
alter table proguard_private.mary_core_context
  drop constraint mary_core_context_pkey,
  add primary key (actor_id,thread_id);
create index mary_context_expiry on proguard_private.mary_core_context(updated_at);
create or replace function proguard_private.remember_mary_context(p_thread uuid,p_intent text,p_period text) returns boolean language plpgsql security definer set search_path='' as $$
declare r text:=proguard_private.mary_core_role();
begin
 if r is null or auth.uid() is null or not proguard_private.mary_core_intent_allowed(r,p_intent) then raise exception 'Mary access denied' using errcode='42501';end if;
 if p_thread is null or p_intent is null or p_period is null or p_period not in ('today','yesterday','tomorrow','last7','last30','last90','next7','next30') then raise exception 'Invalid context' using errcode='22023';end if;
 insert into proguard_private.mary_core_context(actor_id,thread_id,intent,period) values(auth.uid(),p_thread,p_intent,p_period)
 on conflict(actor_id,thread_id) do update set intent=excluded.intent,period=excluded.period,updated_at=clock_timestamp();
 return true;
end; $$;
commit;
