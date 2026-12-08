-- Sprint 22: customer identity, purpose-scoped consent, durable verified preferences.
create table proguard_private.mary_customer_links (
 id uuid primary key default gen_random_uuid(),
 thread_id uuid not null references proguard_private.mary_threads(id),
 customer_id uuid references public.customers(id),
 state text not null check(state in ('pending','verified','shared','revoked','rejected')),
 evidence_ref text not null check(char_length(trim(evidence_ref)) between 3 and 160),
 proposed_by uuid not null,
 reviewed_by uuid,
 created_at timestamptz not null default clock_timestamp(),
 verified_at timestamptz,
 expires_at timestamptz,
 closed_at timestamptz,
 check(state<>'verified' or (customer_id is not null and reviewed_by is not null and reviewed_by<>proposed_by and verified_at is not null and expires_at>verified_at)),
 check(state not in ('pending','verified') or customer_id is not null)
);
create unique index mary_link_one_current on proguard_private.mary_customer_links(thread_id) where state in ('pending','verified','shared');
create index mary_link_customer on proguard_private.mary_customer_links(customer_id,state);
alter table proguard_private.mary_customer_links enable row level security;
revoke all on proguard_private.mary_customer_links from public,anon,authenticated,service_role;
create table proguard_private.mary_customer_preferences (
 customer_id uuid not null references public.customers(id),
 field text not null check(field in ('language','format','treatment','contact_time','vessel','lodging','dining','table','budget','payment','occasion','interest','objection','commitment','accessibility','vip')),
 value text not null check(char_length(trim(value)) between 1 and 240),
 evidence_ref text not null check(char_length(trim(evidence_ref)) between 3 and 160),
 confirmed_by uuid not null,
 confirmed_at timestamptz not null default clock_timestamp(),
 expires_at timestamptz not null,
 primary key(customer_id,field)
);
alter table proguard_private.mary_customer_preferences enable row level security;
revoke all on proguard_private.mary_customer_preferences from public,anon,authenticated,service_role;
create table proguard_private.mary_customer_consents (
 customer_id uuid not null references public.customers(id),
 channel text not null check(channel in ('whatsapp','instagram','erp')),
 purpose text not null check(purpose in ('personalization','service_updates','marketing','accessibility')),
 status text not null check(status in ('granted','denied','revoked')),
 evidence_ref text not null check(char_length(trim(evidence_ref)) between 3 and 160),
 notice_version text not null check(char_length(trim(notice_version)) between 1 and 80),
 source text not null check(source in ('customer_request','signed_record','verified_channel','staff_record')),
 recorded_by uuid not null,
 recorded_at timestamptz not null default clock_timestamp(),
 expires_at timestamptz,
 primary key(customer_id,channel,purpose),
 check(status<>'granted' or expires_at>recorded_at)
);
alter table proguard_private.mary_customer_consents enable row level security;
revoke all on proguard_private.mary_customer_consents from public,anon,authenticated,service_role;
create table proguard_private.mary_memory_events (
 id uuid primary key default gen_random_uuid(),
 customer_id uuid references public.customers(id),
 thread_id uuid references proguard_private.mary_threads(id),
 actor_id uuid not null,
 operation text not null,
 field text,
 created_at timestamptz not null default clock_timestamp()
);
alter table proguard_private.mary_memory_events enable row level security;
revoke all on proguard_private.mary_memory_events from public,anon,authenticated,service_role;
create index mary_memory_events_customer on proguard_private.mary_memory_events(customer_id,created_at desc);
create table proguard_private.mary_privacy_requests (
 id uuid primary key default gen_random_uuid(),
 customer_id uuid not null references public.customers(id),
 kind text not null check(kind in ('access','correction','deletion','anonymization','restriction')),
 evidence_ref text not null check(char_length(trim(evidence_ref)) between 3 and 160),
 status text not null default 'pending' check(status in ('pending','reviewed')),
 requested_by uuid not null,
 reviewed_by uuid,
 created_at timestamptz not null default clock_timestamp(),
 reviewed_at timestamptz,
 check(status='pending' or (reviewed_by is not null and reviewed_by<>requested_by and reviewed_at is not null))
);
alter table proguard_private.mary_privacy_requests enable row level security;
revoke all on proguard_private.mary_privacy_requests from public,anon,authenticated,service_role;
create index mary_privacy_customer on proguard_private.mary_privacy_requests(customer_id,status);
-- Revalidate canonical customer scope and active status for every request.
create function proguard_private.mary_memory_customer(p_customer uuid) returns uuid language plpgsql stable security definer set search_path='' as $$
declare d uuid;
begin
 select department_id into d from public.customers where id=p_customer and archived_at is null;
 if auth.uid() is null or d is null or not public.can_access_crm(d) then raise exception 'Customer access denied' using errcode='42501';end if;
 return d;
end; $$;
revoke all on function proguard_private.mary_memory_customer(uuid) from public,anon,authenticated,service_role;
create function proguard_private.mary_memory_manager(p_dept uuid) returns boolean language sql stable security invoker set search_path='' as $$
 select coalesce(public.can_review_mary(p_dept,'customer_support'),false)
$$;
revoke all on function proguard_private.mary_memory_manager(uuid) from public,anon,authenticated,service_role;
create function proguard_private.mary_link_customer(p_thread uuid,p_customer uuid,p_action text,p_evidence text) returns text language plpgsql security definer set search_path='' as $$
declare t proguard_private.mary_threads%rowtype;l proguard_private.mary_customer_links%rowtype;d uuid;a uuid:=auth.uid();
begin
 select * into t from proguard_private.mary_threads where id=p_thread for update;
 if a is null or not found or not public.can_access_crm(t.department_id) then raise exception 'Thread access denied' using errcode='42501';end if;
 if p_action is null or p_action not in ('propose','verify','reject','shared','revoke') or p_evidence is null or char_length(trim(p_evidence)) not between 3 and 160 then raise exception 'Invalid identity request' using errcode='22023';end if;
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
  update proguard_private.mary_customer_links set state=case when p_action='verify' then 'verified' else 'rejected' end,reviewed_by=a,verified_at=case when p_action='verify' then clock_timestamp() else null end,expires_at=case when p_action='verify' then clock_timestamp()+interval '90 days' else null end,closed_at=case when p_action='reject' then clock_timestamp() else null end where id=l.id;
 elsif p_action='shared' then
  if l.state='shared' then return 'shared';end if;
  if l.id is not null then update proguard_private.mary_customer_links set state='revoked',closed_at=clock_timestamp() where id=l.id;end if;
  insert into proguard_private.mary_customer_links(thread_id,state,evidence_ref,proposed_by) values(t.id,'shared',trim(p_evidence),a);
 elsif p_action='revoke' then
  if l.id is null then return 'revoked';end if;
  if l.state='shared' and not proguard_private.mary_memory_manager(t.department_id) then raise exception 'Manager required' using errcode='42501';end if;
  update proguard_private.mary_customer_links set state='revoked',closed_at=clock_timestamp() where id=l.id;
 end if;
 insert into proguard_private.mary_memory_events(customer_id,thread_id,actor_id,operation) values(coalesce(l.customer_id,p_customer),t.id,a,'identity_'||p_action);
 return case p_action when 'propose' then 'pending' when 'verify' then 'verified' when 'reject' then 'rejected' when 'shared' then 'shared' else 'revoked' end;
end; $$;
revoke all on function proguard_private.mary_link_customer(uuid,uuid,text,text) from public,anon,authenticated,service_role;
grant execute on function proguard_private.mary_link_customer(uuid,uuid,text,text) to authenticated;
create function public.mary_link_customer(p_thread uuid,p_customer uuid,p_action text,p_evidence text) returns text language sql security invoker set search_path='' as $$ select proguard_private.mary_link_customer(p_thread,p_customer,p_action,p_evidence); $$;
revoke all on function public.mary_link_customer(uuid,uuid,text,text) from public,anon,authenticated,service_role;
grant execute on function public.mary_link_customer(uuid,uuid,text,text) to authenticated;
create function proguard_private.mary_memory_write(p_customer uuid,p_field text,p_value text,p_evidence text,p_days integer) returns boolean language plpgsql security definer set search_path='' as $$
declare d uuid:=proguard_private.mary_memory_customer(p_customer);a uuid:=auth.uid();v text:=trim(p_value);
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
 if exists(select 1 from proguard_private.mary_privacy_requests where customer_id=p_customer and kind in ('deletion','anonymization','restriction') and status='pending') then raise exception 'Privacy hold' using errcode='42501';end if;
 insert into proguard_private.mary_customer_preferences(customer_id,field,value,evidence_ref,confirmed_by,expires_at) values(p_customer,p_field,v,trim(p_evidence),a,clock_timestamp()+make_interval(days=>p_days))
 on conflict(customer_id,field) do update set value=excluded.value,evidence_ref=excluded.evidence_ref,confirmed_by=a,confirmed_at=clock_timestamp(),expires_at=excluded.expires_at;
 insert into proguard_private.mary_memory_events(customer_id,actor_id,operation,field) values(p_customer,a,'preference_confirmed',p_field);
 return true;
end; $$;
revoke all on function proguard_private.mary_memory_write(uuid,text,text,text,integer) from public,anon,authenticated,service_role;
grant execute on function proguard_private.mary_memory_write(uuid,text,text,text,integer) to authenticated;
create function public.mary_memory_write(p_customer uuid,p_field text,p_value text,p_evidence text,p_days integer) returns boolean language sql security invoker set search_path='' as $$ select proguard_private.mary_memory_write(p_customer,p_field,p_value,p_evidence,p_days); $$;
revoke all on function public.mary_memory_write(uuid,text,text,text,integer) from public,anon,authenticated,service_role;
grant execute on function public.mary_memory_write(uuid,text,text,text,integer) to authenticated;
create function proguard_private.mary_consent_write(p_customer uuid,p_channel text,p_purpose text,p_status text,p_evidence text,p_version text,p_source text,p_days integer) returns boolean language plpgsql security definer set search_path='' as $$
declare d uuid:=proguard_private.mary_memory_customer(p_customer);a uuid:=auth.uid();
begin
 if p_channel is null or p_channel not in ('whatsapp','instagram','erp') or p_purpose is null or p_purpose not in ('personalization','service_updates','marketing','accessibility') or p_status is null or p_status not in ('granted','denied','revoked') or p_evidence is null or char_length(trim(p_evidence)) not between 3 and 160 or p_version is null or char_length(trim(p_version)) not between 1 and 80 or p_source is null or p_source not in ('customer_request','signed_record','verified_channel','staff_record') then raise exception 'Invalid consent' using errcode='22023';end if;
 if p_status='granted' and (not proguard_private.mary_memory_manager(d) or p_source='staff_record' or p_days is null or p_days not between 1 and 365 or exists(select 1 from proguard_private.mary_privacy_requests where customer_id=p_customer and kind in ('deletion','anonymization','restriction') and status='pending')) then raise exception 'Verified authorization required' using errcode='42501';end if;
 if p_purpose='accessibility' and p_channel<>'erp' then raise exception 'Accessibility restricted to ERP' using errcode='22023';end if;
 insert into proguard_private.mary_customer_consents(customer_id,channel,purpose,status,evidence_ref,notice_version,source,recorded_by,expires_at) values(p_customer,p_channel,p_purpose,p_status,trim(p_evidence),trim(p_version),p_source,a,case when p_status='granted' then clock_timestamp()+make_interval(days=>p_days) else null end)
 on conflict(customer_id,channel,purpose) do update set status=excluded.status,evidence_ref=excluded.evidence_ref,notice_version=excluded.notice_version,source=excluded.source,recorded_by=a,recorded_at=clock_timestamp(),expires_at=excluded.expires_at;
 if p_purpose='accessibility' and p_status<>'granted' then delete from proguard_private.mary_customer_preferences where customer_id=p_customer and field='accessibility';end if;
 insert into proguard_private.mary_memory_events(customer_id,actor_id,operation,field) values(p_customer,a,'consent_'||p_status,p_channel||':'||p_purpose);
 return true;
end; $$;
revoke all on function proguard_private.mary_consent_write(uuid,text,text,text,text,text,text,integer) from public,anon,authenticated,service_role;
grant execute on function proguard_private.mary_consent_write(uuid,text,text,text,text,text,text,integer) to authenticated;
create function public.mary_consent_write(p_customer uuid,p_channel text,p_purpose text,p_status text,p_evidence text,p_version text,p_source text,p_days integer) returns boolean language sql security invoker set search_path='' as $$ select proguard_private.mary_consent_write(p_customer,p_channel,p_purpose,p_status,p_evidence,p_version,p_source,p_days); $$;
revoke all on function public.mary_consent_write(uuid,text,text,text,text,text,text,integer) from public,anon,authenticated,service_role;
grant execute on function public.mary_consent_write(uuid,text,text,text,text,text,text,integer) to authenticated;
create function proguard_private.mary_privacy_request(p_customer uuid,p_kind text,p_evidence text) returns uuid language plpgsql security definer set search_path='' as $$
declare d uuid:=proguard_private.mary_memory_customer(p_customer);r uuid;
begin
 if p_kind is null or p_kind not in ('access','correction','deletion','anonymization','restriction') or p_evidence is null or char_length(trim(p_evidence)) not between 3 and 160 then raise exception 'Invalid privacy request' using errcode='22023';end if;
 insert into proguard_private.mary_privacy_requests(customer_id,kind,evidence_ref,requested_by) values(p_customer,p_kind,trim(p_evidence),auth.uid()) returning id into r;
 if p_kind in ('deletion','anonymization','restriction') then
  update proguard_private.mary_customer_consents set status='revoked',expires_at=null,recorded_at=clock_timestamp(),recorded_by=auth.uid(),evidence_ref=trim(p_evidence),source='customer_request' where customer_id=p_customer and status='granted';
 end if;
 insert into proguard_private.mary_memory_events(customer_id,actor_id,operation,field) values(p_customer,auth.uid(),'privacy_requested',p_kind);
 return r;
end; $$;
revoke all on function proguard_private.mary_privacy_request(uuid,text,text) from public,anon,authenticated,service_role;
grant execute on function proguard_private.mary_privacy_request(uuid,text,text) to authenticated;
create function public.mary_privacy_request(p_customer uuid,p_kind text,p_evidence text) returns uuid language sql security invoker set search_path='' as $$ select proguard_private.mary_privacy_request(p_customer,p_kind,p_evidence); $$;
revoke all on function public.mary_privacy_request(uuid,text,text) from public,anon,authenticated,service_role;
grant execute on function public.mary_privacy_request(uuid,text,text) to authenticated;
-- Minimal verified context; no personal name, records or financial data exposed to a channel.
create function proguard_private.mary_personalization(p_thread uuid) returns jsonb language sql stable security invoker set search_path='' as $$
 select jsonb_object_agg(p.field,p.value)
 from proguard_private.mary_customer_links l join proguard_private.mary_threads t on t.id=l.thread_id
 join public.customers c on c.id=l.customer_id and c.department_id=t.department_id and c.archived_at is null
 join proguard_private.mary_customer_consents a on a.customer_id=c.id and a.channel=t.channel and a.purpose='personalization' and a.status='granted' and a.expires_at>now()
 join proguard_private.mary_customer_preferences p on p.customer_id=c.id and p.field in ('language','treatment','format') and p.expires_at>now()
 where l.thread_id=p_thread and l.state='verified' and l.expires_at>now() and t.state='review_only'
 and not exists(select 1 from proguard_private.mary_privacy_requests r where r.customer_id=c.id and r.status='pending' and r.kind in ('restriction','deletion','anonymization'));
$$;
revoke all on function proguard_private.mary_personalization(uuid) from public,anon,authenticated,service_role;
create function proguard_private.mary_thread_identity(p_thread uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare t proguard_private.mary_threads%rowtype;l proguard_private.mary_customer_links%rowtype;c public.customers%rowtype;
begin
 select * into t from proguard_private.mary_threads where id=p_thread;
 if auth.uid() is null or not found or not public.can_access_crm(t.department_id) then raise exception 'Thread access denied' using errcode='42501';end if;
 select * into l from proguard_private.mary_customer_links where thread_id=t.id and state in ('pending','verified','shared');
 if not found then return jsonb_build_object('state','unknown','department_id',t.department_id);end if;
 if l.customer_id is not null then select * into c from public.customers where id=l.customer_id and department_id=t.department_id and archived_at is null;end if;
 return jsonb_build_object('state',case when l.state='verified' and (l.expires_at<=now() or c.id is null) then 'expired' else l.state end,'department_id',t.department_id,'customer_id',c.id,'customer_name',c.name,'can_review',proguard_private.mary_memory_manager(t.department_id) and l.proposed_by<>auth.uid(),'expires_at',l.expires_at,'personalization',proguard_private.mary_personalization(t.id));
end; $$;
revoke all on function proguard_private.mary_thread_identity(uuid) from public,anon,authenticated,service_role;
grant execute on function proguard_private.mary_thread_identity(uuid) to authenticated;
create function public.mary_thread_identity(p_thread uuid) returns jsonb language sql stable security invoker set search_path='' as $$ select proguard_private.mary_thread_identity(p_thread); $$;
revoke all on function public.mary_thread_identity(uuid) from public,anon,authenticated,service_role;
grant execute on function public.mary_thread_identity(uuid) to authenticated;
-- Read-time greeting personalization only, always reviewed; no stored stale personalized text.
create or replace function proguard_private.staff_mary_triage() returns table(inbox_id uuid,thread_id uuid,intent text,reason text,draft text,thread_state text,owned_by_me boolean,created_at timestamptz)
language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null then raise exception 'Access denied' using errcode='42501';end if;
 return query select d.inbox_id,t.id,d.intent,d.reason,case when t.state='review_only'
 and not exists(select 1 from proguard_private.mary_thread_events e where e.thread_id=t.id and e.action='takeover' and e.created_at>=d.created_at)
 and (d.knowledge_id is null or exists(select 1 from public.mary_knowledge k where k.id=d.knowledge_id and k.status='published' and k.audience='external_review' and k.department_id=t.department_id))
 then case when d.intent='greeting' and d.draft is not null and p.ctx->>'treatment'='formal' and d.created_at>=l.verified_at then case when d.reason='recognized_greeting_en' then 'Good day. I am Mary, ProGuard’s assistant. How may I assist you?' else 'Olá. Sou Mary, assistente da ProGuard. Como posso auxiliá-lo?' end else d.draft end else null end,
 t.state,coalesce(t.owner_id=auth.uid(),false),d.created_at
 from proguard_private.mary_inbound_drafts d join proguard_private.mary_threads t on t.id=d.thread_id
 left join proguard_private.mary_customer_links l on l.thread_id=t.id and l.state='verified' and l.expires_at>now()
 left join lateral (select proguard_private.mary_personalization(t.id) ctx) p on true
 where public.can_access_crm(t.department_id) order by d.created_at desc,d.inbox_id limit 100;
end; $$;
-- Customer 360: canonical CRM, scoped bookings, linked post-verification interaction history, consent and preferences.
create function proguard_private.mary_customer_360(p_customer uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare d uuid:=proguard_private.mary_memory_customer(p_customer);c public.customers%rowtype;out jsonb;finance jsonb:=null;
begin
 select * into c from public.customers where id=p_customer and archived_at is null;
 if public.can_access_finance(d) then
 select jsonb_build_object('verified_receipts_minor',coalesce(sum(m.amount_minor),0)::text,'currency','BRL','basis','verified_booking_receipts_only') into finance
 from proguard_private.bookings b join proguard_private.booking_payment_terms t on t.booking_id=b.id join public.finance_obligations o on o.draft_id=t.draft_id and o.department_id=d and o.direction='receivable' join public.finance_cash_movements m on m.obligation_id=o.id and m.department_id=d and m.direction='receivable'
 where b.customer_id=c.id and b.department_id=d;
 end if;
 select jsonb_build_object('customer',jsonb_build_object('id',c.id,'name',c.name,'email',c.email,'phone',c.phone,'department_id',d,'created_at',c.created_at),
 'bookings',coalesce((select jsonb_agg(to_jsonb(x) order by x.service_start desc) from (select b.id,b.kind,b.status,b.service_start,b.service_end from proguard_private.bookings b where b.customer_id=c.id and b.department_id=d order by b.service_start desc limit 50)x),'[]'::jsonb),
 'booking_count',(select count(*) from proguard_private.bookings b where b.customer_id=c.id and b.department_id=d),
 'completed_count',(select count(*) from proguard_private.bookings b where b.customer_id=c.id and b.department_id=d and b.status='COMPLETED'),
 'notes',coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select n.id,n.body,n.created_at from public.crm_notes n where n.customer_id=c.id order by n.created_at desc limit 20)x),'[]'::jsonb),
 'preferences',coalesce((select jsonb_agg(jsonb_build_object('field',p.field,'value',p.value,'confirmed_at',p.confirmed_at,'expires_at',p.expires_at) order by p.field) from proguard_private.mary_customer_preferences p where p.customer_id=c.id and p.expires_at>now() and (p.field<>'accessibility' or exists(select 1 from proguard_private.mary_customer_consents a where a.customer_id=c.id and a.channel='erp' and a.purpose='accessibility' and a.status='granted' and a.expires_at>now()))),'[]'::jsonb),
 'consents',coalesce((select jsonb_agg(jsonb_build_object('channel',a.channel,'purpose',a.purpose,'status',case when a.status='granted' and a.expires_at<=now() then 'expired' else a.status end,'notice_version',a.notice_version,'source',a.source,'recorded_at',a.recorded_at,'expires_at',a.expires_at) order by a.channel,a.purpose) from proguard_private.mary_customer_consents a where a.customer_id=c.id),'[]'::jsonb),
 'channels',coalesce((select jsonb_agg(jsonb_build_object('thread_id',t.id,'channel',t.channel,'verified_at',l.verified_at,'expires_at',l.expires_at)) from proguard_private.mary_customer_links l join proguard_private.mary_threads t on t.id=l.thread_id where l.customer_id=c.id and l.state='verified' and l.expires_at>now() and t.department_id=d),'[]'::jsonb),
 'interactions',coalesce((select jsonb_agg(to_jsonb(x) order by x.received_at desc) from (select i.id,i.channel,i.message_kind,i.received_at,i.status,m.intent from proguard_private.mary_customer_links l join proguard_private.mary_threads t on t.id=l.thread_id join proguard_private.mary_inbound_drafts m on m.thread_id=t.id join proguard_private.channel_inbox i on i.id=m.inbox_id where l.customer_id=c.id and l.state='verified' and l.expires_at>now() and t.department_id=d and i.department_id=d and i.received_at>=l.verified_at order by i.received_at desc limit 30)x),'[]'::jsonb),
 'privacy_requests',coalesce((select jsonb_agg(jsonb_build_object('id',r.id,'kind',r.kind,'status',r.status,'created_at',r.created_at) order by r.created_at desc) from proguard_private.mary_privacy_requests r where r.customer_id=c.id),'[]'::jsonb),
 'finance',finance,'can_manage',proguard_private.mary_memory_manager(d)) into out;
 return out;
end; $$;
revoke all on function proguard_private.mary_customer_360(uuid) from public,anon,authenticated,service_role;
grant execute on function proguard_private.mary_customer_360(uuid) to authenticated;
create function public.mary_customer_360(p_customer uuid) returns jsonb language sql stable security invoker set search_path='' as $$ select proguard_private.mary_customer_360(p_customer); $$;
revoke all on function public.mary_customer_360(uuid) from public,anon,authenticated,service_role;
grant execute on function public.mary_customer_360(uuid) to authenticated;
create function proguard_private.prune_mary_customer_preferences() returns bigint language plpgsql security invoker set search_path='' as $$
declare n bigint;
begin delete from proguard_private.mary_customer_preferences where expires_at<=clock_timestamp();get diagnostics n=row_count;return n;end; $$;
revoke all on function proguard_private.prune_mary_customer_preferences() from public,anon,authenticated,service_role;
