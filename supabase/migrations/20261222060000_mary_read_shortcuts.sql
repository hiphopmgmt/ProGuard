-- Personal read shortcuts store no query text, report values or executable commands.
create table proguard_private.mary_read_shortcuts(
 id uuid primary key default gen_random_uuid(),
 actor_id uuid not null references auth.users(id) on delete cascade,
 shortcut_hash bytea not null,
 intent text not null check(intent in ('bookings','tasks','obligations','finance_drafts','verified_cash')),
 period text not null check(period in ('today','yesterday','tomorrow','last7','last30','last90','next7','next30')),
 unique(actor_id,shortcut_hash)
);
alter table proguard_private.mary_read_shortcuts enable row level security;
revoke all on proguard_private.mary_read_shortcuts from public,anon,authenticated,service_role;
create function proguard_private.mary_read_shortcut(p_action text,p_label text,p_intent text,p_period text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); r text:=proguard_private.mary_core_role(); k bytea;
 item proguard_private.mary_read_shortcuts%rowtype;
begin
 if actor is null or r is null then raise exception 'Access denied' using errcode='42501'; end if;
 if p_action is null or p_action not in ('save','forget','read','replace') or p_label is null
  or p_label !~ '^[a-z]{2,24}( [a-z]{2,24}){0,3}$' or length(p_label)>48
 then raise exception 'Invalid shortcut' using errcode='22023'; end if;
 k:=sha256(convert_to(actor::text||':'||p_label,'UTF8'));
 perform pg_advisory_xact_lock(hashtextextended('mary-shortcuts:'||actor::text,0));
 select * into item from proguard_private.mary_read_shortcuts where actor_id=actor and shortcut_hash=k;
 if p_action='forget' then
  if item.id is null then return null; end if;
  delete from proguard_private.mary_read_shortcuts where id=item.id;
 elsif p_action='read' then
  if item.id is null or not proguard_private.mary_core_intent_allowed(r,item.intent) then return null; end if;
  return jsonb_build_object('intent',item.intent,'period',item.period);
 else
  if p_intent is null or p_intent='none' or not proguard_private.mary_core_intent_allowed(r,p_intent) then
   raise exception 'Invalid shortcut intent' using errcode='42501';
  end if;
  if item.id is null then
   if p_action='replace' then return null; end if;
   if (select count(*) from proguard_private.mary_read_shortcuts where actor_id=actor)>=50 then return '"full"'::jsonb; end if;
   insert into proguard_private.mary_read_shortcuts(actor_id,shortcut_hash,intent,period)
    values(actor,k,p_intent,p_period) returning * into item;
  elsif (item.intent,item.period) is not distinct from (p_intent,p_period) then return 'true'::jsonb;
  elsif p_action='save' then return '"conflict"'::jsonb;
  else update proguard_private.mary_read_shortcuts set intent=p_intent,period=p_period where id=item.id;
  end if;
 end if;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation)
  values(actor,item.id,'mary_read_shortcut',p_action);
 return 'true'::jsonb;
end $$;
create function public.mary_read_shortcut(p_action text,p_label text,p_intent text,p_period text)
returns jsonb language sql security invoker set search_path='' as $$
 select proguard_private.mary_read_shortcut(p_action,p_label,p_intent,p_period)
$$;
revoke all on function public.mary_read_shortcut(text,text,text,text),
 proguard_private.mary_read_shortcut(text,text,text,text) from public,anon,service_role;
grant execute on function public.mary_read_shortcut(text,text,text,text),
 proguard_private.mary_read_shortcut(text,text,text,text) to authenticated;
