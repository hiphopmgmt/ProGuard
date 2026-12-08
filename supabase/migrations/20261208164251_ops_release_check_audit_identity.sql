alter table proguard_private.ops_release_checks add column id uuid not null default gen_random_uuid() unique;
create or replace function proguard_private.record_ops_check(p_key text,p_status text,p_evidence text) returns boolean language plpgsql security definer set search_path='' as $$
declare i uuid;
begin
 if not proguard_private.ops_is_admin() then raise exception 'Admin required' using errcode='42501';end if;
 if p_status is null or p_status not in ('pending','passed','failed') or p_evidence is null or char_length(trim(p_evidence)) not between 3 and 500 then raise exception 'Invalid check' using errcode='22023';end if;
 insert into proguard_private.ops_release_checks(check_key,status,evidence,actor_id) values(p_key,p_status,trim(p_evidence),auth.uid()) on conflict(check_key) do update set status=excluded.status,evidence=excluded.evidence,actor_id=excluded.actor_id,updated_at=clock_timestamp() returning id into i;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),i,'release_check',p_key||':'||p_status);return true;
end; $$;