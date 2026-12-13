begin;
-- No public table access. A deleted thread retains only its opaque key to reject late appends.
create table proguard_private.mary_staff_chats(
 actor uuid not null references auth.users(id) on delete cascade,
 thread uuid not null,
 staff_role text not null,
 department uuid,
 updated_at timestamptz not null default clock_timestamp(),
 deleted boolean not null default false,
 title text not null,
 intent text, period text,
 primary key(actor,thread)
);
create index mary_chat_list on proguard_private.mary_staff_chats(actor,updated_at desc,thread) where not deleted;
create table proguard_private.mary_staff_turns(
 actor uuid not null, thread uuid not null,
 seq bigint generated always as identity,
 created_at timestamptz not null default clock_timestamp(),
 question text not null check(length(question) between 1 and 2000),
 answer text not null check(length(answer) between 1 and 32000),
 primary key(actor,thread,seq),
 foreign key(actor,thread) references proguard_private.mary_staff_chats on delete cascade
);
alter table proguard_private.mary_staff_chats enable row level security;
alter table proguard_private.mary_staff_turns enable row level security;
revoke all on proguard_private.mary_staff_chats,proguard_private.mary_staff_turns from public,anon,authenticated,service_role;

create function proguard_private.mary_history(p_action text,p_thread uuid,p_question text,p_answer text,p_before bigint)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 a uuid:=auth.uid(); r text:=proguard_private.mary_core_role(); d uuid;
 c proguard_private.mary_staff_chats%rowtype;
 ctx jsonb; result jsonb;
begin
 select department_id into d from public.memberships where user_id=a and active and role=r;
 if a is null or r is null or not found then raise exception 'Access denied' using errcode='42501'; end if;
 if p_action='list' then
  return (select coalesce(jsonb_agg(x order by x.updated_at desc,x.thread),'[]') from
   (select thread,title,updated_at from proguard_private.mary_staff_chats
    where actor=a and staff_role=r and department is not distinct from d and not deleted) x);
 end if;
 if p_thread is null then raise exception 'Missing thread'; end if;
 if p_action='append' then
  if nullif(trim(p_question),'') is null or nullif(trim(p_answer),'') is null then raise exception 'Empty turn'; end if;
  insert into proguard_private.mary_staff_chats(actor,thread,staff_role,department,title)
   values(a,p_thread,r,d,left(p_question,50)) on conflict do nothing;
 end if;
 select * into c from proguard_private.mary_staff_chats where actor=a and thread=p_thread
   and staff_role=r and department is not distinct from d and not deleted for update;
 if not found then
  if p_action='context' then return null; end if; if p_action='notes' then return '[]'; end if;
  raise exception 'Conversation unavailable' using errcode='42501';
 end if;
 if p_action='append' then
  insert into proguard_private.mary_staff_turns(actor,thread,question,answer) values(a,p_thread,p_question,p_answer);
  if lower(p_question) like 'lembre que %' or lower(p_question) like 'o que voc% lembra%' or lower(p_question) like 'minhas anota%' then
   ctx:=jsonb_build_object('intent',c.intent,'period',c.period);
  else
   ctx:=proguard_private.read_mary_context(p_thread);
  end if;
  update proguard_private.mary_staff_chats set updated_at=clock_timestamp(),intent=ctx->>'intent',period=ctx->>'period'
   where actor=a and thread=p_thread;
  return 'true';
 elsif p_action='delete' then
  delete from proguard_private.mary_staff_turns where actor=a and thread=p_thread;
  delete from proguard_private.mary_core_context where actor_id=a and thread_id=p_thread;
  update proguard_private.mary_staff_chats set deleted=true,title='',intent=null,period=null where actor=a and thread=p_thread;
  return 'true';
 elsif p_action='context' then
  if c.intent is not null and proguard_private.mary_core_intent_allowed(r,c.intent) then
   return jsonb_build_object('intent',c.intent,'period',c.period);
  end if;
  return null;
 elsif p_action='read' then
  select coalesce(jsonb_agg(x order by x.seq),'[]') into result from (
   select seq,created_at,question,answer from proguard_private.mary_staff_turns
    where actor=a and thread=p_thread and (p_before is null or seq<p_before)
    order by seq desc limit 30) x;
  return result;
 elsif p_action='notes' then
  return (select coalesce(jsonb_agg(x.note order by x.seq desc),'[]') from (
    select seq,substr(question,12) note from proguard_private.mary_staff_turns
    where actor=a and thread=p_thread and lower(question) like 'lembre que %'
      and (p_question is null or strpos(lower(substr(question,12)),lower(p_question))>0)
    order by seq desc limit 20) x);
 end if;
 raise exception 'Invalid action';
end; $$;
revoke all on function proguard_private.mary_history(text,uuid,text,text,bigint) from public,anon,service_role;
grant execute on function proguard_private.mary_history(text,uuid,text,text,bigint) to authenticated;
create function public.mary_history(p_action text,p_thread uuid default null,p_question text default null,p_answer text default null,p_before bigint default null)
returns jsonb language sql security invoker set search_path='' as $$
 select proguard_private.mary_history(p_action,p_thread,p_question,p_answer,p_before);
$$;
revoke all on function public.mary_history(text,uuid,text,text,bigint) from public,anon,service_role;
grant execute on function public.mary_history(text,uuid,text,text,bigint) to authenticated;
commit;
