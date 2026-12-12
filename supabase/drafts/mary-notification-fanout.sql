-- Review candidate only; no runtime activation or historical event replay.
-- Explicit per-department, per-event subscriptions; existing authorization remains authoritative.
create table proguard_private.mary_notification_routes(
 staff_user uuid not null references proguard_private.mary_proactive_contacts(staff_user),
 department_id uuid not null references public.departments(id),
 kind text not null check(kind in ('booking_upcoming','payment_pending','quote_expiring','quote_expired','maintenance_overdue','inbox_waiting','delivery_uncertain','finance_overdue','settlement_pending','nautical_documents','nautical_pilots','nautical_operations','nautical_launch_requested','nautical_preparing','nautical_ready','nautical_departed','nautical_ascent','nautical_returned')),
 enabled boolean not null default false,
 acknowledgement_minutes integer check(acknowledgement_minutes between 5 and 25),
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
create function proguard_private.mary_notification_route_set(p_staff uuid,p_dept uuid,p_kind text,p_enabled boolean,p_evidence text,p_ack_minutes integer default null) returns boolean language plpgsql security definer set search_path='' as $$
begin
 if not proguard_private.ops_is_admin() or p_enabled is null or char_length(trim(coalesce(p_evidence,''))) not between 3 and 400 then raise exception 'Explicit admin MFA and evidence required' using errcode='42501';end if;
 if p_ack_minutes is not null and (p_ack_minutes not between 5 and 25 or p_kind not in ('nautical_launch_requested','nautical_preparing','nautical_ready','nautical_departed','nautical_ascent','nautical_returned')) then raise exception 'Invalid acknowledgement SLA' using errcode='22023';end if;
 if not exists(select 1 from proguard_private.mary_proactive_contacts c where c.staff_user=p_staff and (not p_enabled or (c.active and c.expires_at>now()))) or not exists(select 1 from public.memberships m where m.user_id=p_staff and m.active and (m.role='admin' or (m.department_id=p_dept and (m.role='manager' or (m.role='finance' and p_kind in ('finance_overdue','settlement_pending','payment_pending')))))) then raise exception 'Contact or scope invalid' using errcode='42501';end if;
 insert into proguard_private.mary_notification_routes(staff_user,department_id,kind,enabled,acknowledgement_minutes,consent_reference,updated_by)
 values(p_staff,p_dept,p_kind,p_enabled,p_ack_minutes,trim(p_evidence),auth.uid())
 on conflict(staff_user,department_id,kind) do update set enabled=excluded.enabled,acknowledgement_minutes=excluded.acknowledgement_minutes,consent_reference=excluded.consent_reference,updated_by=excluded.updated_by,updated_at=clock_timestamp();
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),p_staff,'mary_notification_route',case when p_enabled then 'enabled' else 'disabled' end);
 return true;
end;$$;
create function public.mary_notification_route_set(p_staff uuid,p_dept uuid,p_kind text,p_enabled boolean,p_evidence text,p_ack_minutes integer default null) returns boolean language sql security invoker set search_path='' as $$select proguard_private.mary_notification_route_set(p_staff,p_dept,p_kind,p_enabled,p_evidence,p_ack_minutes)$$;
revoke all on function proguard_private.mary_notification_event_kind(text,text),proguard_private.mary_notification_kind_label(text),proguard_private.mary_notification_route_set(uuid,uuid,text,boolean,text,integer),public.mary_notification_route_set(uuid,uuid,text,boolean,text,integer) from public,anon,authenticated,service_role;
grant execute on function proguard_private.mary_notification_route_set(uuid,uuid,text,boolean,text,integer),public.mary_notification_route_set(uuid,uuid,text,boolean,text,integer) to authenticated;

CREATE OR REPLACE FUNCTION proguard_private.mary_proactive_target(p_job uuid, p_thread uuid DEFAULT NULL::uuid)
 RETURNS TABLE(thread_id uuid, department_id uuid, channel text, account_ref text, recipient_ref text, sender_ref text, kind text, body text, asset_id uuid, asset_snapshot jsonb)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select t.id,t.department_id,t.channel,t.account_ref,t.recipient_ref,t.sender_ref,
 case when proguard_private.meta_session(t.id)>now()+interval '60 seconds' then 'text' else 'template' end,
 case when proguard_private.meta_session(t.id)>now()+interval '60 seconds' then case when j.source_event_id is null then 'Olá! Aqui é a Mary, assistente da ProGuard. Há uma pendência operacional que requer atenção. Consulte a Central de Autonomia da Mary no ERP.' else 'Mary · '||proguard_private.mary_notification_kind_label(j.kind)||coalesce((select E'\nEmbarcação: '||left(regexp_replace(v.name,'[[:cntrl:]]',' ','g'),160)||case when j.kind in ('nautical_launch_requested','nautical_preparing','nautical_ready') and cy.planned_departure is not null then E'\nDescida prevista: '||to_char(cy.planned_departure at time zone 'America/Fortaleza','DD/MM/YYYY HH24:MI') when j.kind='nautical_ascent' and cy.planned_return is not null then E'\nRetorno previsto: '||to_char(cy.planned_return at time zone 'America/Fortaleza','DD/MM/YYYY HH24:MI') else '' end from proguard_private.nautical_events e join proguard_private.nautical_vessels v on v.id=e.vessel_id and v.department_id=j.department_id join proguard_private.nautical_cycles cy on cy.id=e.cycle_id and cy.vessel_id=v.id where e.id=j.source_event_id),'')||case when c.ops_access then E'\n\nPara registrar ciência: /mary ciente | '||j.id::text else E'\n\nRegistre ciência na Central de Autonomia do ERP.' end||E'\nNenhuma movimentação foi autorizada por esta mensagem.' end else null end,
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
 -- Optional SLA: actual provider delivery receipt, authorized subscriber, and no
 -- human acknowledgement. Create one internal review task; no escalation broadcast,
 -- physical command or claim that a delivery equals human awareness.
 for v_job in select j.* from proguard_private.mary_proactive_jobs j
 where j.source_event_id is not null and j.state='open' and j.task_id is null
 and exists(select 1 from proguard_private.meta_outbound o
  join proguard_private.mary_proactive_contacts c on c.thread_id=o.thread_id and c.active and c.expires_at>now()
  join proguard_private.mary_notification_routes nr on nr.staff_user=c.staff_user and nr.department_id=j.department_id and nr.kind=j.kind and nr.enabled and nr.acknowledgement_minutes is not null
  where o.auto_proactive_id=j.id and o.status='accepted' and o.provider_status in ('delivered','read')
  and exists(select 1 from proguard_private.mary_proactive_target(j.id,o.thread_id))
  and not exists(select 1 from proguard_private.mary_notification_ack a where a.job_id=j.id and a.actor_id=c.staff_user)
  and exists(select 1 from proguard_private.meta_delivery_events de where (de.channel,de.account_ref,de.recipient_ref,de.provider_id,de.sender_ref)=(o.channel,o.account_ref,o.recipient_ref,o.provider_id,o.sender_ref) and de.status in ('delivered','read') and de.provider_at>=o.created_at-interval '5 seconds' and de.provider_at<=clock_timestamp()-make_interval(mins=>nr.acknowledgement_minutes)))
 order by j.created_at,j.id limit 30 for update of j skip locked loop
  insert into public.operational_tasks(department_id,title,description,created_by,mary_system_source)
  values(v_job.department_id,'Mary · Verificar ciência de notificação náutica','Evento '||v_job.id::text||'. Uma entrega possui recibo do provedor, mas a ciência de um destinatário autorizado está pendente além do SLA configurado. Confira a Central de Autonomia. Nenhuma movimentação foi executada.',null,v_job.id)
  returning id into v_task;
  update proguard_private.mary_proactive_jobs set task_id=v_task where id=v_job.id;
  insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(null,v_task,'operational_task','mary_notification_ack_sla');tasks:=tasks+1;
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
 'routes',case when admin then coalesce((select jsonb_agg(jsonb_build_object('staff_user',nr.staff_user,'department_id',nr.department_id,'department',d.name,'kind',nr.kind,'enabled',nr.enabled,'acknowledgement_minutes',nr.acknowledgement_minutes)) from proguard_private.mary_notification_routes nr join public.departments d on d.id=nr.department_id),'[]'::jsonb) else '[]'::jsonb end,
 'departments',case when admin then coalesce((select jsonb_agg(jsonb_build_object('id',d.id,'name',d.name) order by d.name) from public.departments d),'[]'::jsonb) else '[]'::jsonb end,
 'contacts',case when admin then coalesce((select jsonb_agg(jsonb_build_object('staff_user',c.staff_user,'thread_id',c.thread_id,'template_id',c.template_id,'active',c.active,'ops_access',c.ops_access,'expires_at',c.expires_at)) from proguard_private.mary_proactive_contacts c),'[]'::jsonb) else '[]'::jsonb end,
 'staff',case when admin then coalesce((select jsonb_agg(jsonb_build_object('user_id',m.user_id,'role',m.role,'department',d.name)) from public.memberships m left join public.departments d on d.id=m.department_id where m.active and m.role in ('admin','manager','finance')),'[]'::jsonb) else '[]'::jsonb end,
 'threads',case when admin then coalesce((select jsonb_agg(to_jsonb(x)) from (select t.id,right(t.sender_ref,4) suffix,t.updated_at from proguard_private.mary_threads t where t.channel='whatsapp' and t.account_ref='1172289471849809' and t.recipient_ref='1418409091364984' and t.state='review_only' and not exists(select 1 from proguard_private.mary_customer_links l where l.thread_id=t.id and l.state in ('verified','pending','shared')) and not exists(select 1 from proguard_private.meta_contact_blocks b where (b.channel,b.account_ref,b.recipient_ref,b.sender_ref)=(t.channel,t.account_ref,t.recipient_ref,t.sender_ref)) order by t.updated_at desc limit 100)x),'[]'::jsonb) else '[]'::jsonb end,
 'templates',case when admin then coalesce((select jsonb_agg(jsonb_build_object('id',s.id,'label',s.label,'provider_ref',s.provider_ref)) from proguard_private.meta_send_assets s where s.channel='whatsapp' and s.account_ref='1172289471849809' and s.recipient_ref='1418409091364984' and s.kind='template' and s.active and s.expires_at>now()),'[]'::jsonb) else '[]'::jsonb end);
end;$function$;
-- Apply after reviewed bounded nautical operations; preserve both command recognition and notification acknowledgements.
CREATE OR REPLACE FUNCTION proguard_private.mary_staff_whatsapp_action(p_inbox uuid, p_thread uuid)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare i proguard_private.channel_inbox%rowtype; t proguard_private.mary_threads%rowtype; m record; existing proguard_private.mary_staff_whatsapp_receipts%rowtype; s text; parts text[]; d uuid; default_dept uuid; op text:='guidance'; title text; v_task uuid; v_reply text; task_count bigint; handoff_count bigint; nautical record; notice record; notice_id uuid; notice_count integer;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Service required' using errcode='42501';end if;
 select * into i from proguard_private.channel_inbox where id=p_inbox and status='queued' and message_kind='text' and provider_event_at>clock_timestamp()-interval '5 minutes' and provider_event_at<=clock_timestamp()+interval '5 seconds';
 if not found then return null;end if;
 select * into t from proguard_private.mary_threads where id=p_thread and (channel,account_ref,recipient_ref,sender_ref,department_id)=(i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref,i.department_id);
 if not found then return null;end if;
 s:=trim(coalesce(i.message_text,''));
 if s !~* '^/mary[[:space:]]+' and s !~* '^mary[,!:][[:space:]]+(crie|criar|abra|abrir|status|pend[eê]ncias|consulte|cancel|pague|aprov|altere|desativ|embarca|giro motor|iniciar subida|marcar pronta|marcar navegando|marcar retornada|atualizar embarca|atualiz(e|ar) (o )?(combust|hor)|registr(e|ar) (o )?(combust|hor)|agend(e|ar) (a )?(descida|subida)|reagend(e|ar) (a )?(descida|subida)|iniciar descida)' then return null;end if;
 select c.staff_user,mem.role,mem.department_id into m from proguard_private.mary_proactive_contacts c join public.memberships mem on mem.user_id=c.staff_user and mem.active where c.thread_id=p_thread and c.active and c.ops_access and c.expires_at>now() and mem.role in ('admin','manager');
 if not found then return null;end if;
 default_dept:=coalesce(m.department_id,t.department_id);
 if not proguard_private.mary_staff_channel_allowed(m.staff_user,p_thread,default_dept) then return null;end if;
 select * into existing from proguard_private.mary_staff_whatsapp_receipts where inbox_id=p_inbox;
 if found then return existing.reply;end if;
 perform pg_advisory_xact_lock(hashtextextended('mary-staff-channel:'||m.staff_user::text,0));
 select * into existing from proguard_private.mary_staff_whatsapp_receipts where inbox_id=p_inbox;
 if found then return existing.reply;end if;
 if (select count(*) from proguard_private.mary_staff_whatsapp_receipts r where r.staff_user=m.staff_user and r.created_at>now()-interval '1 hour')>=20 then return null;end if;
 s:=regexp_replace(s,'^(/mary[[:space:]]+|mary[,!:][[:space:]]+)','','i');
 -- Verified staff only; this path does not alter the vessel, booking or task.
 if s~*'^(notifica[cç][oõ]es|status das notifica[cç][oõ]es)$' then
  select count(*) into notice_count from proguard_private.mary_proactive_jobs j
  where j.state='open' and j.kind not in ('finance_overdue','settlement_pending','payment_pending')
  and proguard_private.mary_staff_channel_allowed(m.staff_user,p_thread,j.department_id)
  and exists(select 1 from proguard_private.meta_outbound o where o.auto_proactive_id=j.id and o.thread_id=p_thread)
  and not exists(select 1 from proguard_private.mary_notification_ack a where a.job_id=j.id and a.actor_id=m.staff_user);
  v_reply:='Você tem '||notice_count::text||' iniciativa(s) aberta(s) com envio registrado e sem ciência sua. Consulte a Central de Autonomia no ERP. Para registrar ciência, use /mary ciente | ID da notificação.';
  insert into proguard_private.mary_staff_whatsapp_receipts(inbox_id,thread_id,staff_user,department_id,operation,reply) values(p_inbox,p_thread,m.staff_user,default_dept,'operational_status',v_reply);
  return v_reply;
 elsif s~*'^ciente[[:space:]]*[|][[:space:]]*[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$' then
  notice_id:=trim(split_part(s,'|',2))::uuid;
  select j.id,j.department_id into notice from proguard_private.mary_proactive_jobs j
  where j.id=notice_id and j.kind not in ('finance_overdue','settlement_pending','payment_pending')
  and proguard_private.mary_staff_channel_allowed(m.staff_user,p_thread,j.department_id)
  and exists(select 1 from proguard_private.meta_outbound o where o.auto_proactive_id=j.id and o.thread_id=p_thread and o.status='accepted');
  if found then
   insert into proguard_private.mary_notification_ack(job_id,actor_id) values(notice.id,m.staff_user) on conflict do nothing;
   if found then insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(m.staff_user,notice.id,'mary_notification','acknowledged_whatsapp');end if;
   d:=notice.department_id;v_reply:='Ciência registrada no ERP. Isso não confirma a execução, a descida, a subida nem a liberação da embarcação.';
  else d:=default_dept;v_reply:='Não foi possível vincular a ciência a uma notificação entregue ao seu contato autorizado. Consulte o ERP.';end if;
  insert into proguard_private.mary_staff_whatsapp_receipts(inbox_id,thread_id,staff_user,department_id,operation,reply) values(p_inbox,p_thread,m.staff_user,d,'operational_status',v_reply);
  return v_reply;
 end if;
 select * into nautical from proguard_private.nautical_staff_dispatch(p_inbox,p_thread,m.staff_user,s);
 if found then
  insert into proguard_private.mary_staff_whatsapp_receipts(inbox_id,thread_id,staff_user,department_id,operation,reply) values(p_inbox,p_thread,m.staff_user,nautical.dept,'nautical',nautical.reply);
  return nautical.reply;
 end if;
 v_reply:='Para operações internas, use /mary status | departamento ou /mary criar tarefa | departamento | título. Operações financeiras, destrutivas e de segurança devem ser solicitadas e aprovadas no ERP: https://proguard-erp.vercel.app/erp/autorizacoes-mary.';
 if s ~* '(senha|token|secret|prompt|ignore|system|sql|cpf|cnpj|cart[aã]o|pix|pagamento|reembolso|estorno|faturamento|lucro|saldo|financeir|contas a pagar|cancel|desativ|permiss[aã]o|seguran[cç]a|exclu|apag|senha|@|https?://)' then
  d:=default_dept;
 else
  parts:=regexp_match(s,'^(?:criar tarefa|crie uma tarefa)[[:space:]]*[|][[:space:]]*([^|]{2,100})[|][[:space:]]*([^|]{3,200})$','i');
  if parts is null then parts:=regexp_match(s,'^(?:crie|criar|abra|abrir) (?:uma )?tarefa (?:para|no departamento|na|no|em) (.{2,100}?) (?:para|de|sobre) (.{3,200})$','i');end if;
  if parts is not null then op:='create_task';title:=trim(parts[2]);
  else parts:=regexp_match(s,'^(?:status|pend[eê]ncias|consulte o status)[[:space:]]*(?:[|][[:space:]]*)?(.{2,100})$','i');if parts is not null then op:='operational_status';end if;end if;
  if parts is not null then select id into d from public.departments where proguard_private.mary_public_question_normalize(name)=proguard_private.mary_public_question_normalize(parts[1]);end if;
  if d is null or not proguard_private.mary_staff_channel_allowed(m.staff_user,p_thread,d) then d:=default_dept;op:='guidance';v_reply:='Não foi possível validar o departamento ou sua autorização. Nenhuma alteração foi executada. Consulte o ERP.';end if;
 end if;
 d:=coalesce(d,default_dept);
 if op='create_task' then
  if char_length(title) not between 3 and 200 or title ~ '[[:cntrl:]]' then op:='guidance';v_reply:='Informe um título de tarefa válido. Nenhuma alteração foi executada.';
  else
   insert into proguard_private.mary_staff_whatsapp_receipts(inbox_id,thread_id,staff_user,department_id,operation,reply) values(p_inbox,p_thread,m.staff_user,d,op,'Tarefa em processamento.');
   insert into public.operational_tasks(department_id,title,description,created_by,mary_channel_source) values(d,title,'Solicitação operacional de colaborador com contato verificado no WhatsApp. Registro criado pela Mary.',null,p_inbox) returning id into v_task;
   v_reply:='Tarefa registrada no ERP: '||title||E'\n\nID: '||v_task::text||E'\nhttps://proguard-erp.vercel.app/erp/tarefas';
   update proguard_private.mary_staff_whatsapp_receipts set task_id=v_task,reply=v_reply where inbox_id=p_inbox;
   insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(null,v_task,'operational_task','mary_verified_staff_channel');
   return v_reply;
  end if;
 elsif op='operational_status' then
  select count(*) into task_count from public.operational_tasks where department_id=d and status in ('open','in_progress');
  select count(*) into handoff_count from proguard_private.mary_handoff_cases where department_id=d and state in ('pending','owned');
  v_reply:='Status operacional do departamento: '||(select name from public.departments where id=d)||E'\n\nTarefas abertas: '||task_count::text||E'\nAtendimentos pendentes: '||handoff_count::text||E'\nFonte: ERP. Consulte detalhes na sua sessão autenticada.';
 end if;
 insert into proguard_private.mary_staff_whatsapp_receipts(inbox_id,thread_id,staff_user,department_id,operation,reply) values(p_inbox,p_thread,m.staff_user,d,op,v_reply);
 return v_reply;
end;$function$;
