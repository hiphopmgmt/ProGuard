begin;
create function public.mary_sales_conversion(p_days integer default 30)
returns jsonb language plpgsql stable security invoker set search_path='' as $$
begin
 if auth.uid() is null then raise exception 'Staff required' using errcode='42501'; end if;
 if p_days is null or p_days not in (7,30,90) then raise exception 'Invalid reporting period' using errcode='22023'; end if;
 return (
  select jsonb_build_object('days',p_days,'opportunities',count(*),
   'won',count(*) filter(where o.stage='won'),
   'lost',count(*) filter(where o.stage='lost'),
   'open',count(*) filter(where o.stage not in ('won','lost')),
   'win_rate_pct',round(100.0*count(*) filter(where o.stage='won')/
    nullif(count(*) filter(where o.stage in ('won','lost')),0),1))
  from public.sales_opportunities o
  where o.created_at>=statement_timestamp()-make_interval(days=>p_days)
    and public.can_access_crm(o.department_id)
 );
end; $$;
revoke all on function public.mary_sales_conversion(integer) from public,anon,authenticated,service_role;
grant execute on function public.mary_sales_conversion(integer) to authenticated;

create table proguard_private.mary_knowledge_restorations(
 draft_id uuid primary key references public.mary_knowledge(id),
 source_id uuid not null references public.mary_knowledge(id),
 requested_by uuid not null, request_key uuid not null,
 unique(requested_by,request_key)
);
alter table proguard_private.mary_knowledge_restorations enable row level security;
revoke all on proguard_private.mary_knowledge_restorations from public,anon,authenticated,service_role;
create function proguard_private.mary_restore_knowledge(p_source uuid,p_key uuid) returns uuid
language plpgsql security definer set search_path='' as $$
declare previous public.mary_knowledge%rowtype; existing proguard_private.mary_knowledge_restorations%rowtype; result uuid;
begin
 select * into previous from public.mary_knowledge where id=p_source and status='retired' and reviewed_by is not null;
 if not found or auth.uid() is null or not public.can_manage_catalog(previous.department_id) then
  raise exception 'Knowledge review required' using errcode='42501';
 end if;
 if p_key is null then raise exception 'Missing request key' using errcode='22023'; end if;
 perform pg_advisory_xact_lock(hashtextextended('knowledge-restore:'||auth.uid()||':'||p_key,0));
 select * into existing from proguard_private.mary_knowledge_restorations where requested_by=auth.uid() and request_key=p_key;
 if found then
  if existing.source_id<>p_source then raise exception 'Reference conflict' using errcode='23505'; end if;
  return existing.draft_id;
 end if;
 insert into public.mary_knowledge(department_id,title,answer,source_reference,audience,created_by)
 values(previous.department_id,previous.title,previous.answer,previous.source_reference,previous.audience,auth.uid())
 returning id into result;
 insert into proguard_private.mary_knowledge_restorations(draft_id,source_id,requested_by,request_key)
 values(result,p_source,auth.uid(),p_key);
 return result;
end; $$;
create function public.mary_restore_knowledge(p_source uuid,p_key uuid) returns uuid
language sql security invoker set search_path='' as $$select proguard_private.mary_restore_knowledge(p_source,p_key)$$;
revoke all on function proguard_private.mary_restore_knowledge(uuid,uuid),public.mary_restore_knowledge(uuid,uuid)
 from public,anon,authenticated,service_role;
grant execute on function proguard_private.mary_restore_knowledge(uuid,uuid),public.mary_restore_knowledge(uuid,uuid) to authenticated;

create function proguard_private.mary_guard_restore_review() returns trigger
language plpgsql set search_path='' as $$
begin
 if new.created_by=new.reviewed_by and exists(select 1 from proguard_private.mary_knowledge_restorations r where r.draft_id=new.id) then
  raise exception 'Independent review required for restoration' using errcode='42501';
 end if;
 return new;
end; $$;
revoke all on function proguard_private.mary_guard_restore_review() from public,anon,authenticated,service_role;
create trigger mary_guard_restore_review before update of status on public.mary_knowledge
 for each row when(new.status='published' and old.status='draft')
 execute function proguard_private.mary_guard_restore_review();
commit;
