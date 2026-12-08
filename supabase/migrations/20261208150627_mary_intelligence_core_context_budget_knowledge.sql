-- Sprint 21: minimal context, bounded provider budget and reviewed external knowledge.
create table proguard_private.mary_core_context (
 actor_id uuid primary key references auth.users(id) on delete cascade,
 thread_id uuid not null,
 intent text not null check(intent in ('bookings','tasks','obligations','finance_drafts','verified_cash','none')),
 period text not null check(period in ('today','yesterday','tomorrow','last7','last30','last90','next7','next30')),
 updated_at timestamptz not null default now()
);
alter table proguard_private.mary_core_context enable row level security;
revoke all on proguard_private.mary_core_context from public,anon,authenticated,service_role;
create table proguard_private.mary_model_daily_budget (
 day date primary key,
 calls integer not null check(calls between 1 and 100)
);
alter table proguard_private.mary_model_daily_budget enable row level security;
revoke all on proguard_private.mary_model_daily_budget from public,anon,authenticated,service_role;
create function proguard_private.mary_core_role() returns text language sql stable security definer set search_path='' as $$
 select m.role from public.memberships m where m.user_id=(select auth.uid()) and m.active and (m.role='operator' or (m.role in ('admin','manager','finance') and (select auth.jwt()->>'aal')='aal2'));
$$;
revoke all on function proguard_private.mary_core_role() from public,anon,authenticated,service_role;
create function proguard_private.mary_core_intent_allowed(p_role text,p_intent text) returns boolean language sql immutable set search_path='' as $$
 select coalesce(p_intent='none' or (p_intent in ('bookings','tasks') and p_role in ('admin','manager','operator')) or (p_intent in ('obligations','finance_drafts','verified_cash') and p_role in ('admin','finance')),false);
$$;
revoke all on function proguard_private.mary_core_intent_allowed(text,text) from public,anon,authenticated,service_role;
create function proguard_private.remember_mary_context(p_thread uuid,p_intent text,p_period text) returns boolean language plpgsql security definer set search_path='' as $$
declare r text:=proguard_private.mary_core_role();
begin
 if r is null or auth.uid() is null or not proguard_private.mary_core_intent_allowed(r,p_intent) then raise exception 'Mary access denied' using errcode='42501';end if;
 if p_thread is null or p_intent is null or p_period is null or p_period not in ('today','yesterday','tomorrow','last7','last30','last90','next7','next30') then raise exception 'Invalid context' using errcode='22023';end if;
 insert into proguard_private.mary_core_context(actor_id,thread_id,intent,period) values(auth.uid(),p_thread,p_intent,p_period)
 on conflict(actor_id) do update set thread_id=excluded.thread_id,intent=excluded.intent,period=excluded.period,updated_at=clock_timestamp();
 return true;
end; $$;
revoke all on function proguard_private.remember_mary_context(uuid,text,text) from public,anon,authenticated,service_role;
grant execute on function proguard_private.remember_mary_context(uuid,text,text) to authenticated;
create function public.remember_mary_context(p_thread uuid,p_intent text,p_period text) returns boolean language sql security invoker set search_path='' as $$ select proguard_private.remember_mary_context(p_thread,p_intent,p_period); $$;
revoke all on function public.remember_mary_context(uuid,text,text) from public,anon,authenticated,service_role;
grant execute on function public.remember_mary_context(uuid,text,text) to authenticated;
create function proguard_private.read_mary_context(p_thread uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare r text:=proguard_private.mary_core_role(); c proguard_private.mary_core_context%rowtype;
begin
 if r is null or auth.uid() is null then raise exception 'Mary access denied' using errcode='42501';end if;
 select * into c from proguard_private.mary_core_context where actor_id=auth.uid() and thread_id=p_thread and updated_at>now()-interval '30 minutes';
 if not found or c.intent='none' or not proguard_private.mary_core_intent_allowed(r,c.intent) then return null;end if;
 return jsonb_build_object('intent',c.intent,'period',c.period);
end; $$;
revoke all on function proguard_private.read_mary_context(uuid) from public,anon,authenticated,service_role;
grant execute on function proguard_private.read_mary_context(uuid) to authenticated;
create function public.read_mary_context(p_thread uuid) returns jsonb language sql stable security invoker set search_path='' as $$ select proguard_private.read_mary_context(p_thread); $$;
revoke all on function public.read_mary_context(uuid) from public,anon,authenticated,service_role;
grant execute on function public.read_mary_context(uuid) to authenticated;
-- The provider quota is global per dev database and reserved before a request. Failed calls count.
create function proguard_private.reserve_mary_model_call(p_limit integer) returns boolean language plpgsql security definer set search_path='' as $$
declare n integer; d date:=(clock_timestamp() at time zone 'America/Fortaleza')::date;
begin
 if auth.uid() is null or proguard_private.mary_core_role() is null then raise exception 'Mary access denied' using errcode='42501';end if;
 if p_limit is null or p_limit not between 1 and 100 then raise exception 'Invalid limit' using errcode='22023';end if;
 insert into proguard_private.mary_model_daily_budget(day,calls) values(d,1)
 on conflict(day) do update set calls=proguard_private.mary_model_daily_budget.calls+1 where proguard_private.mary_model_daily_budget.calls<p_limit returning calls into n;
 return n is not null;
end; $$;
revoke all on function proguard_private.reserve_mary_model_call(integer) from public,anon,authenticated,service_role;
grant execute on function proguard_private.reserve_mary_model_call(integer) to authenticated;
create function public.reserve_mary_model_call(p_limit integer) returns boolean language sql security invoker set search_path='' as $$ select proguard_private.reserve_mary_model_call(p_limit); $$;
revoke all on function public.reserve_mary_model_call(integer) from public,anon,authenticated,service_role;
grant execute on function public.reserve_mary_model_call(integer) to authenticated;
-- Audience is fixed at creation, independently reviewed by existing publication workflow.
alter table public.mary_knowledge add column audience text not null default 'internal' check(audience in ('internal','external_review'));
grant insert(audience) on public.mary_knowledge to authenticated;
alter table proguard_private.mary_inbound_drafts add column knowledge_id uuid references public.mary_knowledge(id);
create index mary_external_knowledge_idx on public.mary_knowledge(department_id,status,audience);
-- Conservative FAQ lookup: unique exact question title in the same department, published external-review only.
create function proguard_private.mary_external_faq(p_department uuid,p_question text)
returns table(id uuid,answer text) language sql stable security invoker set search_path='' as $$
 with matches as (
 select k.id,k.answer from public.mary_knowledge k
 where k.department_id=p_department and k.status='published' and k.audience='external_review'
 and char_length(trim(p_question)) between 3 and 160 and char_length(k.answer)<=2000
 and regexp_replace(lower(trim(k.title)),'[?.! ]+$','')=regexp_replace(lower(trim(p_question)),'[?.! ]+$','')
 ) select m.id,m.answer from matches m where (select count(*) from matches)=1;
$$;
revoke all on function proguard_private.mary_external_faq(uuid,text) from public,anon,authenticated,service_role;
create or replace function proguard_private.process_mary_inbound(p_limit integer default 20) returns integer language plpgsql security definer set search_path='' as $$
declare i proguard_private.channel_inbox%rowtype; t proguard_private.mary_threads%rowtype; p record; faq record; k uuid; n integer:=0;
begin
 if (select auth.jwt()->>'role') is distinct from 'service_role' then raise exception 'Worker access denied' using errcode='42501';end if;
 if p_limit is null or p_limit not between 1 and 50 then raise exception 'Invalid batch size' using errcode='22023';end if;
 for i in select q.* from proguard_private.channel_inbox q join proguard_private.meta_channel_accounts a on a.channel=q.channel and a.provider_account_id=q.provider_account_id and a.provider_recipient_id=q.provider_recipient_id and a.department_id=q.department_id and a.active
 where q.status='queued' and q.sender_ref is not null and q.message_kind is not null
 order by q.received_at,q.id limit p_limit for update of q skip locked loop
  insert into proguard_private.mary_threads(department_id,channel,account_ref,recipient_ref,sender_ref)
  values(i.department_id,i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref)
  on conflict(department_id,channel,account_ref,recipient_ref,sender_ref) do update set updated_at=now()
  returning * into t;
  select * into p from proguard_private.mary_triage(i.message_kind,i.message_text,t.state);
  k:=null;
  if p.intent in ('unknown','customer_support') and i.message_kind='text' and t.state='review_only'
    and lower(coalesce(i.message_text,'')) !~ '(receita|dinheiro|banc|contabil|sal[aá]rio|conta|cart[aã]o|credito|cr[eé]dito|transfer|comiss|custo|margem|document|dados|telefone|email|e-mail|pre[cç]o|valor|tarifa|dispon|confirm|payment|account|balance|price|cost|salary|data|credit|card|rate|availab)' then
   select * into faq from proguard_private.mary_external_faq(i.department_id,i.message_text);
   if found then k:=faq.id;p.intent:='customer_support';p.reason:='approved_external_faq';p.draft:=faq.answer;end if;
  end if;
  insert into proguard_private.mary_inbound_drafts(inbox_id,thread_id,intent,reason,draft,knowledge_id)
  values(i.id,t.id,p.intent,p.reason,p.draft,k) on conflict(inbox_id) do nothing;
  update proguard_private.channel_inbox set status='review_required' where id=i.id;
  n:=n+1;
 end loop;
 return n;
end; $$;
-- Withdrawn FAQs and drafts superseded by human takeover never reappear.
create or replace function proguard_private.staff_mary_triage() returns table(inbox_id uuid,thread_id uuid,intent text,reason text,draft text,thread_state text,owned_by_me boolean,created_at timestamptz)
language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null then raise exception 'Access denied' using errcode='42501';end if;
 return query select d.inbox_id,t.id,d.intent,d.reason,case when t.state='review_only'
 and not exists(select 1 from proguard_private.mary_thread_events e where e.thread_id=t.id and e.action='takeover' and e.created_at>=d.created_at)
 and (d.knowledge_id is null or exists(select 1 from public.mary_knowledge k where k.id=d.knowledge_id and k.status='published' and k.audience='external_review' and k.department_id=t.department_id))
 then d.draft else null end,t.state,coalesce(t.owner_id=auth.uid(),false),d.created_at
 from proguard_private.mary_inbound_drafts d join proguard_private.mary_threads t on t.id=d.thread_id where public.can_access_crm(t.department_id) order by d.created_at desc,d.inbox_id limit 100;
end; $$;
create function proguard_private.prune_mary_core_metadata() returns void language plpgsql security invoker set search_path='' as $$
begin
 delete from proguard_private.mary_core_context where updated_at<now()-interval '1 day';
 delete from proguard_private.mary_model_daily_budget where day<(now() at time zone 'America/Fortaleza')::date-7;
end; $$;
revoke all on function proguard_private.prune_mary_core_metadata() from public,anon,authenticated,service_role;
