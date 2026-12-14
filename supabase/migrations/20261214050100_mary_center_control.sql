-- M08 / M19. Explicit controls do not grant consent, enable channels or approve sends.
begin;
set local lock_timeout='3s';

create table proguard_private.mary_center_control (
 singleton boolean primary key default true check (singleton),
 paused boolean not null default false,
 reminders boolean not null default true,
 tone text not null default 'warm' check(tone in ('warm','direct','formal')),
 version bigint not null default 1
);
insert into proguard_private.mary_center_control default values;

-- Store no transcript, evidence, preference value or free-form note in this log.
create table proguard_private.mary_center_actions (
 actor_id uuid not null,
 request_id uuid not null,
 thread_id uuid references proguard_private.mary_threads(id),
 verb text not null,
 from_owner uuid,
 to_owner uuid,
 signature bytea not null,
 occurred_at timestamptz not null default clock_timestamp(),
 primary key(actor_id,request_id)
);
alter table proguard_private.mary_center_control enable row level security;
alter table proguard_private.mary_center_actions enable row level security;
revoke all on proguard_private.mary_center_control, proguard_private.mary_center_actions
 from public,anon,authenticated,service_role;
create index mary_center_action_idx on proguard_private.mary_center_actions(occurred_at desc);
create index mary_center_case_idx on proguard_private.mary_handoff_cases(thread_id,updated_at desc)
 where state in ('pending','owned');
create index mary_center_threads_by_dept on proguard_private.mary_threads(department_id,updated_at desc);
create index mary_center_messages on proguard_private.meta_outbound(thread_id,created_at desc);

-- Replace the permissive checks used by the isolated dispatcher before the UI exists.
create or replace function proguard_private.mary_global_enabled() returns boolean
language sql stable set search_path='' as $$
 select coalesce((select not paused from proguard_private.mary_center_control where singleton),false)
$$;
create or replace function proguard_private.mary_reminders_enabled() returns boolean
language sql stable set search_path='' as $$
 select coalesce((select not paused and reminders from proguard_private.mary_center_control where singleton),false)
$$;
create function proguard_private.mary_center_tone() returns text
language sql stable set search_path='' as $$
 select tone from proguard_private.mary_center_control where singleton
$$;
revoke all on function proguard_private.mary_global_enabled(),proguard_private.mary_reminders_enabled(),
 proguard_private.mary_center_tone() from public,anon,authenticated,service_role;

-- Highest-risk cues always suspend automation, even if a different topic was inferred.
-- Existing review-only handoff trigger creates the case for an unowned thread.
create function proguard_private.mary_center_escalation() returns trigger
language plpgsql security definer set search_path='' as $$
declare
 t proguard_private.mary_threads%rowtype;
 body text;
 reason text;
begin
 select * into t from proguard_private.mary_threads where id=new.thread_id for update;
 select translate(lower(coalesce(case when i.message_kind='audio' then proguard_private.mary_audio_text(i.id) else i.message_text end,'')),
   'áàâãäéèêëíìîïóòôõöúùûüç','aaaaaeeeeiiiiooooouuuuc')
 into body from proguard_private.channel_inbox i
 where i.id=new.inbox_id and (i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref,i.department_id)
   =(t.channel,t.account_ref,t.recipient_ref,t.sender_ref,t.department_id);
 if not found then return new; end if;
 if body ~ '(emergencia|acidente|afogando|afogamento|socorro|urgente|resgate|emergency|incendio|naufrag)' then
   reason:='safety';
 elsif body ~ '(reclama|insatisfeit|pessim[oa]|muito ruim|cobranca indevida|complaint)' then
   reason:='complaint';
 elsif new.intent='human_handoff' or body ~ '(atendente|falar com (alguem|uma? pessoa|uma? responsavel)|falar com (o |a )?gerente|[a-z]*human[oa]|human agent)' then
   reason:='human';
 elsif (new.intent='unknown' and new.draft is null or body ~ '(nao entendi|nao compreendi|voce nao entende|de novo nao)')
    and exists (
       select 1 from proguard_private.mary_inbound_drafts d
       join proguard_private.channel_inbox i on i.id=d.inbox_id
       where d.thread_id=t.id and d.created_at>=now()-interval '30 minutes'
        and (d.intent='unknown' and d.draft is null or lower(i.message_text) ~ '(n[aã]o entendi|n[aã]o compreendi|voc[eê] n[aã]o entende|de novo n[aã]o)')
        and not exists(select 1 from proguard_private.mary_thread_events e
          where e.thread_id=t.id and e.action='resume' and e.created_at>=d.created_at)
    ) then
   reason:='confusion';
 end if;
 if reason is not null then
   new.intent:='human_handoff';
   new.reason:='center_'||reason;
   new.draft:=null;
   new.knowledge_id:=null;
   -- Urgent messages arriving during an existing takeover still require resolution.
   if t.state='human_owned' then
     insert into proguard_private.mary_handoff_cases(inbox_id,thread_id,department_id,intent,priority)
     values(new.inbox_id,t.id,t.department_id,new.intent,'priority') on conflict(inbox_id) do nothing;
   end if;
 end if;
 return new;
end; $$;

-- Keep both the existing Inbox actions and Mary AI under the same suspension rule.
create function proguard_private.mary_center_guard() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 if old.state='human_owned' and new.state='review_only' and exists (
   select 1 from proguard_private.mary_handoff_cases h
   where h.thread_id=new.id and h.state in ('pending','owned')
 ) then
   raise exception 'Resolve active handoffs before resume' using errcode='23514';
 end if;
 return new;
end; $$;

revoke all on function proguard_private.mary_center_escalation(),proguard_private.mary_center_guard()
 from public,anon,authenticated,service_role;
create trigger mary_center_escalation before insert on proguard_private.mary_inbound_drafts
 for each row execute function proguard_private.mary_center_escalation();
create trigger mary_center_owner before update of state on proguard_private.mary_threads
 for each row execute function proguard_private.mary_center_guard();

-- Opaque concurrency token, including activity from the legacy Inbox.
create function proguard_private.mary_center_version(p_thread uuid) returns text
language sql stable set search_path='' as $$
 select md5(jsonb_build_array(t.state,t.owner_id,extract(epoch from t.updated_at),
    (select jsonb_agg(jsonb_build_array(c.id,c.state,c.owner_id,extract(epoch from c.updated_at)) order by c.id)
     from proguard_private.mary_handoff_cases c where c.thread_id=t.id and c.state in ('pending','owned')),
    (select jsonb_build_array(l.id,l.state,l.customer_id) from proguard_private.mary_customer_links l
      where l.thread_id=t.id and l.state in ('pending','verified','shared')),
    (select s.revision from proguard_private.mary_delivery_subscriptions s where s.thread_id=t.id),
    (select d.inbox_id from proguard_private.mary_inbound_drafts d where d.thread_id=t.id
      order by d.created_at desc,d.inbox_id desc limit 1)
   )::text) from proguard_private.mary_threads t where t.id=p_thread
$$;
revoke all on function proguard_private.mary_center_version(uuid) from public,anon,authenticated,service_role;

-- Idempotent, authenticated decision execution. All writes, case transitions and audit
-- share one transaction. A change of scope or owner forces the client to refresh.
create function proguard_private.mary_center_decide(
 p_verb text,p_thread uuid,p_version text,p_request uuid,p_input jsonb
) returns boolean language plpgsql security definer set search_path='' as $$
declare
 actor uuid:=auth.uid();
 staff_role text:=proguard_private.mary_core_role();
 cfg proguard_private.mary_center_control%rowtype;
 t proguard_private.mary_threads%rowtype;
 c proguard_private.mary_handoff_cases%rowtype;
 manager boolean;
 open_cases boolean;
 target uuid;
 sig bytea;
 prior bytea;
 subject uuid;
begin
 if actor is null or staff_role is null or staff_role not in ('manager','admin','operator') then
   raise exception 'Staff scope required' using errcode='42501';
 end if;
 if p_request is null or p_version is null or length(p_version) not between 1 and 64 or
   jsonb_typeof(p_input) is distinct from 'object' or octet_length(p_input::text)>4096 or
   p_verb is null or p_verb not in ('pause','unpause','reminders_off','reminders_on','tone','take','transfer','resolve','resume','memory','subscription')
 then raise exception 'Invalid center decision' using errcode='22023'; end if;

 if p_verb in ('pause','unpause','reminders_off','reminders_on','tone') then
   if p_thread is not null or staff_role<>'admin' then raise exception 'Admin MFA required' using errcode='42501'; end if;
   select * into strict cfg from proguard_private.mary_center_control where singleton for update;
 else
   select * into t from proguard_private.mary_threads where id=p_thread and public.can_access_crm(department_id) for update;
   if not found then raise exception 'Outside assigned department' using errcode='42501'; end if;
   manager:=public.can_manage_catalog(t.department_id);
   -- Never wait on the reverse lock order of the original case-resolution RPC.
   perform 1 from proguard_private.mary_handoff_cases h where h.thread_id=t.id and h.state in ('pending','owned') for update nowait;
   open_cases:=found;
   if (open_cases or p_verb in ('transfer','resolve','subscription')) and p_verb<>'memory' and not manager then
      raise exception 'Manager MFA required' using errcode='42501';
   end if;
 end if;

 sig:=sha256(convert_to(jsonb_build_array(p_verb,p_thread,p_version,p_input)::text,'UTF8'));
 insert into proguard_private.mary_center_actions(actor_id,request_id,thread_id,verb,signature)
 values(actor,p_request,p_thread,p_verb,sig) on conflict(actor_id,request_id) do nothing;
 if not found then
   select signature into prior from proguard_private.mary_center_actions where actor_id=actor and request_id=p_request;
   if sig is distinct from prior then raise exception 'Request conflict' using errcode='23505'; end if;
   return true;
 end if;
 if p_thread is null then
   if p_version<>cfg.version::text then raise exception 'Settings changed' using errcode='40001'; end if;
   if p_verb='tone' and coalesce(p_input->>'tone','') not in ('warm','direct','formal') then
      raise exception 'Invalid tone' using errcode='22023';
   end if;
   update proguard_private.mary_center_control set
      paused=case p_verb when 'pause' then true when 'unpause' then false else cfg.paused end,
      reminders=case p_verb when 'reminders_off' then false when 'reminders_on' then true else cfg.reminders end,
      tone=case p_verb when 'tone' then p_input->>'tone' else cfg.tone end,
      version=version+1 where singleton;
   if p_verb='pause' then perform proguard_private.cancel_mary_dispatch(null,'paused');
   elsif p_verb='reminders_off' then perform proguard_private.cancel_mary_dispatch(null,'reminders_paused');
   end if;
 else
   if p_version is distinct from proguard_private.mary_center_version(t.id) then
     raise exception 'Thread changed' using errcode='40001';
   end if;
   if p_verb='take' then
     if t.owner_id is not null and t.owner_id<>actor then
       raise exception 'Already assigned' using errcode='23514';
     end if;
     if exists(select 1 from proguard_private.mary_handoff_cases h where h.thread_id=t.id and h.state='owned' and h.owner_id<>actor) then
       raise exception 'Case owner changed' using errcode='23514';
     end if;
     perform proguard_private.change_mary_thread(t.id,'takeover');
     for c in select * from proguard_private.mary_handoff_cases where thread_id=t.id and state='pending' loop
       if not proguard_private.act_handoff_case(c.id,'take',null) then raise exception 'Case changed' using errcode='23514'; end if;
     end loop;
   elsif p_verb='transfer' then
     target:=(p_input->>'target')::uuid;
     if t.state<>'human_owned' or target is null or target=t.owner_id or not exists (
       select 1 from public.memberships m where m.user_id=target and m.active and
       (m.role='admin' or (m.department_id=t.department_id and (m.role='manager' or (not open_cases and m.role='operator'))))
       for share
     ) then raise exception 'Invalid transfer' using errcode='42501'; end if;
     update proguard_private.mary_center_actions set from_owner=t.owner_id,to_owner=target
       where actor_id=actor and request_id=p_request;
     update proguard_private.mary_threads set owner_id=target,updated_at=clock_timestamp() where id=t.id;
     update proguard_private.mary_handoff_cases set owner_id=target,state='owned',updated_at=clock_timestamp()
       where thread_id=t.id and state in ('pending','owned');
   elsif p_verb='resolve' then
     if not exists (select 1 from proguard_private.mary_handoff_cases h where h.thread_id=t.id and h.id=(p_input->>'case')::uuid and h.owner_id=actor and h.state='owned')
       or p_input->'confirmed' is distinct from 'true'::jsonb or jsonb_typeof(p_input->'note') is distinct from 'string'
     then raise exception 'Explicit review required' using errcode='42501'; end if;
     if not proguard_private.act_handoff_case((p_input->>'case')::uuid,'resolve',p_input->>'note') then
        raise exception 'Unable to resolve case' using errcode='23514';
     end if;
   elsif p_verb='resume' then
     if t.state<>'human_owned' or open_cases or (t.owner_id<>actor and not manager) then
       raise exception 'Resume not allowed' using errcode='23514';
     end if;
     perform proguard_private.change_mary_thread(t.id,'resume');
   elsif p_verb='subscription' and p_input->'categories'='[]'::jsonb then
     -- Stopping reminders must still work after a link or consent expires.
     perform public.mary_delivery_subscription(t.id,array[]::text[],null,null,null,null);
   else
     select l.customer_id into subject from proguard_private.mary_customer_links l join public.customers u
       on u.id=l.customer_id and u.department_id=t.department_id and u.archived_at is null
       where l.thread_id=t.id and l.state='verified' and l.closed_at is null and l.expires_at>clock_timestamp()
       and not exists(select 1 from proguard_private.mary_privacy_requests x where x.customer_id=u.id and x.kind in ('restriction','deletion','anonymization'))
       for share of l;
     if subject is null or subject is distinct from (p_input->>'customer')::uuid then
       raise exception 'Recheck customer identity' using errcode='42501';
     end if;
     if p_verb='memory' then
       if p_input->>'field' is null or not p_input?'value' or jsonb_typeof(p_input->'value') not in ('string','null')
        or jsonb_typeof(p_input->'evidence') is distinct from 'string' or (p_input->>'days') is null then
         raise exception 'Invalid preference request' using errcode='22023';
       end if;
       perform proguard_private.mary_memory_lock_customer(subject);
       if coalesce((select p.confirmed_at from proguard_private.mary_customer_preferences p where p.customer_id=subject and p.field=p_input->>'field' and p.expires_at>clock_timestamp()),'-infinity'::timestamptz)
         is distinct from coalesce((p_input->>'previous')::timestamptz,'-infinity'::timestamptz) then
         raise exception 'Memory changed' using errcode='40001';
       end if;
       if not proguard_private.mary_memory_write(subject,p_input->>'field',p_input->>'value',p_input->>'evidence',(p_input->>'days')::int) then
         raise exception 'Memory not updated' using errcode='23514';
       end if;
     elsif p_verb='subscription' then
       if jsonb_typeof(p_input->'categories') is distinct from 'array' or jsonb_typeof(p_input->'evidence') is distinct from 'string'
         or jsonb_array_length(p_input->'categories')>7 then raise exception 'Invalid subscription request' using errcode='22023'; end if;
       perform public.mary_delivery_subscription(t.id,array(select jsonb_array_elements_text(p_input->'categories')),
         (p_input->>'expires')::timestamptz,p_input->>'evidence',(p_input->>'from')::int,(p_input->>'until')::int);
     end if;
   end if;
   -- Invalidate stale forms, including a rapid reassignment or preferences change.
   update proguard_private.mary_threads set updated_at=clock_timestamp() where id=t.id;
 end if;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation)
 values(actor,coalesce(p_thread,p_request),'mary_center',p_verb);
 return true;
end; $$;
create function public.mary_center_decide(p_verb text,p_thread uuid,p_version text,p_request uuid,p_input jsonb)
returns boolean language sql security invoker set search_path='' as $$
 select proguard_private.mary_center_decide(p_verb,p_thread,p_version,p_request,p_input)
$$;
revoke all on function public.mary_center_decide(text,uuid,text,uuid,jsonb),
 proguard_private.mary_center_decide(text,uuid,text,uuid,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.mary_center_decide(text,uuid,text,uuid,jsonb),
 proguard_private.mary_center_decide(text,uuid,text,uuid,jsonb) to authenticated;
commit;
