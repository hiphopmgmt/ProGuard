-- Disposable PostgreSQL only. Approximate Supabase's host-provided roles,
-- tables and trusted JWT functions. No service credentials or remote schemas.
create role anon nologin;
create role authenticated nologin;
create role service_role nologin bypassrls;
create schema extensions;
create schema auth;
create schema storage;
create table auth.users (
 id uuid primary key default gen_random_uuid(),
 aud text, role text, email text, email_confirmed_at timestamptz, deleted_at timestamptz
);
create table storage.objects (
 id uuid primary key default gen_random_uuid(),
 bucket_id text, name text, metadata jsonb,
 archived_at timestamptz, is_delete_marker boolean
);
alter table storage.objects enable row level security;
grant usage on schema storage, auth, extensions to anon, authenticated, service_role;
grant select, insert on storage.objects to authenticated;
create function auth.jwt() returns jsonb language sql stable as $$
 select coalesce(nullif(current_setting('request.jwt.claims',true),'')::jsonb,'{}'::jsonb);
$$;
create function auth.uid() returns uuid language sql stable as $$
 select coalesce(nullif(current_setting('request.jwt.claim.sub', true), ''),
                 nullif(auth.jwt()->>'sub',''))::uuid;
$$;
