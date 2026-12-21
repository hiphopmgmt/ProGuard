-- Supabase rejects UPDATE without WHERE. The garage invalidation trigger
-- updates the single revision row, so every vessel, berth, care and file
-- write failed after that trigger ran.
create or replace function proguard_private.garage_invalidate() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  update public.garage_revision set revision=gen_random_uuid() where singleton;
  return null;
end $$;
revoke execute on function proguard_private.garage_invalidate() from public,anon,authenticated,service_role;
