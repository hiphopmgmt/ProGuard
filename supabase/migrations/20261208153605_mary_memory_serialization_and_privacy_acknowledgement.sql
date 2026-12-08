alter table proguard_private.mary_customer_links add column review_evidence_ref text check(char_length(review_evidence_ref)<=160),add column close_evidence_ref text check(char_length(close_evidence_ref)<=160);
create function proguard_private.mary_memory_lock_customer(p_customer uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare d uuid;
begin
 select department_id into d from public.customers where id=p_customer and archived_at is null for update;
 if auth.uid() is null or d is null or not public.can_access_crm(d) then raise exception 'Customer access denied' using errcode='42501';end if;
 return d;
end; $$;
revoke all on function proguard_private.mary_memory_lock_customer(uuid) from public,anon,authenticated,service_role;
create or replace function proguard_private.mary_link_customer(p_thread uuid,p_customer uuid,p_action text,p_evidence text) returns text language plpgsql security definer set search_path='' as $$
declare t proguard_private.mary_threads%rowtype;l proguard_private.mary_customer_links%rowtype;d uuid;a uuid:=auth.uid();
begin
 select * into t from proguard_private.mary_threads where id=p_thread for update;
 if a is null or not found or not public.can_access_crm(t.department_id) then raise exception 'Thread access denied' using errcode='42501';end if;
 if p_action is null or p_action not in ('propose','verify','reject','shared','revoke') or p_evidence is null or char_length(trim(p_evidence)) not between 3 and 160 then raise exception 'Invalid identity request' using errcode='22023';end if;
 if p_action in ('shared','revoke') and p_customer is not null then raise exception 'Unexpected customer identifier' using errcode='22023';end if;
 select * into l from proguard_private.mary_customer_links where thread_id=t.id and state in ('pending','verified','shared') for update;
 if p_action='propose' then
  d:=proguard_private.mary_memory_customer(p_customer);
  if d<>t.department_id then raise exception 'Cross-department identity denied' using errcode='42501';end if;
  if l.id is not null then
   if l.state='pending' and l.customer_id=p_customer and l.proposed_by=a then return 'pending';end if;
   raise exception 'Resolve existing identity first' using errcode='23514';
  end if;
  insert into proguard_private.mary_customer_links(thread_id,customer_id,state,evidence_ref,proposed_by) values(t.id,p_customer,'pending',trim(p_evidence),a);
 elsif p_action in ('verify','reject') then
  if not proguard_private.mary_memory_manager(t.department_id) or l.id is null or l.state<>'pending' or l.proposed_by=a or l.customer_id is distinct from p_customer then raise exception 'Independent identity review required' using errcode='42501';end if;
  d:=proguard_private.mary_memory_customer(l.customer_id);
  if d<>t.department_id then raise exception 'Scope mismatch' using errcode='42501';end if;
  update proguard_private.mary_customer_links set state=case when p_action='verify' then 'verified' else 'rejected' end,reviewed_by=a,review_evidence_ref=trim(p_evidence),verified_at=case when p_action='verify' then clock_timestamp() else null end,expires_at=case when p_action='verify' then clock_timestamp()+interval '90 days' else null end,closed_at=case when p_action='reject' then clock_timestamp() else null end where id=l.id;
 elsif p_action='shared' then
  if l.state='shared' then return 'shared';end if;
  if l.id is not null then update proguard_private.mary_customer_links set state='revoked',closed_at=clock_timestamp(),close_evidence_ref=trim(p_evidence) where id=l.id;end if;
  insert into proguard_private.mary_customer_links(thread_id,state,evidence_ref,proposed_by) values(t.id,'shared',trim(p_evidence),a);
 elsif p_action='revoke' then
  if l.id is null then return 'revoked';end if;
  if l.state='shared' and not proguard_private.mary_memory_manager(t.department_id) then raise exception 'Manager required' using errcode='42501';end if;
  update proguard_private.mary_customer_links set state='revoked',closed_at=clock_timestamp(),close_evidence_ref=trim(p_evidence) where id=l.id;
 end if;
 insert into proguard_private.mary_memory_events(customer_id,thread_id,actor_id,operation) values(coalesce(l.customer_id,p_customer),t.id,a,'identity_'||p_action);
 return case p_action when 'propose' then 'pending' when 'verify' then 'verified' when 'reject' then 'rejected' when 'shared' then 'shared' else 'revoked' end;
end; $$;
create or replace function proguard_private.mary_memory_write(p_customer uuid,p_field text,p_value text,p_evidence text,p_days integer) returns boolean language plpgsql security definer set search_path='' as $$
declare d uuid:=proguard_private.mary_memory_lock_customer(p_customer);a uuid:=auth.uid();v text:=trim(p_value);
begin
 if p_field is null or p_field not in ('language','format','treatment','contact_time','vessel','lodging','dining','table','budget','payment','occasion','interest','objection','commitment','accessibility','vip') or p_evidence is null or char_length(trim(p_evidence)) not between 3 and 160 then raise exception 'Invalid memory' using errcode='22023';end if;
 if p_field='vip' and not proguard_private.mary_memory_manager(d) then raise exception 'Manager required' using errcode='42501';end if;
 if p_value is null then
  delete from proguard_private.mary_customer_preferences where customer_id=p_customer and field=p_field;
  insert into proguard_private.mary_memory_events(customer_id,actor_id,operation,field) values(p_customer,a,'preference_removed',p_field);
  return true;
 end if;
 if p_days is null or p_days not between 1 and 365 or char_length(v) not between 1 and 240 or v ~ '[[:cntrl:]]' then raise exception 'Invalid preference' using errcode='22023';end if;
 if (p_field='language' and v not in ('pt-BR','en','es')) or (p_field='format' and v not in ('text','audio')) or (p_field='treatment' and v not in ('formal','neutral','informal')) or (p_field='vip' and v not in ('yes','no')) then raise exception 'Invalid controlled value' using errcode='22023';end if;
 -- Accessibility is a functional accommodation only; no clinical records, and explicit consent required.
 if p_field='accessibility' and not exists(select 1 from proguard_private.mary_customer_consents c where c.customer_id=p_customer and c.channel='erp' and c.purpose='accessibility' and c.status='granted' and c.expires_at>clock_timestamp()) then raise exception 'Accessibility consent required' using errcode='42501';end if;
 if exists(select 1 from proguard_private.mary_privacy_requests where customer_id=p_customer and kind in ('deletion','anonymization','restriction') and status in ('pending','reviewed')) then raise exception 'Privacy hold' using errcode='42501';end if;
 insert into proguard_private.mary_customer_preferences(customer_id,field,value,evidence_ref,confirmed_by,expires_at) values(p_customer,p_field,v,trim(p_evidence),a,clock_timestamp()+make_interval(days=>p_days))
 on conflict(customer_id,field) do update set value=excluded.value,evidence_ref=excluded.evidence_ref,confirmed_by=a,confirmed_at=clock_timestamp(),expires_at=excluded.expires_at;
 insert into proguard_private.mary_memory_events(customer_id,actor_id,operation,field) values(p_customer,a,'preference_confirmed',p_field);
 return true;
end; $$;
create or replace function proguard_private.mary_consent_write(p_customer uuid,p_channel text,p_purpose text,p_status text,p_evidence text,p_version text,p_source text,p_days integer) returns boolean language plpgsql security definer set search_path='' as $$
declare d uuid:=proguard_private.mary_memory_lock_customer(p_customer);a uuid:=auth.uid();
begin
 if p_channel is null or p_channel not in ('whatsapp','instagram','erp') or p_purpose is null or p_purpose not in ('personalization','service_updates','marketing','accessibility') or p_status is null or p_status not in ('granted','denied','revoked') or p_evidence is null or char_length(trim(p_evidence)) not between 3 and 160 or p_version is null or char_length(trim(p_version)) not between 1 and 80 or p_source is null or p_source not in ('customer_request','signed_record','verified_channel','staff_record') then raise exception 'Invalid consent' using errcode='22023';end if;
 if p_status='granted' and (not proguard_private.mary_memory_manager(d) or p_source='staff_record' or p_days is null or p_days not between 1 and 365 or exists(select 1 from proguard_private.mary_privacy_requests where customer_id=p_customer and kind in ('deletion','anonymization','restriction') and status in ('pending','reviewed'))) then raise exception 'Verified authorization required' using errcode='42501';end if;
 if p_purpose='accessibility' and p_channel<>'erp' then raise exception 'Accessibility restricted to ERP' using errcode='22023';end if;
 insert into proguard_private.mary_customer_consents(customer_id,channel,purpose,status,evidence_ref,notice_version,source,recorded_by,expires_at) values(p_customer,p_channel,p_purpose,p_status,trim(p_evidence),trim(p_version),p_source,a,case when p_status='granted' then clock_timestamp()+make_interval(days=>p_days) else null end)
 on conflict(customer_id,channel,purpose) do update set status=excluded.status,evidence_ref=excluded.evidence_ref,notice_version=excluded.notice_version,source=excluded.source,recorded_by=a,recorded_at=clock_timestamp(),expires_at=excluded.expires_at;
 if p_purpose='accessibility' and p_status<>'granted' then delete from proguard_private.mary_customer_preferences where customer_id=p_customer and field='accessibility';end if;
 insert into proguard_private.mary_memory_events(customer_id,actor_id,operation,field) values(p_customer,a,'consent_'||p_status,p_channel||':'||p_purpose);
 return true;
end; $$;
create or replace function proguard_private.mary_privacy_request(p_customer uuid,p_kind text,p_evidence text) returns uuid language plpgsql security definer set search_path='' as $$
declare d uuid:=proguard_private.mary_memory_lock_customer(p_customer);r uuid;
begin
 if p_kind is null or p_kind not in ('access','correction','deletion','anonymization','restriction') or p_evidence is null or char_length(trim(p_evidence)) not between 3 and 160 then raise exception 'Invalid privacy request' using errcode='22023';end if;
 insert into proguard_private.mary_privacy_requests(customer_id,kind,evidence_ref,requested_by) values(p_customer,p_kind,trim(p_evidence),auth.uid()) returning id into r;
 if p_kind in ('deletion','anonymization','restriction') then
  update proguard_private.mary_customer_consents set status='revoked',expires_at=null,recorded_at=clock_timestamp(),recorded_by=auth.uid(),evidence_ref=trim(p_evidence),source='customer_request' where customer_id=p_customer and status='granted';
 end if;
 insert into proguard_private.mary_memory_events(customer_id,actor_id,operation,field) values(p_customer,auth.uid(),'privacy_requested',p_kind);
 return r;
end; $$;
-- Review is an acknowledgement, never proof of deletion or resolution; restriction remains active.
create function proguard_private.mary_review_privacy(p_id uuid) returns boolean language plpgsql security definer set search_path='' as $$
declare r proguard_private.mary_privacy_requests%rowtype;d uuid;
begin
 select * into r from proguard_private.mary_privacy_requests where id=p_id for update;
 if not found then raise exception 'Access denied' using errcode='42501';end if;
 d:=proguard_private.mary_memory_lock_customer(r.customer_id);
 if not proguard_private.mary_memory_manager(d) or r.requested_by=auth.uid() then raise exception 'Independent review required' using errcode='42501';end if;
 if r.status='reviewed' then return true;end if;
 update proguard_private.mary_privacy_requests set status='reviewed',reviewed_by=auth.uid(),reviewed_at=clock_timestamp() where id=r.id;
 insert into proguard_private.mary_memory_events(customer_id,actor_id,operation,field) values(r.customer_id,auth.uid(),'privacy_review_acknowledged',r.kind);
 return true;
end; $$;
revoke all on function proguard_private.mary_review_privacy(uuid) from public,anon,authenticated,service_role;
grant execute on function proguard_private.mary_review_privacy(uuid) to authenticated;
create function public.mary_review_privacy(p_id uuid) returns boolean language sql security invoker set search_path='' as $$ select proguard_private.mary_review_privacy(p_id); $$;
revoke all on function public.mary_review_privacy(uuid) from public,anon,authenticated,service_role;
grant execute on function public.mary_review_privacy(uuid) to authenticated;
create or replace function proguard_private.mary_personalization(p_thread uuid) returns jsonb language sql stable security invoker set search_path='' as $$
 select jsonb_object_agg(p.field,p.value)
 from proguard_private.mary_customer_links l join proguard_private.mary_threads t on t.id=l.thread_id
 join public.customers c on c.id=l.customer_id and c.department_id=t.department_id and c.archived_at is null
 join proguard_private.mary_customer_consents a on a.customer_id=c.id and a.channel=t.channel and a.purpose='personalization' and a.status='granted' and a.expires_at>now()
 join proguard_private.mary_customer_preferences p on p.customer_id=c.id and p.field in ('language','treatment','format') and p.expires_at>now()
 where l.thread_id=p_thread and l.state='verified' and l.expires_at>now() and t.state='review_only'
 and not exists(select 1 from proguard_private.mary_privacy_requests r where r.customer_id=c.id and r.status in ('pending','reviewed') and r.kind in ('restriction','deletion','anonymization'));
$$;