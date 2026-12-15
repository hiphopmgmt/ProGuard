-- Review candidate. Apply after notification fanout, not directly to production.
-- Personal presentation state is independent of event acknowledgement.
create table proguard_private.mary_notification_inbox_state(
 actor_id uuid not null references auth.users(id) on delete cascade,
 notice_key text not null check(char_length(notice_key) between 10 and 130),
 is_read boolean not null default false,
 archived boolean not null default false,
 updated_at timestamptz not null default clock_timestamp(),
 primary key(actor_id,notice_key)
);
alter table proguard_private.mary_notification_inbox_state enable row level security;
revoke all on proguard_private.mary_notification_inbox_state from public,anon,authenticated,service_role;
create function proguard_private.mary_notice_allowed(p_key text) returns boolean language plpgsql stable security invoker set search_path='' as $$
declare j proguard_private.mary_proactive_jobs%rowtype; v_dept uuid; v_kind text; v_revision bigint;
begin
 if auth.uid() is null or p_key is null then return false;end if;
 if p_key~'^mary-event:[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' then
  select * into j from proguard_private.mary_proactive_jobs where id=split_part(p_key,':',2)::uuid and source_event_id is not null;
  return found and public.can_access_crm(j.department_id);
 elsif p_key~'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}:[a-z_]{3,50}:[0-9]{1,18}$' then
  v_dept:=split_part(p_key,':',1)::uuid;v_kind:=split_part(p_key,':',2);v_revision:=split_part(p_key,':',3)::bigint;
  return proguard_private.ops_alert_scope(v_dept,v_kind) and exists(select 1 from proguard_private.ops_alerts a where a.department_id=v_dept and a.kind=v_kind and a.revision=v_revision);
 end if;
 return false;
end;$$;
create function proguard_private.mary_notice_state_read(p_keys text[]) returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not exists(select 1 from public.memberships m where m.user_id=auth.uid() and m.active) then raise exception 'Staff required' using errcode='42501';end if;
 if p_keys is null or cardinality(p_keys)>300 then raise exception 'Invalid keys' using errcode='22023';end if;
 return coalesce((select jsonb_object_agg(s.notice_key,jsonb_build_object('read',s.is_read,'archived',s.archived)) from proguard_private.mary_notification_inbox_state s where s.actor_id=auth.uid() and s.notice_key=any(p_keys) and proguard_private.mary_notice_allowed(s.notice_key)),'{}'::jsonb);
end;$$;
create function proguard_private.mary_notice_state_write(p_keys text[],p_read boolean,p_archived boolean) returns boolean language plpgsql security definer set search_path='' as $$
declare k text; a uuid:=auth.uid();
begin
 if a is null or not exists(select 1 from public.memberships m where m.user_id=a and m.active) then raise exception 'Staff required' using errcode='42501';end if;
 if p_keys is null or cardinality(p_keys) not between 1 and 300 or (p_read is null and p_archived is null) then raise exception 'Invalid change' using errcode='22023';end if;
 -- All-or-nothing scope check; never accept an arbitrary actor ID.
 foreach k in array p_keys loop
  if not proguard_private.mary_notice_allowed(k) then raise exception 'Notice missing or unauthorized' using errcode='42501';end if;
 end loop;
 insert into proguard_private.mary_notification_inbox_state(actor_id,notice_key,is_read,archived)
 select a,k0,coalesce(p_read,false),coalesce(p_archived,false) from (select distinct unnest(p_keys) k0)x order by k0
 on conflict(actor_id,notice_key) do update set is_read=coalesce(p_read,mary_notification_inbox_state.is_read),archived=coalesce(p_archived,mary_notification_inbox_state.archived),updated_at=clock_timestamp();
 return true;
end;$$;
create function public.mary_notice_state_read(p_keys text[]) returns jsonb language sql stable security invoker set search_path='' as $$select proguard_private.mary_notice_state_read(p_keys)$$;
create function public.mary_notice_state_write(p_keys text[],p_read boolean,p_archived boolean) returns boolean language sql security invoker set search_path='' as $$select proguard_private.mary_notice_state_write(p_keys,p_read,p_archived)$$;
revoke all on function proguard_private.mary_notice_allowed(text),proguard_private.mary_notice_state_read(text[]),proguard_private.mary_notice_state_write(text[],boolean,boolean),public.mary_notice_state_read(text[]),public.mary_notice_state_write(text[],boolean,boolean) from public,anon,authenticated,service_role;
grant execute on function proguard_private.mary_notice_state_read(text[]),proguard_private.mary_notice_state_write(text[],boolean,boolean),public.mary_notice_state_read(text[]),public.mary_notice_state_write(text[],boolean,boolean) to authenticated;
