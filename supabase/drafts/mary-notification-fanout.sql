-- Review candidate only; no runtime activation or historical event replay.
-- Explicit per-department, per-event subscriptions; existing authorization remains authoritative.
create table proguard_private.mary_notification_routes(
 staff_user uuid not null references proguard_private.mary_proactive_contacts(staff_user),
 department_id uuid not null references public.departments(id),
 kind text not null check(kind in ('booking_upcoming','payment_pending','quote_expiring','quote_expired','maintenance_overdue','inbox_waiting','delivery_uncertain','finance_overdue','settlement_pending','nautical_documents','nautical_pilots','nautical_operations','nautical_launch_requested','nautical_preparing','nautical_ready','nautical_departed','nautical_ascent','nautical_returned')),
 enabled boolean not null default false,
 consent_reference text not null check(char_length(trim(consent_reference)) between 3 and 400),
 updated_by uuid not null,
 updated_at timestamptz not null default clock_timestamp(),
 primary key(staff_user,department_id,kind)
);
alter table proguard_private.mary_notification_routes enable row level security;
revoke all on proguard_private.mary_notification_routes from public,anon,authenticated,service_role;
alter table proguard_private.mary_proactive_jobs add column source_event_id uuid unique references proguard_private.nautical_events(id);
create sequence proguard_private.mary_notification_event_seq;
revoke all on sequence proguard_private.mary_notification_event_seq from public,anon,authenticated,service_role;
drop index proguard_private.mary_proactive_one_open;
create unique index mary_proactive_one_open on proguard_private.mary_proactive_jobs(department_id,kind) where state='open' and source_event_id is null;
drop index proguard_private.meta_outbound_proactive_unique;
-- Same actual destination can never receive the same event twice, even via a new thread.
create unique index meta_outbound_proactive_unique on proguard_private.meta_outbound(auto_proactive_id,channel,account_ref,recipient_ref,sender_ref) where auto_proactive_id is not null;
create function proguard_private.mary_notification_event_kind(p_op text,p_next text) returns text language sql immutable security invoker set search_path='' as $$
 select case when p_op='request' then 'nautical_launch_requested'
 when p_op='advance' then case p_next when 'preparing' then 'nautical_preparing' when 'ready' then 'nautical_ready' when 'navigating' then 'nautical_departed' when 'ascent' then 'nautical_ascent' when 'returned' then 'nautical_returned' end end
$$;
create function proguard_private.mary_notification_kind_label(p_kind text) returns text language sql immutable security invoker set search_path='' as $$
 select case p_kind when 'nautical_launch_requested' then 'Solicitação de descida' when 'nautical_preparing' then 'Preparação iniciada' when 'nautical_ready' then 'Embarcação pronta' when 'nautical_departed' then 'Saída registrada' when 'nautical_ascent' then 'Subida solicitada' when 'nautical_returned' then 'Retorno registrado' else 'Pendência operacional' end
$$;
create function proguard_private.mary_notification_route_set(p_staff uuid,p_dept uuid,p_kind text,p_enabled boolean,p_evidence text) returns boolean language plpgsql security definer set search_path='' as $$
begin
 if not proguard_private.ops_is_admin() or p_enabled is null or char_length(trim(coalesce(p_evidence,''))) not between 3 and 400 then raise exception 'Explicit admin MFA and evidence required' using errcode='42501';end if;
 if not exists(select 1 from proguard_private.mary_proactive_contacts c where c.staff_user=p_staff and (not p_enabled or (c.active and c.expires_at>now()))) or not exists(select 1 from public.memberships m where m.user_id=p_staff and m.active and (m.role='admin' or (m.department_id=p_dept and (m.role='manager' or (m.role='finance' and p_kind in ('finance_overdue','settlement_pending','payment_pending')))))) then raise exception 'Contact or scope invalid' using errcode='42501';end if;
 insert into proguard_private.mary_notification_routes(staff_user,department_id,kind,enabled,consent_reference,updated_by)
 values(p_staff,p_dept,p_kind,p_enabled,trim(p_evidence),auth.uid())
 on conflict(staff_user,department_id,kind) do update set enabled=excluded.enabled,consent_reference=excluded.consent_reference,updated_by=excluded.updated_by,updated_at=clock_timestamp();
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),p_staff,'mary_notification_route',case when p_enabled then 'enabled' else 'disabled' end);
 return true;
end;$$;
create function public.mary_notification_route_set(p_staff uuid,p_dept uuid,p_kind text,p_enabled boolean,p_evidence text) returns boolean language sql security invoker set search_path='' as $$select proguard_private.mary_notification_route_set(p_staff,p_dept,p_kind,p_enabled,p_evidence)$$;
revoke all on function proguard_private.mary_notification_event_kind(text,text),proguard_private.mary_notification_kind_label(text),proguard_private.mary_notification_route_set(uuid,uuid,text,boolean,text),public.mary_notification_route_set(uuid,uuid,text,boolean,text) from public,anon,authenticated,service_role;
grant execute on function proguard_private.mary_notification_route_set(uuid,uuid,text,boolean,text),public.mary_notification_route_set(uuid,uuid,text,boolean,text) to authenticated;

CREATE OR REPLACE FUNCTION proguard_private.mary_proactive_target(p_job uuid, p_thread uuid DEFAULT NULL::uuid)
 RETURNS TABLE(thread_id uuid, department_id uuid, channel text, account_ref text, recipient_ref text, sender_ref text, kind text, body text, asset_id uuid, asset_snapshot jsonb)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select t.id,t.department_id,t.channel,t.account_ref,t.recipient_ref,t.sender_ref,
 case when proguard_private.meta_session(t.id)>now()+interval '60 seconds' then 'text' else 'template' end,
 case when proguard_private.meta_session(t.id)>now()+interval '60 seconds' then case when j.source_event_id is null then 'Olá! Aqui é a Mary, assistente da ProGuard. Há uma pendência operacional que requer atenção. Consulte a Central de Autonomia da Mary no ERP.' else 'Mary · '||proguard_private.mary_notification_kind_label(j.kind)||'. Consulte o registro da embarcação na Central de Autonomia do ERP. Nenhuma movimentação foi autorizada por esta mensagem.' end else null end,
 case when proguard_private.meta_session(t.id)>now()+interval '60 seconds' then null else s.id end,
 case when proguard_private.meta_session(t.id)>now()+interval '60 seconds' then null else jsonb_build_object('provider_ref',s.provider_ref,'language',s.language,'kind',s.kind,'label',s.label) end
 from proguard_private.mary_proactive_jobs j
 left join proguard_private.ops_alerts al on j.source_event_id is null and al.department_id=j.department_id and al.kind=j.kind and al.state in ('open','escalated') and al.occurrence_count>0
 join public.memberships m on m.active and (m.role='admin' or (m.department_id=j.department_id and (m.role='manager' or (m.role='finance' and j.kind in ('finance_overdue','settlement_pending','payment_pending')))))
 join proguard_private.mary_proactive_contacts c on c.staff_user=m.user_id and c.active and c.expires_at>now()
 join proguard_private.mary_threads t on t.id=c.thread_id and t.state='review_only' and t.channel='whatsapp' and t.account_ref='1172289471849809' and t.recipient_ref='1418409091364984'
 join proguard_private.meta_channel_accounts a on (a.channel,a.provider_account_id,a.provider_recipient_id,a.department_id)=(t.channel,t.account_ref,t.recipient_ref,t.department_id) and a.active and a.outbound_enabled
 left join proguard_private.meta_send_assets s on s.id=c.template_id and (s.channel,s.account_ref,s.recipient_ref)=(t.channel,t.account_ref,t.recipient_ref) and s.kind='template' and s.active and s.expires_at>now()
 where j.id=p_job and j.state='open' and (p_thread is null or t.id=p_thread)
 and (al.department_id is not null or (j.source_event_id is not null and exists(
   select 1 from proguard_private.nautical_events e join proguard_private.nautical_cycles cy on cy.id=e.cycle_id and cy.vessel_id=e.vessel_id join proguard_private.nautical_vessels v on v.id=e.vessel_id
   where e.id=j.source_event_id and v.department_id=j.department_id and e.created_at>now()-interval '30 minutes' and e.created_at<=now()
   and cy.stage=case when e.operation='request' then 'requested' else e.next_stage end)))

 and (
  exists(select 1 from proguard_private.mary_notification_routes nr where nr.staff_user=c.staff_user and nr.department_id=j.department_id and nr.kind=j.kind and nr.enabled and nr.updated_at<=j.created_at)
  or (j.source_event_id is null and not exists(select 1 from proguard_private.mary_notification_routes nr where nr.department_id=j.department_id and nr.kind=j.kind))
 )
 and (proguard_private.meta_session(t.id)>now()+interval '60 seconds' or s.id is not null)
 and not exists(select 1 from proguard_private.meta_contact_blocks b where (b.channel,b.account_ref,b.recipient_ref,b.sender_ref)=(t.channel,t.account_ref,t.recipient_ref,t.sender_ref))
 and not exists(select 1 from proguard_private.mary_customer_links l where l.thread_id=t.id and l.state in ('verified','pending','shared'))
 order by case when m.role='manager' then 0 when m.role='finance' then 1 else 2 end,c.updated_at desc,t.id
 limit 1
$function$;
CREATE OR REPLACE FUNCTION proguard_private.mary_proactive_tick()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r record; v_job record; t record; v_id uuid; v_task uuid; v_limit integer:=0; tasks integer:=0; sent integer:=0;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Service required' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended('mary-proactive',0));
 update proguard_private.mary_proactive_jobs j set state='resolved',resolved_at=clock_timestamp() where j.state='open' and j.source_event_id is null and not exists(select 1 from proguard_private.ops_alerts a where a.department_id=j.department_id and a.kind=j.kind and a.state in ('open','escalated') and a.occurrence_count>0);
 for r in select a.* from proguard_private.ops_alerts a where a.state in ('open','escalated') and a.occurrence_count>0
 and a.kind in ('booking_upcoming','payment_pending','quote_expiring','quote_expired','maintenance_overdue','inbox_waiting','delivery_uncertain','finance_overdue','settlement_pending','nautical_documents','nautical_pilots','nautical_operations')
 and not exists(select 1 from proguard_private.mary_proactive_jobs j where j.department_id=a.department_id and j.kind=a.kind and (j.state='open' or j.source_revision=a.revision))
 order by a.first_seen limit 30 loop
  v_id:=null;
  insert into proguard_private.mary_proactive_jobs(department_id,kind,source_revision) values(r.department_id,r.kind,r.revision) on conflict do nothing returning id into v_id;
  if v_id is null then continue;end if;
  -- Only reversible task creation, no changes to bookings, money, permissions or actual financial records.
  if r.kind in ('maintenance_overdue','inbox_waiting','delivery_uncertain','booking_upcoming','quote_expiring','quote_expired','nautical_documents','nautical_pilots','nautical_operations') then
   insert into public.operational_tasks(department_id,title,description,created_by,mary_system_source)
   values(r.department_id,case r.kind when 'maintenance_overdue' then 'Mary · Conferir manutenção atrasada' when 'inbox_waiting' then 'Mary · Revisar atendimentos pendentes' when 'delivery_uncertain' then 'Mary · Verificar entregas incertas' when 'booking_upcoming' then 'Mary · Preparar próximas reservas' when 'quote_expiring' then 'Mary · Revisar cotações a vencer' when 'nautical_documents' then 'Mary · Revisar documentos náuticos' when 'nautical_pilots' then 'Mary · Conferir habilitações dos pilotos' when 'nautical_operations' then 'Mary · Revisar alertas da operação náutica' else 'Mary · Revisar cotações expiradas' end,'Tarefa automática gerada por alerta operacional do ERP. Consulte a Central de Autonomia e o módulo de origem; nenhuma cobrança, alteração de reserva ou aprovação foi executada.',null,v_id)
   returning id into v_task;
   update proguard_private.mary_proactive_jobs set task_id=v_task where id=v_id;
   insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(null,v_task,'operational_task','mary_system_created');tasks:=tasks+1;
  end if;
 end loop;
 -- Only recent, real domain events. Never backfill old movements or create a physical action.
 update proguard_private.mary_proactive_jobs j set state='resolved',resolved_at=clock_timestamp() where j.state='open' and j.source_event_id is not null and (j.created_at<=clock_timestamp()-interval '30 minutes' or not exists(select 1 from proguard_private.nautical_events e join proguard_private.nautical_cycles c on c.id=e.cycle_id where e.id=j.source_event_id and c.stage=case when e.operation='request' then 'requested' else e.next_stage end));
 insert into proguard_private.mary_proactive_jobs(department_id,kind,source_revision,source_event_id)
 select v.department_id,proguard_private.mary_notification_event_kind(e.operation,e.next_stage),nextval('proguard_private.mary_notification_event_seq'),e.id
 from proguard_private.nautical_events e join proguard_private.nautical_vessels v on v.id=e.vessel_id join proguard_private.nautical_cycles c on c.id=e.cycle_id and c.vessel_id=v.id
 where e.created_at>clock_timestamp()-interval '5 minutes' and e.created_at<=clock_timestamp()
 and c.stage=case when e.operation='request' then 'requested' else e.next_stage end
 and proguard_private.mary_notification_event_kind(e.operation,e.next_stage) is not null
 and not exists(select 1 from proguard_private.mary_proactive_jobs j where j.source_event_id=e.id)
 order by e.created_at,e.id limit 30 on conflict do nothing;
 for v_job in select x.* from proguard_private.mary_proactive_jobs x where x.state='open' order by x.created_at desc,x.id limit 100 loop
  -- Explicit subscription mode fans out to distinct verified contacts; otherwise preserve legacy one-recipient behavior.
  for t in
   select distinct on (x.channel,x.account_ref,x.recipient_ref,x.sender_ref) x.*
   from (
    select y.* from proguard_private.mary_notification_routes nr join proguard_private.mary_proactive_contacts c on c.staff_user=nr.staff_user
     cross join lateral proguard_private.mary_proactive_target(v_job.id,c.thread_id) y
    where nr.department_id=v_job.department_id and nr.kind=v_job.kind and nr.enabled
    union all
    select y.* from proguard_private.mary_proactive_target(v_job.id,null) y
    where v_job.source_event_id is null and not exists(select 1 from proguard_private.mary_notification_routes nr where nr.department_id=v_job.department_id and nr.kind=v_job.kind)
   ) x
   where not exists(select 1 from proguard_private.meta_outbound o where o.auto_proactive_id=v_job.id and (o.channel,o.account_ref,o.recipient_ref,o.sender_ref)=(x.channel,x.account_ref,x.recipient_ref,x.sender_ref))
   and (v_job.source_event_id is not null or exists(select 1 from proguard_private.mary_notification_routes nr where nr.department_id=v_job.department_id and nr.kind=v_job.kind) or not exists(select 1 from proguard_private.meta_outbound o where o.auto_proactive_id=v_job.id))
   order by x.channel,x.account_ref,x.recipient_ref,x.sender_ref,x.thread_id limit 20
  loop
  exit when v_limit>=30;
    -- At most 3 proactive notices per recipient per rolling day and at least 30 minutes apart.
  if (select count(*) from proguard_private.meta_outbound o where o.thread_id=t.thread_id and o.auto_proactive_id is not null and o.created_at>now()-interval '24 hours')>=3 or exists(select 1 from proguard_private.meta_outbound o where o.thread_id=t.thread_id and o.auto_proactive_id is not null and o.created_at>now()-interval '30 minutes') then continue;end if;
  v_limit:=v_limit+1;
  v_id:=null;
  insert into proguard_private.meta_outbound(thread_id,department_id,channel,account_ref,recipient_ref,sender_ref,kind,body,asset_id,asset_snapshot,status,request_key,created_by,approved_by,approved_at,auto_proactive_id,expires_at)
  values(t.thread_id,t.department_id,t.channel,t.account_ref,t.recipient_ref,t.sender_ref,t.kind,t.body,t.asset_id,t.asset_snapshot,'queued',gen_random_uuid(),null,null,clock_timestamp(),v_job.id,clock_timestamp()+interval '5 minutes') on conflict do nothing returning id into v_id;
  if v_id is null then continue;end if;
  if not proguard_private.mary_proactive_eligible(v_id) then update proguard_private.meta_outbound set status='cancelled',error_code='proactive_ineligible' where id=v_id;else sent:=sent+1;end if;
  insert into proguard_private.meta_send_audit(outbound_id,operation) values(v_id,'mary_proactive_evaluated');
  end loop;
  exit when v_limit>=30;
 end loop;
 return jsonb_build_object('tasks_created',tasks,'notifications_queued',sent);
end;$function$;

-- Acknowledgement is independent of delivery/read receipts and domain completion.
create table proguard_private.mary_notification_ack(
 job_id uuid not null references proguard_private.mary_proactive_jobs(id),
 actor_id uuid not null references auth.users(id),
 acknowledged_at timestamptz not null default clock_timestamp(),
 primary key(job_id,actor_id)
);
alter table proguard_private.mary_notification_ack enable row level security;
revoke all on proguard_private.mary_notification_ack from public,anon,authenticated,service_role;
create function proguard_private.mary_notification_acknowledge(p_job uuid) returns boolean language plpgsql security definer set search_path='' as $$
declare j proguard_private.mary_proactive_jobs%rowtype;a uuid:=auth.uid();
begin
 select * into j from proguard_private.mary_proactive_jobs where id=p_job;
 if a is null or not found or not (proguard_private.ops_is_admin() or (j.kind not in ('finance_overdue','settlement_pending','payment_pending') and public.can_access_crm(j.department_id)) or (j.kind in ('finance_overdue','settlement_pending','payment_pending') and public.can_access_finance(j.department_id))) then raise exception 'Notification scope denied' using errcode='42501';end if;
 insert into proguard_private.mary_notification_ack(job_id,actor_id) values(j.id,a) on conflict do nothing;
 if found then insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(a,j.id,'mary_notification','acknowledged');end if;
 return true;
end;$$;
create function public.mary_notification_acknowledge(p_job uuid) returns boolean language sql security invoker set search_path='' as $$select proguard_private.mary_notification_acknowledge(p_job)$$;
revoke all on function proguard_private.mary_notification_acknowledge(uuid),public.mary_notification_acknowledge(uuid) from public,anon,authenticated,service_role;
grant execute on function proguard_private.mary_notification_acknowledge(uuid),public.mary_notification_acknowledge(uuid) to authenticated;

CREATE OR REPLACE FUNCTION proguard_private.mary_proactive_read()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a uuid:=auth.uid(); admin boolean:=proguard_private.ops_is_admin();
begin
 if a is null or not exists(select 1 from public.memberships m where m.user_id=a and m.active) then raise exception 'Staff access required' using errcode='42501';end if;
 return jsonb_build_object(
 'jobs',coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select j.id,d.name department,j.kind,j.state,j.task_id,j.created_at,j.resolved_at,coalesce(o.delivery,'waiting_contact_or_window') delivery,coalesce(o.deliveries,'[]'::jsonb) deliveries,j.source_event_id,(select a1.acknowledged_at from proguard_private.mary_notification_ack a1 where a1.job_id=j.id and a1.actor_id=a) acknowledged_at,(select count(*) from proguard_private.mary_notification_ack a2 where a2.job_id=j.id) acknowledgement_count,case when j.source_event_id is not null then (select jsonb_build_object('vessel_name',v.name,'planned_departure',c.planned_departure,'planned_return',c.planned_return,'event_at',e.created_at) from proguard_private.nautical_events e join proguard_private.nautical_vessels v on v.id=e.vessel_id and v.department_id=j.department_id join proguard_private.nautical_cycles c on c.id=e.cycle_id and c.vessel_id=v.id where e.id=j.source_event_id) else null end event_detail from proguard_private.mary_proactive_jobs j join public.departments d on d.id=j.department_id left join lateral (select case when count(*)=0 then null when count(*)=1 then min(coalesce(m.provider_status,m.status)) else 'multiple' end delivery,coalesce(jsonb_agg(jsonb_build_object('id',m.id,'status',coalesce(m.provider_status,m.status),'created_at',m.created_at) order by m.created_at,m.id),'[]'::jsonb) deliveries from proguard_private.meta_outbound m where m.auto_proactive_id=j.id)o on true where admin or (j.kind not in ('finance_overdue','settlement_pending','payment_pending') and public.can_access_crm(j.department_id)) or (j.kind in ('finance_overdue','settlement_pending','payment_pending') and public.can_access_finance(j.department_id)) order by j.created_at desc limit 100)x),'[]'::jsonb),
 'routes',case when admin then coalesce((select jsonb_agg(jsonb_build_object('staff_user',nr.staff_user,'department_id',nr.department_id,'department',d.name,'kind',nr.kind,'enabled',nr.enabled)) from proguard_private.mary_notification_routes nr join public.departments d on d.id=nr.department_id),'[]'::jsonb) else '[]'::jsonb end,
 'departments',case when admin then coalesce((select jsonb_agg(jsonb_build_object('id',d.id,'name',d.name) order by d.name) from public.departments d),'[]'::jsonb) else '[]'::jsonb end,
 'contacts',case when admin then coalesce((select jsonb_agg(jsonb_build_object('staff_user',c.staff_user,'thread_id',c.thread_id,'template_id',c.template_id,'active',c.active,'ops_access',c.ops_access,'expires_at',c.expires_at)) from proguard_private.mary_proactive_contacts c),'[]'::jsonb) else '[]'::jsonb end,
 'staff',case when admin then coalesce((select jsonb_agg(jsonb_build_object('user_id',m.user_id,'role',m.role,'department',d.name)) from public.memberships m left join public.departments d on d.id=m.department_id where m.active and m.role in ('admin','manager','finance')),'[]'::jsonb) else '[]'::jsonb end,
 'threads',case when admin then coalesce((select jsonb_agg(to_jsonb(x)) from (select t.id,right(t.sender_ref,4) suffix,t.updated_at from proguard_private.mary_threads t where t.channel='whatsapp' and t.account_ref='1172289471849809' and t.recipient_ref='1418409091364984' and t.state='review_only' and not exists(select 1 from proguard_private.mary_customer_links l where l.thread_id=t.id and l.state in ('verified','pending','shared')) and not exists(select 1 from proguard_private.meta_contact_blocks b where (b.channel,b.account_ref,b.recipient_ref,b.sender_ref)=(t.channel,t.account_ref,t.recipient_ref,t.sender_ref)) order by t.updated_at desc limit 100)x),'[]'::jsonb) else '[]'::jsonb end,
 'templates',case when admin then coalesce((select jsonb_agg(jsonb_build_object('id',s.id,'label',s.label,'provider_ref',s.provider_ref)) from proguard_private.meta_send_assets s where s.channel='whatsapp' and s.account_ref='1172289471849809' and s.recipient_ref='1418409091364984' and s.kind='template' and s.active and s.expires_at>now()),'[]'::jsonb) else '[]'::jsonb end);
end;$function$;