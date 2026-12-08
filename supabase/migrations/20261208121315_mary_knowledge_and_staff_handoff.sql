
-- Approved knowledge is curated and versioned; no untrusted text grants permissions.
create table public.mary_knowledge (
 id uuid primary key default gen_random_uuid(),
 department_id uuid not null references public.departments(id),
 title text not null check(char_length(trim(title)) between 2 and 160),
 answer text not null check(char_length(trim(answer)) between 2 and 4000),
 source_reference text not null check(char_length(trim(source_reference)) between 2 and 500),
 status text not null default 'draft' check(status in ('draft','published','retired')),
 created_by uuid not null default auth.uid(), created_at timestamptz not null default now(),
 reviewed_by uuid, reviewed_at timestamptz,
 check(status='draft' or (reviewed_by is not null and reviewed_at is not null and reviewed_by<>created_by))
);
create index mary_knowledge_dept_status_idx on public.mary_knowledge(department_id,status);
alter table public.mary_knowledge enable row level security;
revoke all on public.mary_knowledge from public,anon,authenticated;
grant select,insert(department_id,title,answer,source_reference) on public.mary_knowledge to authenticated;
create policy knowledge_read on public.mary_knowledge for select to authenticated using(public.can_access_crm(department_id) and (status='published' or created_by=(select auth.uid()) or public.can_review_mary(department_id,'answer_review')));
create policy knowledge_create on public.mary_knowledge for insert to authenticated with check(public.can_access_crm(department_id) and created_by=(select auth.uid()) and status='draft');
create trigger knowledge_audit after insert or update on public.mary_knowledge for each row execute function proguard_private.erp_record_audit();
create function proguard_private.review_mary_knowledge(p_id uuid,p_decision text) returns text language plpgsql security definer set search_path='' as $$
declare k public.mary_knowledge%rowtype; a uuid:=auth.uid();
begin
 if a is null or p_decision not in ('published','retired') then raise exception 'Invalid review' using errcode='22023';end if;
 select * into k from public.mary_knowledge where id=p_id for update;
 if not found or not public.can_review_mary(k.department_id,'answer_review') or k.created_by=a then raise exception 'Independent review required' using errcode='42501';end if;
 if k.status=p_decision then return k.status;end if;
 if k.status='retired' or (k.status='draft' and p_decision='retired') then raise exception 'Invalid knowledge transition' using errcode='23514';end if;
 update public.mary_knowledge set status=p_decision,reviewed_by=a,reviewed_at=now() where id=k.id;
 return p_decision;
end; $$;
revoke all on function proguard_private.review_mary_knowledge(uuid,text) from public,anon,authenticated;
grant execute on function proguard_private.review_mary_knowledge(uuid,text) to authenticated;
create function public.review_mary_knowledge(p_id uuid,p_decision text) returns text language sql security invoker set search_path='' as $$ select proguard_private.review_mary_knowledge(p_id,p_decision); $$;
revoke all on function public.review_mary_knowledge(uuid,text) from public,anon,authenticated;
grant execute on function public.review_mary_knowledge(uuid,text) to authenticated;
-- Lexical retrieval only, exact published excerpts; no model inference or sensitive financial data.
create function public.search_mary_knowledge(p_query text) returns table(id uuid,title text,answer text,source_reference text)
language sql stable security invoker set search_path='' as $$
 select k.id,k.title,k.answer,k.source_reference from public.mary_knowledge k
 where k.status='published' and char_length(trim(p_query)) between 3 and 200
 and to_tsvector('portuguese',k.title||' '||k.answer) @@ plainto_tsquery('portuguese',p_query)
 order by ts_rank(to_tsvector('portuguese',k.title||' '||k.answer),plainto_tsquery('portuguese',p_query)) desc,k.id limit 5;
$$;
revoke all on function public.search_mary_knowledge(text) from public,anon,authenticated;
grant execute on function public.search_mary_knowledge(text) to authenticated;
-- Inbound messages remain private, accessible only through a department-scoped staff view.
create function proguard_private.staff_channel_inbox() returns table(id uuid,department_id uuid,channel text,message_kind text,message_text text,received_at timestamptz,status text)
language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null then raise exception 'Access denied' using errcode='42501';end if;
 return query select i.id,i.department_id,i.channel,i.message_kind,i.message_text,i.received_at,i.status
 from proguard_private.channel_inbox i where public.can_access_crm(i.department_id) order by i.received_at desc,i.id limit 100;
end; $$;
revoke all on function proguard_private.staff_channel_inbox() from public,anon,authenticated;
grant execute on function proguard_private.staff_channel_inbox() to authenticated;
create function public.staff_channel_inbox() returns table(id uuid,department_id uuid,channel text,message_kind text,message_text text,received_at timestamptz,status text)
language sql stable security invoker set search_path='' as $$ select * from proguard_private.staff_channel_inbox(); $$;
revoke all on function public.staff_channel_inbox() from public,anon,authenticated;
grant execute on function public.staff_channel_inbox() to authenticated;
-- Staff handoff is idempotent; no automatic replies or outbound messages.
create table proguard_private.channel_handoffs(
 inbox_id uuid primary key references proguard_private.channel_inbox(id),
 review_id uuid not null unique references public.mary_review_requests(id),
 created_at timestamptz not null default now()
);
alter table proguard_private.channel_handoffs enable row level security;
revoke all on proguard_private.channel_handoffs from public,anon,authenticated;
create function proguard_private.escalate_channel_message(p_id uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare i proguard_private.channel_inbox%rowtype; r uuid;
begin
 if auth.uid() is null then raise exception 'Access denied' using errcode='42501';end if;
 select * into i from proguard_private.channel_inbox where id=p_id for update;
 if not found or not public.can_access_crm(i.department_id) then raise exception 'Access denied' using errcode='42501';end if;
 select review_id into r from proguard_private.channel_handoffs where inbox_id=i.id;
 if found then return r;end if;
 if i.status not in ('queued','failed','review_required') then raise exception 'Invalid inbox state' using errcode='23514';end if;
 insert into public.mary_review_requests(department_id,channel,action_type,summary,created_by)
 values(i.department_id,i.channel,'human_handoff','Inbound message requires staff review (inbox ID: '||i.id::text||')',auth.uid()) returning id into r;
 insert into proguard_private.channel_handoffs(inbox_id,review_id) values(i.id,r);
 update proguard_private.channel_inbox set status='review_required' where id=i.id;
 return r;
end; $$;
revoke all on function proguard_private.escalate_channel_message(uuid) from public,anon,authenticated;
grant execute on function proguard_private.escalate_channel_message(uuid) to authenticated;
create function public.escalate_channel_message(p_id uuid) returns uuid language sql security invoker set search_path='' as $$ select proguard_private.escalate_channel_message(p_id); $$;
revoke all on function public.escalate_channel_message(uuid) from public,anon,authenticated;
grant execute on function public.escalate_channel_message(uuid) to authenticated;
