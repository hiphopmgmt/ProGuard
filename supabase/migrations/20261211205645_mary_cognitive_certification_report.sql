create table proguard_private.mary_cognitive_certification (
 id uuid primary key default gen_random_uuid(), created_at timestamptz not null default clock_timestamp(), suite text not null check(suite in ('semantic_v2','semantic_v3')), total int not null check(total between 1 and 100), passed int not null, failed int not null, check(passed>=0 and failed>=0 and passed+failed=total)
);
alter table proguard_private.mary_cognitive_certification enable row level security;
revoke all on proguard_private.mary_cognitive_certification from public,anon,authenticated;
create function public.mary_cognitive_report(p_suite text,p_total int,p_passed int,p_failed int) returns boolean language plpgsql security definer set search_path='' as $$
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Worker only' using errcode='42501';end if;
 insert into proguard_private.mary_cognitive_certification(suite,total,passed,failed) values(p_suite,p_total,p_passed,p_failed);
 return true;
end;$$;
revoke execute on function public.mary_cognitive_report(text,int,int,int) from public,anon,authenticated;
grant execute on function public.mary_cognitive_report(text,int,int,int) to service_role;
