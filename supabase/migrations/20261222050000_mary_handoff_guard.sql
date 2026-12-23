-- The conversation owner must close or release every owned case before resuming.
create index mary_owned_cases_by_thread on proguard_private.mary_handoff_cases(thread_id) where state='owned';
create function proguard_private.mary_guard_resume() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 if old.state='human_owned' and new.state='review_only' and
    exists(select from proguard_private.mary_handoff_cases where thread_id=old.id and state='owned') then
  raise exception 'Resolve or release owned cases before resuming' using errcode='23514';
 end if;
 return new;
end $$;
revoke all on function proguard_private.mary_guard_resume() from public,anon,authenticated,service_role;
create trigger mary_guard_resume before update of state on proguard_private.mary_threads
 for each row execute function proguard_private.mary_guard_resume();
