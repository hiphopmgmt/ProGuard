-- Single scope-checked snapshot. The client never needs service credentials, raw
-- channel identifiers, staff emails, financial totals or a copy of the CRM.
begin;
set local lock_timeout='3s';

create function proguard_private.mary_center_read(p_thread uuid, p_page integer)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare
 a uuid:=auth.uid();
 r text:=proguard_private.mary_core_role();
 manager boolean;
 row_count integer;
 page_no integer;
 queue jsonb;
 settings jsonb;
 chosen uuid;
 t proguard_private.mary_threads%rowtype;
 subject uuid;
 entry jsonb;
 detail jsonb;
 team jsonb;
 tasks jsonb;
 knowledge jsonb;
 metrics jsonb;
 health jsonb;
 trail jsonb;
 messages jsonb;
 profile jsonb;
 subscriptions jsonb;
begin
 if a is null or r is null or r not in ('admin','manager','operator') then
   raise exception 'Staff scope required' using errcode='42501';
 end if;
 if p_page is null or p_page not between 0 and 1000000 then raise exception 'Invalid page' using errcode='22023'; end if;
 manager:=r in ('admin','manager');
 select jsonb_build_object('version',version::text,'tone',tone,'paused',paused,'reminders',reminders)
   into strict settings from proguard_private.mary_center_control where singleton;
 select count(*) into row_count from proguard_private.mary_threads mt where public.can_access_crm(mt.department_id);
 page_no:=least(p_page,greatest(0,(row_count-1)/30));
 -- Prioritize urgent unresolved cases. Scope first and paginate before looking up
 -- the identity, case details or transcript for a selected conversation.
 with grouped as (
   select h.thread_id,count(*) as open_cases,bool_or(h.priority='priority') as urgent
   from proguard_private.mary_handoff_cases h
   where h.state in ('pending','owned') and public.can_access_crm(h.department_id)
   group by h.thread_id
 ), batch as (
   select mt.id,mt.channel,mt.department_id,mt.owner_id,mt.updated_at,
     coalesce(g.open_cases,0) as open_cases,coalesce(g.urgent,false) as urgent
   from proguard_private.mary_threads mt left join grouped g on g.thread_id=mt.id
   where public.can_access_crm(mt.department_id)
   order by coalesce(g.urgent,false) desc,(g.thread_id is not null) desc,mt.updated_at desc,mt.id
   limit 30 offset 30*page_no
 )
 select coalesce(jsonb_agg(jsonb_build_object(
    'id',b.id,'at',coalesce(last_message.received_at,b.updated_at),'channel',b.channel,
    'department',dept.name,'name',u.name,'customer',u.id,
    'state',case when u.id is not null then 'verified' when l.state='verified' then 'expired' else coalesce(l.state,'unknown') end,
    'urgent',b.urgent,'cases',b.open_cases,'owner',b.owner_id,'intent',coalesce(last_message.intent,'unknown'),
    'reason',last_message.reason,'topic',last_message.topic,'inbox',last_message.inbox_id
   ) order by b.urgent desc,(b.open_cases>0) desc,b.updated_at desc,b.id),'[]'::jsonb)
 into queue from batch b join public.departments dept on dept.id=b.department_id
 left join proguard_private.mary_customer_links l on l.thread_id=b.id and l.state in ('verified','pending','shared') and l.closed_at is null
 left join public.customers u on l.state='verified' and l.expires_at>now() and u.id=l.customer_id
   and u.archived_at is null and u.department_id=b.department_id
   and not exists(select 1 from proguard_private.mary_privacy_requests x where x.customer_id=u.id and x.kind in ('restriction','deletion','anonymization'))
 left join lateral (
   select d.intent,d.reason,d.inbox_id,i.received_at,ct.topic
   from proguard_private.mary_inbound_drafts d join proguard_private.channel_inbox i on i.id=d.inbox_id
   left join proguard_private.mary_contextual_turns ct on ct.inbox_id=d.inbox_id and ct.thread_id=b.id
   where d.thread_id=b.id and i.department_id=b.department_id
   order by d.created_at desc,d.inbox_id desc limit 1
 ) last_message on true;

 select value into entry from jsonb_array_elements(queue) where value->>'id'=p_thread::text;
 entry:=coalesce(entry,queue->0);
 chosen:=(entry->>'id')::uuid;
 if chosen is not null then
   select * into strict t from proguard_private.mary_threads where id=chosen and public.can_access_crm(department_id);
   subject:=(entry->>'customer')::uuid;
   if subject is not null then
     profile:=proguard_private.mary_customer_360(subject);
   end if;
   if manager then
     subscriptions:=public.mary_delivery_preferences(t.id);
     select coalesce(jsonb_agg(jsonb_build_object('id',m.user_id,'role',m.role) order by m.role,m.user_id),'[]'::jsonb)
       into team from public.memberships m where m.active and m.user_id is distinct from t.owner_id and
       (m.role='admin' or (m.department_id=t.department_id and (m.role='manager' or (m.role='operator' and (entry->>'cases')::int=0))));
   end if;
   select coalesce(jsonb_agg(jsonb_build_object('id',x.id,'at',x.created_at,'intent',x.intent,'reason',x.reason,
     'urgent',x.priority='priority','mine',coalesce(x.owner_id=a,false),'pending',x.state='pending')
     order by (x.priority='priority') desc,x.created_at,x.id),'[]'::jsonb)
     into tasks from (
       select h.id,h.created_at,h.intent,h.priority,h.owner_id,h.state,d.reason
       from proguard_private.mary_handoff_cases h join proguard_private.mary_inbound_drafts d
         on d.inbox_id=h.inbox_id and d.thread_id=h.thread_id
       where h.thread_id=chosen and h.department_id=t.department_id and h.state in ('pending','owned')
       order by (h.priority='priority') desc,h.created_at,h.id limit 30
     ) x;
   -- Do not expose private previous sessions or sensitive drafts. Staff commands
   -- and unresolved privacy requests get a placeholder instead of raw text.
   select coalesce(jsonb_agg(to_jsonb(m) order by m.at,m.id),'[]'::jsonb) into messages from (
     select * from (
       select i.id,i.received_at as at,'in' as side,i.message_kind as kind,
         case when d.intent<>'restricted' and d.reason<>'verified_staff_command' then left(i.message_text,1200) end as body,
         i.status as status
       from proguard_private.mary_inbound_drafts d join proguard_private.channel_inbox i on i.id=d.inbox_id
       where d.thread_id=chosen
         and (i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref,i.department_id)
           =(t.channel,t.account_ref,t.recipient_ref,t.sender_ref,t.department_id)
       order by i.received_at desc,i.id desc limit 24
     ) incoming
     union all
     select * from (
       select o.id,o.created_at as at,'out' as side,o.kind,
         case when o.auto_public_topic is distinct from 'verified_staff_command' then o.body end as body,
         coalesce(o.provider_status,o.status) as status
       from proguard_private.meta_outbound o
       where o.thread_id=chosen and o.status='accepted'
         and (o.channel,o.account_ref,o.recipient_ref,o.sender_ref,o.department_id)
           =(t.channel,t.account_ref,t.recipient_ref,t.sender_ref,t.department_id)
       order by o.created_at desc,o.id desc limit 24
     ) outgoing
     order by at desc,id desc limit 24
   ) m where not exists (
     select 1 from proguard_private.mary_customer_links link
     where link.thread_id=t.id and (link.state='shared'
       or (link.closed_at is not null and m.at<=link.closed_at)
       or (link.state='verified' and (subject is null or m.at<link.verified_at))
       or exists (select 1 from proguard_private.mary_privacy_requests x
         where x.customer_id=link.customer_id and x.kind in ('restriction','deletion','anonymization')))
   );
   detail:=jsonb_build_object('id',t.id,'version',proguard_private.mary_center_version(t.id),
     'team',coalesce(team,'[]'::jsonb),'actions',tasks,'messages',messages,'subscription',subscriptions,
     'preferences',coalesce(profile->'preferences','[]'::jsonb),
     'consents',coalesce(profile->'consents','[]'::jsonb),
     'changes',coalesce(profile->'memory_history','[]'::jsonb));
 end if;

 select jsonb_build_object(
   'threads',row_count,
   'human',count(*) filter (where mt.state='human_owned'),
   'mine',count(*) filter (where mt.owner_id=a),
   'waiting',count(*) filter(where mt.owner_id is null and exists(
     select 1 from proguard_private.mary_handoff_cases h where h.thread_id=mt.id and h.state='pending')),
   'urgent',count(*) filter(where exists(
     select 1 from proguard_private.mary_handoff_cases h where h.thread_id=mt.id and h.state in ('pending','owned') and h.priority='priority')),
   'modelCalls',case when r='admin' then coalesce((select calls from proguard_private.mary_model_daily_budget
       where day=(now() at time zone 'America/Fortaleza')::date),0) end
 ) into metrics from proguard_private.mary_threads mt where public.can_access_crm(mt.department_id);
 if manager and to_regprocedure('public.mary_delivery_health()') is not null then health:=public.mary_delivery_health(); end if;

 select coalesce(jsonb_agg(to_jsonb(k) order by k.created_at desc,k.id),'[]'::jsonb)
 into knowledge from (
   select k.id,k.title,k.answer,k.audience,k.status,k.source_reference as source,k.created_at,d.name as department
   from public.mary_knowledge k join public.departments d on d.id=k.department_id
   where public.can_access_crm(k.department_id) and (k.status='published' or k.created_by=a or public.can_review_mary(k.department_id,'answer_review'))
   order by k.created_at desc,k.id limit 30
 ) k;
 select coalesce(jsonb_agg(to_jsonb(x) order by x.at desc),'[]'::jsonb)
 into trail from (
   select c.verb,c.occurred_at as at,c.actor_id as actor,c.thread_id as thread,c.from_owner as previous,c.to_owner as target
   from proguard_private.mary_center_actions c left join proguard_private.mary_threads mt on mt.id=c.thread_id
   where (manager or c.actor_id=a) and ((c.thread_id is null and r='admin') or public.can_access_crm(mt.department_id))
   order by c.occurred_at desc limit 50
 ) x;
 return jsonb_build_object('actor',a,'role',r,'settings',settings,'metrics',metrics,'queue',queue,
   'page',page_no,'at',now(),'detail',detail,'knowledge',knowledge,'trail',trail,'health',health);
end; $$;
create function public.mary_center_read(p_thread uuid default null,p_page integer default 0)
returns jsonb language sql stable security invoker set search_path='' as $$
 select proguard_private.mary_center_read(p_thread,p_page)
$$;
revoke all on function public.mary_center_read(uuid,integer),proguard_private.mary_center_read(uuid,integer)
 from public,anon,authenticated,service_role;
grant execute on function public.mary_center_read(uuid,integer),proguard_private.mary_center_read(uuid,integer) to authenticated;
commit;
