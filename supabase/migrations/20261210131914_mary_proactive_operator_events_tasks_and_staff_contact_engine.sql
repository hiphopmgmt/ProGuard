
-- System-generated operational tasks and proactive notifications are not impersonated staff actions.
create table proguard_private.mary_proactive_jobs(
 id uuid primary key default gen_random_uuid(),
 department_id uuid not null references public.departments(id),
 kind text not null,
 source_revision bigint not null,
 state text not null default 'open' check(state in ('open','resolved')),
 task_id uuid references public.operational_tasks(id),
 created_at timestamptz not null default clock_timestamp(),
 resolved_at timestamptz,
 unique(department_id,kind,source_revision)
);
create unique index mary_proactive_one_open on proguard_private.mary_proactive_jobs(department_id,kind) where state='open';
alter table proguard_private.mary_proactive_jobs enable row level security;
revoke all on proguard_private.mary_proactive_jobs from public,anon,authenticated;
create table proguard_private.mary_proactive_errors(
 id bigint generated always as identity primary key, component text not null, code text not null, created_at timestamptz not null default clock_timestamp()
);
alter table proguard_private.mary_proactive_errors enable row level security;
revoke all on proguard_private.mary_proactive_errors from public,anon,authenticated;
create table proguard_private.mary_proactive_contacts(
 staff_user uuid primary key, thread_id uuid not null unique references proguard_private.mary_threads(id),
 consent_evidence text not null check(char_length(trim(consent_evidence)) between 3 and 400),
 template_id uuid references proguard_private.meta_send_assets(id), active boolean not null default true,
 verified_by uuid not null, updated_at timestamptz not null default clock_timestamp(), expires_at timestamptz not null
);
alter table proguard_private.mary_proactive_contacts enable row level security;
revoke all on proguard_private.mary_proactive_contacts from public,anon,authenticated;
alter table public.operational_tasks add column mary_system_source uuid references proguard_private.mary_proactive_jobs(id);
alter table public.operational_tasks alter column created_by drop not null;
alter table public.operational_tasks add constraint operational_task_origin_check check((created_by is not null and mary_system_source is null) or (created_by is null and mary_system_source is not null));
create unique index operational_task_mary_source_unique on public.operational_tasks(mary_system_source) where mary_system_source is not null;
create function proguard_private.mary_task_origin_immutable() returns trigger language plpgsql set search_path='' as $$
begin
 if (new.created_by,new.mary_system_source,new.department_id) is distinct from (old.created_by,old.mary_system_source,old.department_id) then raise exception 'Task origin is immutable' using errcode='42501';end if;
 return new;
end;$$;
create trigger mary_task_origin_immutable before update on public.operational_tasks for each row execute function proguard_private.mary_task_origin_immutable();
alter table proguard_private.meta_outbound add column auto_proactive_id uuid references proguard_private.mary_proactive_jobs(id);
alter table proguard_private.meta_outbound drop constraint meta_outbound_actor_or_public;
alter table proguard_private.meta_outbound add constraint meta_outbound_actor_or_public check(
 (auto_public_topic is null and auto_proactive_id is null and created_by is not null)
 or (auto_public_topic is not null and auto_proactive_id is null and created_by is null and approved_by is null and auto_knowledge_id is null and kind='text' and inbox_id is not null)
 or (auto_proactive_id is not null and auto_public_topic is null and created_by is null and approved_by is null and auto_knowledge_id is null and kind in ('text','template') and inbox_id is null)
);
create unique index meta_outbound_proactive_unique on proguard_private.meta_outbound(auto_proactive_id) where auto_proactive_id is not null;
create or replace function proguard_private.mary_proactive_enroll(p_staff uuid,p_thread uuid,p_template uuid,p_consent text,p_active boolean)
returns boolean language plpgsql security definer set search_path='' as $$
declare t proguard_private.mary_threads%rowtype; a uuid:=auth.uid();
begin
 if not proguard_private.ops_is_admin() then raise exception 'Super admin MFA required' using errcode='42501';end if;
 if p_staff is null or p_active is null then raise exception 'Invalid enrollment' using errcode='22023';end if;
 if not p_active then
  update proguard_private.mary_proactive_contacts set active=false,updated_at=clock_timestamp(),verified_by=a where staff_user=p_staff;
  if found then insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(a,p_staff,'mary_proactive_contact','revoked');return true;end if;
  return false;
 end if;
 if char_length(trim(coalesce(p_consent,''))) not between 3 and 400 or not exists(select 1 from public.memberships where user_id=p_staff and active and role in ('admin','manager','finance')) then raise exception 'Verified staff and consent required' using errcode='42501';end if;
 select * into t from proguard_private.mary_threads where id=p_thread and channel='whatsapp' and account_ref='1172289471849809' and recipient_ref='1418409091364984' and state='review_only';
 if not found or not exists(select 1 from proguard_private.channel_inbox i where i.channel=t.channel and i.provider_account_id=t.account_ref and i.provider_recipient_id=t.recipient_ref and i.sender_ref=t.sender_ref and i.department_id=t.department_id and i.provider_event_at<=now())
 or exists(select 1 from proguard_private.mary_customer_links l where l.thread_id=t.id and l.state in ('verified','pending','shared'))
 or exists(select 1 from proguard_private.meta_contact_blocks b where (b.channel,b.account_ref,b.recipient_ref,b.sender_ref)=(t.channel,t.account_ref,t.recipient_ref,t.sender_ref)) then raise exception 'Staff thread must be verified and separate from customer records' using errcode='42501';end if;
 if p_template is not null and not exists(select 1 from proguard_private.meta_send_assets s where s.id=p_template and (s.channel,s.account_ref,s.recipient_ref)=(t.channel,t.account_ref,t.recipient_ref) and s.kind='template' and s.active and s.expires_at>now()) then raise exception 'Active provider-approved template required' using errcode='23514';end if;
 insert into proguard_private.mary_proactive_contacts(staff_user,thread_id,template_id,consent_evidence,active,verified_by,expires_at)
 values(p_staff,p_thread,p_template,trim(p_consent),true,a,clock_timestamp()+interval '180 days')
 on conflict(staff_user) do update set thread_id=excluded.thread_id,template_id=excluded.template_id,consent_evidence=excluded.consent_evidence,active=true,verified_by=a,expires_at=excluded.expires_at,updated_at=clock_timestamp();
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(a,p_staff,'mary_proactive_contact','enrolled');
 return true;
end;$$;
create or replace function proguard_private.mary_proactive_target(p_job uuid,p_thread uuid default null)
returns table(thread_id uuid,department_id uuid,channel text,account_ref text,recipient_ref text,sender_ref text,kind text,body text,asset_id uuid,asset_snapshot jsonb)
language sql stable set search_path='' as $$
 select t.id,t.department_id,t.channel,t.account_ref,t.recipient_ref,t.sender_ref,
 case when proguard_private.meta_session(t.id)>now()+interval '60 seconds' then 'text' else 'template' end,
 case when proguard_private.meta_session(t.id)>now()+interval '60 seconds' then 'Olá! Aqui é a Mary, assistente da ProGuard. Há uma pendência operacional que requer atenção. Consulte a Central de Autonomia da Mary no ERP.' else null end,
 case when proguard_private.meta_session(t.id)>now()+interval '60 seconds' then null else s.id end,
 case when proguard_private.meta_session(t.id)>now()+interval '60 seconds' then null else jsonb_build_object('provider_ref',s.provider_ref,'language',s.language,'kind',s.kind,'label',s.label) end
 from proguard_private.mary_proactive_jobs j
 join proguard_private.ops_alerts al on al.department_id=j.department_id and al.kind=j.kind and al.state in ('open','escalated') and al.occurrence_count>0
 join public.memberships m on m.active and (m.role='admin' or (m.department_id=j.department_id and (m.role='manager' or (m.role='finance' and j.kind in ('finance_overdue','settlement_pending','payment_pending')))))
 join proguard_private.mary_proactive_contacts c on c.staff_user=m.user_id and c.active and c.expires_at>now()
 join proguard_private.mary_threads t on t.id=c.thread_id and t.state='review_only' and t.channel='whatsapp' and t.account_ref='1172289471849809' and t.recipient_ref='1418409091364984'
 join proguard_private.meta_channel_accounts a on (a.channel,a.provider_account_id,a.provider_recipient_id,a.department_id)=(t.channel,t.account_ref,t.recipient_ref,t.department_id) and a.active and a.outbound_enabled
 left join proguard_private.meta_send_assets s on s.id=c.template_id and (s.channel,s.account_ref,s.recipient_ref)=(t.channel,t.account_ref,t.recipient_ref) and s.kind='template' and s.active and s.expires_at>now()
 where j.id=p_job and j.state='open' and (p_thread is null or t.id=p_thread)
 and (proguard_private.meta_session(t.id)>now()+interval '60 seconds' or s.id is not null)
 and not exists(select 1 from proguard_private.meta_contact_blocks b where (b.channel,b.account_ref,b.recipient_ref,b.sender_ref)=(t.channel,t.account_ref,t.recipient_ref,t.sender_ref))
 and not exists(select 1 from proguard_private.mary_customer_links l where l.thread_id=t.id and l.state in ('verified','pending','shared'))
 order by case when m.role='manager' then 0 when m.role='finance' then 1 else 2 end,c.updated_at desc,t.id
 limit 1
$$;
create or replace function proguard_private.mary_proactive_eligible(p_id uuid) returns boolean language sql stable set search_path='' as $$
 select exists(select 1 from proguard_private.meta_outbound o cross join lateral proguard_private.mary_proactive_target(o.auto_proactive_id,o.thread_id) x where o.id=p_id and o.auto_proactive_id is not null and o.created_by is null and o.approved_by is null and o.inbox_id is null and (o.thread_id,o.department_id,o.channel,o.account_ref,o.recipient_ref,o.sender_ref,o.kind,o.body,o.asset_id,o.asset_snapshot) is not distinct from (x.thread_id,x.department_id,x.channel,x.account_ref,x.recipient_ref,x.sender_ref,x.kind,x.body,x.asset_id,x.asset_snapshot))
$$;
create or replace function proguard_private.mary_proactive_tick()
returns jsonb language plpgsql security definer set search_path='' as $$
declare r record; j record; t record; v_id uuid; v_task uuid; tasks integer:=0; sent integer:=0;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Service required' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended('mary-proactive',0));
 update proguard_private.mary_proactive_jobs j set state='resolved',resolved_at=clock_timestamp() where j.state='open' and not exists(select 1 from proguard_private.ops_alerts a where a.department_id=j.department_id and a.kind=j.kind and a.state in ('open','escalated') and a.occurrence_count>0);
 for r in select a.* from proguard_private.ops_alerts a where a.state in ('open','escalated') and a.occurrence_count>0
 and a.kind in ('booking_upcoming','payment_pending','quote_expiring','quote_expired','maintenance_overdue','inbox_waiting','delivery_uncertain','finance_overdue','settlement_pending')
 and not exists(select 1 from proguard_private.mary_proactive_jobs j where j.department_id=a.department_id and j.kind=a.kind and (j.state='open' or j.source_revision=a.revision))
 order by a.first_seen limit 30 loop
  v_id:=null;
  insert into proguard_private.mary_proactive_jobs(department_id,kind,source_revision) values(r.department_id,r.kind,r.revision) on conflict do nothing returning id into v_id;
  if v_id is null then continue;end if;
  -- Only reversible task creation, no changes to bookings, money, permissions or actual financial records.
  if r.kind in ('maintenance_overdue','inbox_waiting','delivery_uncertain','booking_upcoming','quote_expiring','quote_expired') then
   insert into public.operational_tasks(department_id,title,description,created_by,mary_system_source)
   values(r.department_id,case r.kind when 'maintenance_overdue' then 'Mary · Conferir manutenção atrasada' when 'inbox_waiting' then 'Mary · Revisar atendimentos pendentes' when 'delivery_uncertain' then 'Mary · Verificar entregas incertas' when 'booking_upcoming' then 'Mary · Preparar próximas reservas' when 'quote_expiring' then 'Mary · Revisar cotações a vencer' else 'Mary · Revisar cotações expiradas' end,'Tarefa automática gerada por alerta operacional do ERP. Consulte a Central de Autonomia e o módulo de origem; nenhuma cobrança, alteração de reserva ou aprovação foi executada.',null,v_id)
   returning id into v_task;
   update proguard_private.mary_proactive_jobs set task_id=v_task where id=v_id;
   insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(null,v_task,'operational_task','mary_system_created');tasks:=tasks+1;
  end if;
 end loop;
 for j in select x.* from proguard_private.mary_proactive_jobs x where x.state='open' and not exists(select 1 from proguard_private.meta_outbound o where o.auto_proactive_id=x.id) order by x.created_at limit 30 loop
  select * into t from proguard_private.mary_proactive_target(j.id,null);
  if not found then continue;end if;
  -- At most 3 proactive notices per recipient per rolling day and at least 30 minutes apart.
  if (select count(*) from proguard_private.meta_outbound o where o.thread_id=t.thread_id and o.auto_proactive_id is not null and o.created_at>now()-interval '24 hours')>=3 or exists(select 1 from proguard_private.meta_outbound o where o.thread_id=t.thread_id and o.auto_proactive_id is not null and o.created_at>now()-interval '30 minutes') then continue;end if;
  v_id:=null;
  insert into proguard_private.meta_outbound(thread_id,department_id,channel,account_ref,recipient_ref,sender_ref,kind,body,asset_id,asset_snapshot,status,request_key,created_by,approved_by,approved_at,auto_proactive_id,expires_at)
  values(t.thread_id,t.department_id,t.channel,t.account_ref,t.recipient_ref,t.sender_ref,t.kind,t.body,t.asset_id,t.asset_snapshot,'queued',gen_random_uuid(),null,null,clock_timestamp(),j.id,clock_timestamp()+interval '5 minutes') on conflict do nothing returning id into v_id;
  if v_id is null then continue;end if;
  if not proguard_private.mary_proactive_eligible(v_id) then update proguard_private.meta_outbound set status='cancelled',error_code='proactive_ineligible' where id=v_id;else sent:=sent+1;end if;
  insert into proguard_private.meta_send_audit(outbound_id,operation) values(v_id,'mary_proactive_evaluated');
 end loop;
 return jsonb_build_object('tasks_created',tasks,'notifications_queued',sent);
end;$$;
create or replace function proguard_private.mary_proactive_read() returns jsonb language plpgsql stable security definer set search_path='' as $$
declare a uuid:=auth.uid(); admin boolean:=proguard_private.ops_is_admin();
begin
 if a is null or not exists(select 1 from public.memberships m where m.user_id=a and m.active) then raise exception 'Staff access required' using errcode='42501';end if;
 return jsonb_build_object(
 'jobs',coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select j.id,d.name department,j.kind,j.state,j.task_id,j.created_at,j.resolved_at,coalesce(o.provider_status,o.status,'waiting_contact_or_window') delivery from proguard_private.mary_proactive_jobs j join public.departments d on d.id=j.department_id left join proguard_private.meta_outbound o on o.auto_proactive_id=j.id where admin or (j.kind not in ('finance_overdue','settlement_pending','payment_pending') and public.can_access_crm(j.department_id)) or (j.kind in ('finance_overdue','settlement_pending','payment_pending') and public.can_access_finance(j.department_id)) order by j.created_at desc limit 100)x),'[]'::jsonb),
 'contacts',case when admin then coalesce((select jsonb_agg(jsonb_build_object('staff_user',c.staff_user,'thread_id',c.thread_id,'template_id',c.template_id,'active',c.active,'expires_at',c.expires_at)) from proguard_private.mary_proactive_contacts c),'[]'::jsonb) else '[]'::jsonb end,
 'staff',case when admin then coalesce((select jsonb_agg(jsonb_build_object('user_id',m.user_id,'role',m.role,'department',d.name)) from public.memberships m left join public.departments d on d.id=m.department_id where m.active and m.role in ('admin','manager','finance')),'[]'::jsonb) else '[]'::jsonb end,
 'threads',case when admin then coalesce((select jsonb_agg(to_jsonb(x)) from (select t.id,right(t.sender_ref,4) suffix,t.updated_at from proguard_private.mary_threads t where t.channel='whatsapp' and t.account_ref='1172289471849809' and t.recipient_ref='1418409091364984' and t.state='review_only' and not exists(select 1 from proguard_private.mary_customer_links l where l.thread_id=t.id and l.state in ('verified','pending','shared')) and not exists(select 1 from proguard_private.meta_contact_blocks b where (b.channel,b.account_ref,b.recipient_ref,b.sender_ref)=(t.channel,t.account_ref,t.recipient_ref,t.sender_ref)) order by t.updated_at desc limit 100)x),'[]'::jsonb) else '[]'::jsonb end,
 'templates',case when admin then coalesce((select jsonb_agg(jsonb_build_object('id',s.id,'label',s.label,'provider_ref',s.provider_ref)) from proguard_private.meta_send_assets s where s.channel='whatsapp' and s.account_ref='1172289471849809' and s.recipient_ref='1418409091364984' and s.kind='template' and s.active and s.expires_at>now()),'[]'::jsonb) else '[]'::jsonb end);
end;$$;
create or replace function public.mary_proactive_enroll(p_staff uuid,p_thread uuid,p_template uuid,p_consent text,p_active boolean) returns boolean language sql security invoker set search_path='' as $$select proguard_private.mary_proactive_enroll(p_staff,p_thread,p_template,p_consent,p_active)$$;
create or replace function public.mary_proactive_read() returns jsonb language sql stable security invoker set search_path='' as $$select proguard_private.mary_proactive_read()$$;
revoke execute on function proguard_private.mary_task_origin_immutable(),proguard_private.mary_proactive_enroll(uuid,uuid,uuid,text,boolean),proguard_private.mary_proactive_target(uuid,uuid),proguard_private.mary_proactive_eligible(uuid),proguard_private.mary_proactive_tick(),proguard_private.mary_proactive_read(),public.mary_proactive_enroll(uuid,uuid,uuid,text,boolean),public.mary_proactive_read() from public,anon,authenticated;
grant execute on function proguard_private.mary_proactive_enroll(uuid,uuid,uuid,text,boolean),proguard_private.mary_proactive_read(),public.mary_proactive_enroll(uuid,uuid,uuid,text,boolean),public.mary_proactive_read() to authenticated;
CREATE OR REPLACE FUNCTION proguard_private.claim_meta_outbound(p_channel text, p_account text, p_recipient text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ 
declare o proguard_private.meta_outbound%rowtype;t proguard_private.mary_threads%rowtype;l uuid;
begin
 if (select auth.jwt()->>'role') is distinct from 'service_role' then raise exception 'Service required' using errcode='42501';end if;
 if not exists(select 1 from proguard_private.meta_channel_accounts a where a.channel=p_channel and a.provider_account_id=p_account and a.provider_recipient_id=p_recipient and a.active and a.outbound_enabled) then return null;end if;
 update proguard_private.meta_outbound set status='uncertain',error_code='lease_expired',lease=null,lease_until=null where channel=p_channel and account_ref=p_account and recipient_ref=p_recipient and status='sending' and lease_until<=clock_timestamp();
 for o in select * from proguard_private.meta_outbound where channel=p_channel and account_ref=p_account and recipient_ref=p_recipient and status='queued' and next_at<=clock_timestamp() order by next_at,id limit 20 for update skip locked loop
 select * into t from proguard_private.mary_threads where id=o.thread_id;
 if o.expires_at<=clock_timestamp() or o.attempts>=3 or (o.auto_proactive_id is not null and not proguard_private.mary_proactive_eligible(o.id)) or (o.auto_proactive_id is null and not proguard_private.meta_allowed(o.thread_id,o.kind,o.asset_id)) or (o.auto_public_topic is not null and not proguard_private.mary_public_outbound_eligible(o.id)) or (o.auto_proactive_id is null and o.auto_public_topic is null and (not exists(select 1 from public.memberships m where m.user_id=o.approved_by and m.active and (m.role='admin' or (m.role='manager' and m.department_id=o.department_id))) or not exists(select 1 from public.memberships m where m.user_id=o.created_by and m.active and (m.role='admin' or (m.role in ('manager','operator') and m.department_id=o.department_id))) or (o.auto_knowledge_id is not null and not proguard_private.mary_auto_eligible(o.id)))) or (t.state='human_owned' and t.owner_id is distinct from o.created_by) or (o.asset_id is not null and not exists(select 1 from proguard_private.meta_send_assets s where s.id=o.asset_id and jsonb_build_object('provider_ref',s.provider_ref,'language',s.language,'kind',s.kind,'label',s.label)=o.asset_snapshot)) then
 update proguard_private.meta_outbound set status='cancelled',error_code='eligibility_changed' where id=o.id;
 insert into proguard_private.meta_send_audit(outbound_id,operation) values(o.id,'eligibility_changed');continue;end if;
 l:=gen_random_uuid();
 update proguard_private.meta_outbound set status='sending',attempts=attempts+1,lease=l,lease_until=clock_timestamp()+interval '2 minutes' where id=o.id;
 insert into proguard_private.meta_send_audit(outbound_id,operation) values(o.id,'claimed');
 return jsonb_build_object('id',o.id,'lease',l,'channel',o.channel,'account',o.account_ref,'recipient',o.recipient_ref,'to',o.sender_ref,'kind',o.kind,'text',o.body,'asset',o.asset_snapshot,'attempt',o.attempts+1);
 end loop;return null;
end; $function$
;
CREATE OR REPLACE FUNCTION proguard_private.run_ops_tick(p_id uuid, p_source text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ declare v jsonb;n integer;e integer;c integer;l integer;proactive jsonb;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Service required' using errcode='42501';end if;
 if p_id is null or p_source is null or p_source not in ('worker','n8n') then raise exception 'Invalid run' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended('proguard-ops-tick',0));
 select result into v from proguard_private.ops_runs where id=p_id;if found then return v;end if;
 if exists(select 1 from proguard_private.ops_runs where created_at>clock_timestamp()-interval '30 seconds') then return jsonb_build_object('status','throttled');end if;
 e:=proguard_private.expire_booking_holds(100);
 update proguard_private.meta_outbound set status='uncertain',error_code='lease_expired',lease=null,lease_until=null where status='sending' and lease_until<=clock_timestamp();get diagnostics l=row_count;
 update proguard_private.meta_outbound set status='cancelled',error_code='queue_expired' where status in ('pending','queued') and expires_at<=clock_timestamp();get diagnostics c=row_count;
 n:=proguard_private.ops_scan();
 begin perform proguard_private.mary_improvement_tick(); exception when others then insert into proguard_private.mary_proactive_errors(component,code) values('improvement',SQLSTATE);end;
 begin proactive:=proguard_private.mary_proactive_tick(); exception when others then insert into proguard_private.mary_proactive_errors(component,code) values('proactive',SQLSTATE);proactive:=jsonb_build_object('status','failed');end;
 v:=jsonb_build_object('status','completed','expired_holds',e,'cancelled_messages',c,'uncertain_messages',l,'changed_alerts',n,'proactive',proactive);
 insert into proguard_private.ops_runs(id,source,result) values(p_id,p_source,v);return v;
end; $function$
;

