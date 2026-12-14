-- A WhatsApp selection is a temporary invitation to review. It cannot itself
-- move a boat, reveal a balance, create a charge or certify fueling.
begin;
set local lock_timeout='3s';

create or replace function proguard_private.mary_owned_fleet(p_thread uuid)
returns jsonb language sql stable security invoker set search_path='' as $$
 select jsonb_agg(jsonb_build_object('id',v.id,'label',
   left(regexp_replace(v.name,'[[:cntrl:]*~_]+',' ','g'),80)
   ||' · final '||right(regexp_replace(v.registration,'[^a-zA-Z0-9]','','g'),4))
   order by lower(v.name),v.id)
 from proguard_private.mary_threads t
 join proguard_private.nautical_vessels v on v.department_id=t.department_id
 where t.id=p_thread and t.channel='whatsapp'
   and proguard_private.mary_vessel_access(t.id,v.id,'launch')
$$;
revoke all on function proguard_private.mary_owned_fleet(uuid) from public,anon,authenticated,service_role;

-- An approved department rule may shorten the existing 15-minute selection
-- window. Never assign the illustrative 10-minute policy to all customers.
create table proguard_private.mary_launch_windows(
 department_id uuid primary key references public.departments(id),
 version bigint not null check(version>0),
 minutes integer not null check(minutes between 1 and 15),
 evidence_ref text not null check(char_length(trim(evidence_ref)) between 3 and 160),
 approved_by uuid not null references auth.users(id),
 updated_at timestamptz not null default clock_timestamp()
);
alter table proguard_private.mary_launch_windows enable row level security;
revoke all on proguard_private.mary_launch_windows from public,anon,authenticated,service_role;
alter table proguard_private.mary_contextual_turns
 add column launch_expires_at timestamptz,
 add column launch_root_id uuid,
 add column launch_link_id uuid references proguard_private.mary_customer_links(id),
 add column launch_owner_id uuid references public.customers(id);
create index mary_live_selections on proguard_private.mary_contextual_turns(launch_expires_at,thread_id)
 where launch_vessel is not null;
create index mary_selection_link on proguard_private.mary_contextual_turns(launch_link_id)
 where launch_link_id is not null;
create index mary_selection_owner on proguard_private.mary_contextual_turns(launch_owner_id)
 where launch_owner_id is not null;

create function proguard_private.mary_stamp_launch_selection()
returns trigger language plpgsql security invoker set search_path='' as $$
declare
  customer uuid;
  deadline timestamptz;
  last_choice proguard_private.mary_contextual_turns%rowtype;
  current_text text;
begin
  customer:=proguard_private.mary_verified_customer(new.thread_id);
  select l.id,least(l.expires_at,new.event_at+make_interval(mins=>coalesce(w.minutes,15))),
      coalesce(i.message_text,'')
   into new.launch_link_id,deadline,current_text
   from proguard_private.mary_threads t
   join proguard_private.channel_inbox i on i.id=new.inbox_id
    and (i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref,i.department_id)
     =(t.channel,t.account_ref,t.recipient_ref,t.sender_ref,t.department_id)
   join proguard_private.mary_customer_links l on l.thread_id=t.id and l.state='verified' and l.customer_id=customer
   left join proguard_private.mary_launch_windows w on w.department_id=t.department_id
   where t.id=new.thread_id and t.channel='whatsapp' and i.provider_event_at=new.event_at
     and l.verified_at<=new.event_at and new.event_at<=clock_timestamp()+interval '5 seconds';
  if not found or new.launch_fingerprint is distinct from md5(proguard_private.mary_owned_fleet(new.thread_id)::text) then
    new.launch_expires_at:=null;
    return new;
  end if;
  if new.launch_vessel is not null then
    select owner_id into new.launch_owner_id from proguard_private.nautical_vessels
     where id=new.launch_vessel and proguard_private.mary_vessel_access(new.thread_id,id,'launch');
    if not found then return new; end if;
  end if;
  -- Pagination, a short date reply and a selected option never silently
  -- renew an expired review. A new explicit request starts a fresh window.
  if proguard_private.mary_operational_intent(proguard_private.mary_public_question_normalize(current_text)) is distinct from 'launch' then
    select * into last_choice from proguard_private.mary_contextual_turns c
      where c.thread_id=new.thread_id and c.event_at<=new.event_at
      order by c.event_at desc,c.created_at desc limit 1;
    if found and last_choice.launch_fingerprint is not null then
      if last_choice.launch_link_id is distinct from new.launch_link_id
          or last_choice.launch_expires_at is null then return new; end if;
      deadline:=least(deadline,last_choice.launch_expires_at);
      if last_choice.launch_vessel=new.launch_vessel and last_choice.launch_fingerprint=new.launch_fingerprint then
        new.launch_root_id:=coalesce(last_choice.launch_root_id,last_choice.inbox_id);
      end if;
    end if;
  end if;
  new.launch_expires_at:=deadline;
  return new;
end; $$;
revoke all on function proguard_private.mary_stamp_launch_selection() from public,anon,authenticated,service_role;
create trigger mary_stamp_launch_selection before insert on proguard_private.mary_contextual_turns
 for each row when (new.topic='launch' and new.launch_fingerprint is not null)
 execute function proguard_private.mary_stamp_launch_selection();

-- Both reminders and launch confirmation use the same invalidation checks.
-- Return a past deadline on expiry, NULL on invalidation or consumption.
create function proguard_private.mary_launch_deadline(p_inbox uuid)
returns timestamptz language sql stable security invoker set search_path='' as $$
 select least(c.launch_expires_at,l.expires_at,c.event_at+make_interval(mins=>coalesce(w.minutes,15)))
 from proguard_private.mary_contextual_turns c
 join proguard_private.mary_threads t on t.id=c.thread_id and t.state='review_only'
 join proguard_private.mary_customer_links l on l.thread_id=t.id and l.id=c.launch_link_id
   and l.state='verified' and l.customer_id=proguard_private.mary_verified_customer(t.id)
 left join proguard_private.mary_launch_windows w on w.department_id=t.department_id
 where c.inbox_id=p_inbox and c.topic='launch' and c.launch_expires_at is not null and c.launch_root_id is null
   and c.launch_fingerprint=md5(proguard_private.mary_owned_fleet(c.thread_id)::text)
   and (c.launch_vessel is null or exists (
     select from proguard_private.nautical_vessels v where v.id=c.launch_vessel and v.owner_id=c.launch_owner_id
       and proguard_private.mary_vessel_access(c.thread_id,v.id,'launch')
       and not exists(select from proguard_private.nautical_cycles cy where cy.vessel_id=v.id and cy.stage<>'returned')))
   and not exists(select from proguard_private.nautical_cycle_tasks x where x.selection_id=c.inbox_id)
   and not exists(select from proguard_private.mary_thread_events te where te.thread_id=t.id
        and te.action='takeover' and te.created_at>=c.event_at)
   and not exists(select from proguard_private.mary_contextual_turns newer where newer.thread_id=t.id
        and newer.topic='launch' and newer.launch_root_id is distinct from c.inbox_id
        and (newer.event_at,newer.created_at,newer.inbox_id)>(c.event_at,c.created_at,c.inbox_id))
$$;
revoke all on function proguard_private.mary_launch_deadline(uuid) from public,anon,authenticated,service_role;

-- A later answer must be explicitly reviewed by staff. Cancellations,
-- emergencies and handoffs invalidate the review instead of silently carrying
-- over the old choice. Never expose the raw message in the operation queue.
create function proguard_private.mary_launch_last_inbox(p_selection uuid)
returns uuid language sql stable security invoker set search_path='' as $$
 select latest.id
 from proguard_private.mary_contextual_turns c
 join proguard_private.mary_threads t on t.id=c.thread_id
 cross join lateral (
   select i.id,i.provider_event_at,i.message_text,i.message_kind
    from proguard_private.channel_inbox i
   where (i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref,i.department_id)
          =(t.channel,t.account_ref,t.recipient_ref,t.sender_ref,t.department_id)
     and i.provider_event_at>=c.event_at
    order by i.provider_event_at desc,i.received_at desc,i.id desc limit 1
 ) latest
 where c.inbox_id=p_selection and latest.provider_event_at<=statement_timestamp()+interval '5 seconds'
   and not exists (
     select from proguard_private.channel_inbox i
     where (i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref,i.department_id)
       =(t.channel,t.account_ref,t.recipient_ref,t.sender_ref,t.department_id) and i.provider_event_at>=c.event_at
       and proguard_private.mary_public_question_normalize(coalesce(i.message_text,''))<>'nao abastecer'
       and proguard_private.mary_public_question_normalize(coalesce(i.message_text,'')) ~
         '(^| )(nao|cancel[a-z]*|pare|parar|desist[a-z]*|atendente|urgente|emergencia|socorro|acidente|reclam[a-z]*|humano)($| )')
   and not exists(select from proguard_private.mary_handoff_cases h
     where h.thread_id=c.thread_id and h.state in ('pending','owned') and h.priority='priority')
$$;
revoke all on function proguard_private.mary_launch_last_inbox(uuid) from public,anon,authenticated,service_role;

-- Scope the web review queue to current CRM staff. Only an eligibility flag
-- is exposed here, never the customer's debts or the delegate's evidence.
create function proguard_private.mary_launch_reviews(p_thread uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null then raise exception 'Staff required' using errcode='42501';end if;
 return jsonb_build_object('pending',coalesce((
   select jsonb_agg(to_jsonb(x) order by x.expires_at) from (
    select c.inbox_id,c.thread_id,c.launch_vessel vessel_id,c.service_date,
       v.name,v.version,v.capacity,v.department_id,v.registration,
       proguard_private.mary_launch_last_inbox(c.inbox_id) reviewed_inbox,
       proguard_private.mary_launch_deadline(c.inbox_id) expires_at,
       proguard_private.mary_vessel_access(c.thread_id,v.id,'fuel') may_fuel,
       proguard_private.mary_finance_clearance(v.owner_id,v.department_id)='clear' cleared
      from proguard_private.mary_contextual_turns c
      join proguard_private.nautical_vessels v on v.id=c.launch_vessel
     where c.launch_expires_at>statement_timestamp() and (p_thread is null or c.thread_id=p_thread)
       and proguard_private.nautical_access(v.department_id)
       and proguard_private.mary_launch_deadline(c.inbox_id)>statement_timestamp()
       and proguard_private.mary_launch_last_inbox(c.inbox_id) is not null
     order by c.launch_expires_at limit 100
   ) x),'[]'::jsonb),
   'fuel',coalesce((
    select jsonb_agg(to_jsonb(x) order by x.planned_departure) from (
     select v.id vessel_id,v.name,v.version,v.registration,cy.id cycle_id,cy.planned_departure,
       l.fuel,l.fuel_liters,cy.stage
      from proguard_private.nautical_cycle_tasks l
      join proguard_private.nautical_cycles cy on cy.id=l.cycle_id
      join proguard_private.nautical_vessels v on v.id=cy.vessel_id
      join proguard_private.mary_contextual_turns c on c.inbox_id=l.selection_id
     where cy.stage in ('requested','preparing') and l.fuel<>'none' and l.fulfilled_at is null
       and (p_thread is null or c.thread_id=p_thread) and proguard_private.nautical_access(v.department_id)
     order by cy.planned_departure limit 100
    ) x),'[]'::jsonb),
   'windows',coalesce((
    select jsonb_agg(jsonb_build_object('department_id',d.id,'name',d.name,'version',coalesce(w.version,0),'minutes',w.minutes) order by d.name)
     from public.departments d left join proguard_private.mary_launch_windows w on w.department_id=d.id
     where proguard_private.nautical_dept(d.id) and public.can_manage_catalog(d.id)
   ),'[]'::jsonb));
end; $$;
create function public.mary_launch_reviews(p_thread uuid default null)
returns jsonb language sql stable security invoker set search_path='' as $$
 select proguard_private.mary_launch_reviews(p_thread)
$$;
revoke all on function public.mary_launch_reviews(uuid),proguard_private.mary_launch_reviews(uuid)
 from public,anon,authenticated,service_role;
grant execute on function public.mary_launch_reviews(uuid),proguard_private.mary_launch_reviews(uuid) to authenticated;

create function proguard_private.mary_launch_command(p_data jsonb,p_key uuid)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare
 t proguard_private.mary_threads%rowtype;
 v proguard_private.nautical_vessels%rowtype;
 c proguard_private.mary_contextual_turns%rowtype;
 departure timestamptz:=(p_data->>'planned_departure')::timestamptz;
 arrival timestamptz:=(p_data->>'planned_return')::timestamptz;
 occupancy integer:=(p_data->>'occupancy')::integer;
 fuel text:=p_data->>'fuel';
 requested_liters numeric:=(p_data->>'fuel_liters')::numeric;
 ticket jsonb; task uuid; moment timestamptz; cap numeric;
begin
 if exists(select from jsonb_object_keys(p_data) key where key not in
   ('inbox_id','thread_id','reviewed_inbox','vessel_id','version','planned_departure','planned_return',
    'occupancy','responsible','destination','fuel','fuel_liters','confirmed'))
   or p_data->'confirmed' is distinct from 'true'::jsonb
   or fuel is null or fuel not in ('none','full','liters')
   or (fuel='liters')<>(requested_liters is not null)
   or (requested_liters is not null and
       (requested_liters<=0 or requested_liters>100000 or requested_liters<>round(requested_liters,2)))
   or coalesce(p_data->>'planned_departure','') !~ 'T[0-9]{2}:[0-9]{2}.*(Z|[+-][0-9]{2}:[0-9]{2})$'
   or coalesce(p_data->>'planned_return','') !~ 'T[0-9]{2}:[0-9]{2}.*(Z|[+-][0-9]{2}:[0-9]{2})$'
   or departure is null or arrival is null or not isfinite(departure) or not isfinite(arrival)
   or departure<=clock_timestamp() or arrival<=departure or occupancy is null or occupancy<1
   or char_length(trim(coalesce(p_data->>'responsible',''))) not between 2 and 160
   or char_length(trim(coalesce(p_data->>'destination',''))) not between 2 and 240
   or jsonb_typeof(p_data->'responsible') is distinct from 'string'
   or jsonb_typeof(p_data->'destination') is distinct from 'string'
   or concat(p_data->>'responsible',p_data->>'destination')~'[[:cntrl:]]' then
     raise exception 'Check launch details' using errcode='22023';
 end if;
 select * into t from proguard_private.mary_threads where id=(p_data->>'thread_id')::uuid for update;
 if not found or not proguard_private.nautical_access(t.department_id) or t.state<>'review_only' then
   raise exception 'Review denied' using errcode='42501';
 end if;
 select * into c from proguard_private.mary_contextual_turns
   where inbox_id=(p_data->>'inbox_id')::uuid and thread_id=t.id and topic='launch'
     and launch_vessel=(p_data->>'vessel_id')::uuid for share;
 if not found or (c.service_date is not null and c.service_date<>(departure at time zone 'America/Fortaleza')::date) then
   raise exception 'Selection unavailable or day changed' using errcode='23514';
 end if;
 select * into v from proguard_private.nautical_vessels where id=c.launch_vessel and department_id=t.department_id for update;
 if not found or v.owner_id is distinct from c.launch_owner_id or v.version is distinct from (p_data->>'version')::bigint
   or v.capacity is null or occupancy>v.capacity then
   raise exception 'Selection or capacity changed' using errcode='23514';
 end if;
 perform 1 from proguard_private.mary_customer_links where id=c.launch_link_id for share;
 perform 1 from proguard_private.mary_vessel_delegations
   where vessel_id=v.id and delegate_link=c.launch_link_id and revoked_at is null for share;
 perform 1 from public.customers where id=v.owner_id and archived_at is null for share;
 if not found or proguard_private.mary_vessel_access(t.id,v.id,'launch') is not true
   or (fuel<>'none' and proguard_private.mary_vessel_access(t.id,v.id,'fuel') is not true) then
   raise exception 'Vessel or fuel permission revoked' using errcode='42501';
 end if;
 if fuel='liters' then
   if coalesce(v.technical_profile->>'fuel_tank_l','') ~ '^[0-9]+([.][0-9]+)?$' then
    cap:=(v.technical_profile->>'fuel_tank_l')::numeric;
   end if;
   if cap is null or v.fuel_liters is null or v.fuel_liters+requested_liters>cap then
     raise exception 'Fuel capacity unavailable or exceeded' using errcode='23514';
   end if;
 end if;
 if proguard_private.mary_finance_clearance(v.owner_id,v.department_id) is distinct from 'clear' then
   raise exception 'Account requires review' using errcode='23514';
 end if;
 moment:=proguard_private.mary_launch_deadline(c.inbox_id);
 if moment is null or moment<=clock_timestamp() or departure<=clock_timestamp()
   or (p_data->>'reviewed_inbox') is null or (p_data->>'reviewed_inbox')::uuid is distinct from proguard_private.mary_launch_last_inbox(c.inbox_id) then
   raise exception 'Selection expired or context changed' using errcode='23514';
 end if;
 ticket:=proguard_private.nautical_action('request',p_data-array['thread_id','inbox_id','reviewed_inbox','fuel','fuel_liters','confirmed'],p_key,'mary');
 update proguard_private.nautical_cycle_tasks l
   set selection_id=c.inbox_id,reviewed_inbox=(p_data->>'reviewed_inbox')::uuid,
       fuel=p_data->>'fuel',fuel_liters=requested_liters
   where l.cycle_id=(ticket->>'cycle_id')::uuid and l.selection_id is null
   returning task_id into task;
 if not found then raise exception 'Cycle already linked' using errcode='23505';end if;
 if fuel<>'none' then
   update public.operational_tasks set description=description||' Abastecimento solicitado · '||
     case when fuel='full' then 'completar tanque' else requested_liters::text||' L' end||'. Confira a autorização antes do serviço.'
    where id=task;
 end if;
 return ticket||jsonb_build_object('task_id',task);
end; $$;
revoke all on function proguard_private.mary_launch_command(jsonb,uuid) from public,anon,authenticated,service_role;

-- Recording the physical service is independent from charging for it.
create function proguard_private.mary_fuel_command(p_data jsonb,p_key uuid)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare
 v proguard_private.nautical_vessels%rowtype;
 c proguard_private.nautical_cycles%rowtype;
 l proguard_private.nautical_cycle_tasks%rowtype;
 observed numeric:=(p_data->>'meter_liters')::numeric;
 patch jsonb; ticket jsonb; evidence text:=trim(p_data->>'evidence');
begin
 if exists(select from jsonb_object_keys(p_data) key where key not in
     ('vessel_id','version','cycle_id','evidence','meter_liters','confirmed'))
   or p_data->'confirmed' is distinct from 'true'::jsonb or evidence is null
   or char_length(evidence) not between 3 and 160 or evidence~'[[:cntrl:]]' then
   raise exception 'Physical confirmation required' using errcode='22023';
 end if;
 select * into v from proguard_private.nautical_vessels where id=(p_data->>'vessel_id')::uuid for update;
 if not found or proguard_private.nautical_access(v.department_id) is not true then
   raise exception 'Staff required' using errcode='42501';
 end if;
 select * into c from proguard_private.nautical_cycles
  where id=(p_data->>'cycle_id')::uuid and vessel_id=v.id and stage='preparing' for update;
 if not found then raise exception 'Preparation required' using errcode='23514';end if;
 select * into l from proguard_private.nautical_cycle_tasks
   where cycle_id=c.id and fuel<>'none' and fulfilled_at is null for update;
 if not found or (l.fuel='liters' and (observed is null or v.fuel_liters is null
      or observed<>v.fuel_liters+l.fuel_liters))
   or (l.fuel='full' and observed is not null) then
   raise exception 'No matching fuel request or measured amount' using errcode='23514';
 end if;
 patch:=jsonb_build_object('vessel_id',v.id,'version',p_data->'version')||
   case when l.fuel='full' then jsonb_build_object('fuel_percent',100)
   else jsonb_build_object('fuel_liters',observed) end;
 ticket:=proguard_private.nautical_action('edit',patch,p_key,'mary');
 update proguard_private.nautical_cycle_tasks set fulfilled_at=clock_timestamp(),fulfilled_by=auth.uid(),evidence_ref=evidence
   where cycle_id=c.id;
 insert into proguard_private.nautical_events(vessel_id,cycle_id,actor_id,source,operation,evidence)
   values(v.id,c.id,auth.uid(),'mary','fuel_completed',evidence);
 insert into proguard_private.outbox(event_key,aggregate_id,event_type,payload)
   values('nautical:'||c.id::text||':fuel',c.id,'nautical.fuel_completed',
     jsonb_build_object('cycle_id',c.id,'vessel_id',v.id,'department_id',v.department_id,'task_id',l.task_id));
 return ticket||jsonb_build_object('task_id',l.task_id);
end; $$;
revoke all on function proguard_private.mary_fuel_command(jsonb,uuid) from public,anon,authenticated,service_role;
commit;
