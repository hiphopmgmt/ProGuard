-- Sprint 23: metadata-only processing ledger; no media bytes, transcripts, model output or credentials.
create table proguard_private.mary_media_jobs(
 id uuid primary key default gen_random_uuid(),
 actor_id uuid not null references auth.users(id),
 inbox_id uuid references proguard_private.channel_inbox(id),
 operation text not null check(operation in ('transcription','vision','text','local_scan','speech')),
 digest text check(digest is null or digest ~ '^[a-f0-9]{64}$'),
 byte_count integer not null check(byte_count between 0 and 3500000),
 status text not null default 'started' check(status in ('started','completed','failed','local_attested')),
 created_at timestamptz not null default clock_timestamp(),
 finished_at timestamptz,
 check((operation='speech')=(digest is null)),
 check((status='started')=(finished_at is null)),
 check(status<>'local_attested' or operation='local_scan')
);
alter table proguard_private.mary_media_jobs enable row level security;
revoke all on proguard_private.mary_media_jobs from public,anon,authenticated,service_role;
create index mary_media_jobs_actor on proguard_private.mary_media_jobs(actor_id,created_at desc);
create index mary_media_jobs_inbox on proguard_private.mary_media_jobs(inbox_id,created_at desc) where inbox_id is not null;
-- All external model calls share the existing global daily quota. A failed attempt consumes a slot.
create function proguard_private.begin_mary_media(p_operation text,p_inbox uuid,p_digest text,p_bytes integer,p_limit integer) returns uuid
language plpgsql security definer set search_path='' as $$
declare r text:=proguard_private.mary_core_role();i proguard_private.channel_inbox%rowtype;j uuid;
begin
 if auth.uid() is null or r is null then raise exception 'Mary access denied' using errcode='42501';end if;
 if p_operation is null or p_operation not in ('transcription','vision','text','local_scan','speech') or p_bytes is null or p_bytes not between 1 and 3500000 or (p_operation='speech' and (p_inbox is not null or p_digest is not null or p_bytes>4800)) or (p_operation<>'speech' and (p_digest is null or p_digest !~ '^[a-f0-9]{64}$')) then raise exception 'Invalid media operation' using errcode='22023';end if;
 if p_inbox is not null then
  select * into i from proguard_private.channel_inbox where id=p_inbox;
  if not found or not public.can_access_crm(i.department_id) then raise exception 'Inbox access denied' using errcode='42501';end if;
  if i.message_kind is null or not ((i.message_kind='audio' and p_operation='transcription') or (i.message_kind='image' and p_operation in ('vision','local_scan')) or (i.message_kind='document' and p_operation in ('text','local_scan','vision'))) then raise exception 'Media kind mismatch' using errcode='22023';end if;
 end if;
 if not proguard_private.consume_mary_request() then return null;end if;
 if p_operation in ('transcription','vision','speech') then
  if p_limit is null or p_limit not between 1 and 30 then raise exception 'Invalid media budget' using errcode='22023';end if;
  if not proguard_private.reserve_mary_model_call(p_limit) then return null;end if;
 end if;
 insert into proguard_private.mary_media_jobs(actor_id,inbox_id,operation,digest,byte_count) values(auth.uid(),p_inbox,p_operation,p_digest,p_bytes) returning id into j;
 return j;
end; $$;
revoke all on function proguard_private.begin_mary_media(text,uuid,text,integer,integer) from public,anon,authenticated,service_role;
grant execute on function proguard_private.begin_mary_media(text,uuid,text,integer,integer) to authenticated;
create function public.begin_mary_media(p_operation text,p_inbox uuid,p_digest text,p_bytes integer,p_limit integer) returns uuid language sql security invoker set search_path='' as $$ select proguard_private.begin_mary_media(p_operation,p_inbox,p_digest,p_bytes,p_limit); $$;
revoke all on function public.begin_mary_media(text,uuid,text,integer,integer) from public,anon,authenticated,service_role;
grant execute on function public.begin_mary_media(text,uuid,text,integer,integer) to authenticated;
create function proguard_private.finish_mary_media(p_id uuid,p_success boolean) returns boolean language plpgsql security definer set search_path='' as $$
declare j proguard_private.mary_media_jobs%rowtype;
begin
 if auth.uid() is null or proguard_private.mary_core_role() is null or p_success is null then raise exception 'Mary access denied' using errcode='42501';end if;
 select * into j from proguard_private.mary_media_jobs where id=p_id and actor_id=auth.uid() for update;
 if not found or (j.inbox_id is not null and not exists(select 1 from proguard_private.channel_inbox i where i.id=j.inbox_id and public.can_access_crm(i.department_id))) then raise exception 'Media job access denied' using errcode='42501';end if;
 if j.status<>'started' then return false;end if;
 update proguard_private.mary_media_jobs set status=case when not p_success then 'failed' when j.operation='local_scan' then 'local_attested' else 'completed' end,finished_at=clock_timestamp() where id=j.id;
 return true;
end; $$;
revoke all on function proguard_private.finish_mary_media(uuid,boolean) from public,anon,authenticated,service_role;
grant execute on function proguard_private.finish_mary_media(uuid,boolean) to authenticated;
create function public.finish_mary_media(p_id uuid,p_success boolean) returns boolean language sql security invoker set search_path='' as $$ select proguard_private.finish_mary_media(p_id,p_success); $$;
revoke all on function public.finish_mary_media(uuid,boolean) from public,anon,authenticated,service_role;
grant execute on function public.finish_mary_media(uuid,boolean) to authenticated;
create function proguard_private.staff_mary_media(p_inbox uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare i proguard_private.channel_inbox%rowtype;
begin
 select * into i from proguard_private.channel_inbox where id=p_inbox;
 if auth.uid() is null or not found or not public.can_access_crm(i.department_id) then raise exception 'Inbox access denied' using errcode='42501';end if;
 return jsonb_build_object('id',i.id,'channel',i.channel,'kind',i.message_kind,'received_at',i.received_at,'jobs',coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select j.id,j.operation,j.status,j.byte_count,j.created_at,j.finished_at from proguard_private.mary_media_jobs j where j.inbox_id=i.id order by j.created_at desc limit 20)x),'[]'::jsonb));
end; $$;
revoke all on function proguard_private.staff_mary_media(uuid) from public,anon,authenticated,service_role;
grant execute on function proguard_private.staff_mary_media(uuid) to authenticated;
create function public.staff_mary_media(p_inbox uuid) returns jsonb language sql stable security invoker set search_path='' as $$ select proguard_private.staff_mary_media(p_inbox); $$;
revoke all on function public.staff_mary_media(uuid) from public,anon,authenticated,service_role;
grant execute on function public.staff_mary_media(uuid) to authenticated;
-- Maintenance hook only; scheduling and final retention policy require release approval.
create function proguard_private.prune_mary_media_metadata() returns bigint language plpgsql security invoker set search_path='' as $$
declare n bigint;
begin delete from proguard_private.mary_media_jobs where created_at<now()-interval '30 days';get diagnostics n=row_count;return n;end; $$;
revoke all on function proguard_private.prune_mary_media_metadata() from public,anon,authenticated,service_role;
-- Only authorized finance roles can attach a staff-confirmed document digest to a draft.
grant insert(document_sha256) on public.finance_drafts to authenticated;
