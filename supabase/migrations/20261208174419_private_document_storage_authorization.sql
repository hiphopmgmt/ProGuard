
-- Private storage bucket must be provisioned via Storage API (setup script), not direct object mutation.
create table proguard_private.document_files(
 id uuid primary key default gen_random_uuid(),document_id uuid not null unique references public.business_documents(id),
 object_path text unique not null,mime text not null check(mime in ('application/pdf','image/png','image/jpeg')),
 byte_count integer not null check(byte_count between 1 and 3000000),
 sha256 text not null check(sha256 ~ '^[a-f0-9]{64}$'),
 actor_id uuid not null,created_at timestamptz not null default clock_timestamp(),
 status text not null default 'reserved' check(status in ('reserved','uploaded')),
 uploaded_at timestamptz,check((status='uploaded')=(uploaded_at is not null))
);
alter table proguard_private.document_files enable row level security;
revoke all on proguard_private.document_files from public,anon,authenticated,service_role;
create function proguard_private.document_storage_allowed(p_path text,p_write boolean) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from proguard_private.document_files f join public.business_documents d on d.id=f.document_id
 where auth.uid() is not null and f.object_path=p_path and public.can_manage_catalog(d.department_id)
 and ((p_write and d.status='draft' and d.created_by=auth.uid() and f.actor_id=auth.uid() and f.status='reserved' and f.created_at>now()-interval '15 minutes')
 or (not p_write and d.status<>'archived' and (f.status='uploaded' or (f.status='reserved' and d.created_by=auth.uid() and f.actor_id=auth.uid())))))
$$;
revoke all on function proguard_private.document_storage_allowed(text,boolean) from public,anon,authenticated,service_role;
grant execute on function proguard_private.document_storage_allowed(text,boolean) to authenticated;
create policy proguard_documents_insert on storage.objects for insert to authenticated with check(bucket_id='proguard-documents' and proguard_private.document_storage_allowed(name,true));
create policy proguard_documents_select on storage.objects for select to authenticated using(bucket_id='proguard-documents' and proguard_private.document_storage_allowed(name,false));
create function proguard_private.reserve_document_file(p_document uuid,p_mime text,p_bytes integer,p_sha text) returns text language plpgsql security definer set search_path='' as $$ 
declare d public.business_documents%rowtype;f proguard_private.document_files%rowtype;i uuid:=gen_random_uuid();path text;
begin
 select * into d from public.business_documents where id=p_document for update;
 if auth.uid() is null or not found or d.created_by<>auth.uid() or not public.can_manage_catalog(d.department_id) then raise exception 'Document access denied' using errcode='42501';end if;
 if d.status<>'draft' or p_mime is null or p_mime not in ('application/pdf','image/png','image/jpeg') or p_bytes is null or p_bytes not between 1 and 3000000 or p_sha is null or p_sha !~ '^[a-f0-9]{64}$' then raise exception 'Invalid file' using errcode='22023';end if;
 select * into f from proguard_private.document_files where document_id=d.id;
 if found then
 if f.status<>'reserved' or (f.mime,f.byte_count,f.sha256) is distinct from (p_mime,p_bytes,p_sha) then raise exception 'File is immutable; new document required' using errcode='23514';end if;
 update proguard_private.document_files set created_at=clock_timestamp() where id=f.id;return f.object_path;end if;
 path:=d.id::text||'/'||i::text||case p_mime when 'application/pdf' then '.pdf' when 'image/png' then '.png' else '.jpg' end;
 insert into proguard_private.document_files(id,document_id,object_path,mime,byte_count,sha256,actor_id) values(i,d.id,path,p_mime,p_bytes,p_sha,auth.uid());
 return path;
end; $$;
revoke all on function proguard_private.reserve_document_file(uuid,text,integer,text) from public,anon,authenticated,service_role;
grant execute on function proguard_private.reserve_document_file(uuid,text,integer,text) to authenticated;
create function public.reserve_document_file(p_document uuid,p_mime text,p_bytes integer,p_sha text) returns text language sql security invoker set search_path='' as $$ select proguard_private.reserve_document_file(p_document,p_mime,p_bytes,p_sha); $$;
revoke all on function public.reserve_document_file(uuid,text,integer,text) from public,anon,authenticated,service_role;
grant execute on function public.reserve_document_file(uuid,text,integer,text) to authenticated;
create function proguard_private.finalize_document_file(p_document uuid) returns boolean language plpgsql security definer set search_path='' as $$ 
declare d public.business_documents%rowtype;f proguard_private.document_files%rowtype;
begin
 select * into d from public.business_documents where id=p_document for update;
 if auth.uid() is null or not found or d.created_by<>auth.uid() or not public.can_manage_catalog(d.department_id) then raise exception 'Document access denied' using errcode='42501';end if;
 select * into f from proguard_private.document_files where document_id=d.id for update;
 if not found or d.status<>'draft' then return false;end if;
 if f.status='uploaded' then return true;end if;
 if not exists(select 1 from storage.objects o where bucket_id='proguard-documents' and o.name=f.object_path and o.metadata->>'mimetype'=f.mime and o.metadata->>'size'=f.byte_count::text and o.archived_at is null and not coalesce(o.is_delete_marker,false)) then return false;end if;
 update proguard_private.document_files set status='uploaded',uploaded_at=clock_timestamp() where id=f.id;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),d.id,'business_document','attachment_registered');return true;
end; $$;
revoke all on function proguard_private.finalize_document_file(uuid) from public,anon,authenticated,service_role;
grant execute on function proguard_private.finalize_document_file(uuid) to authenticated;
create function public.finalize_document_file(p_document uuid) returns boolean language sql security invoker set search_path='' as $$ select proguard_private.finalize_document_file(p_document); $$;
revoke all on function public.finalize_document_file(uuid) from public,anon,authenticated,service_role;
grant execute on function public.finalize_document_file(uuid) to authenticated;
create function proguard_private.staff_document_file(p_document uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$ 
declare d public.business_documents%rowtype;f proguard_private.document_files%rowtype;
begin
 select * into d from public.business_documents where id=p_document;
 if auth.uid() is null or not found or not public.can_manage_catalog(d.department_id) or d.status='archived' then raise exception 'Document access denied' using errcode='42501';end if;
 select * into f from proguard_private.document_files where document_id=d.id;
 if not found then return null;end if;
 return jsonb_build_object('status',f.status,'path',case when f.status='uploaded' or f.actor_id=auth.uid() then f.object_path else null end,'mime',f.mime,'byte_count',f.byte_count,'sha256',f.sha256);
end; $$;
revoke all on function proguard_private.staff_document_file(uuid) from public,anon,authenticated,service_role;
grant execute on function proguard_private.staff_document_file(uuid) to authenticated;
create function public.staff_document_file(p_document uuid) returns jsonb language sql stable security invoker set search_path='' as $$ select proguard_private.staff_document_file(p_document); $$;
revoke all on function public.staff_document_file(uuid) from public,anon,authenticated,service_role;
grant execute on function public.staff_document_file(uuid) to authenticated;
