-- Review candidate, ordered after fanout and preferences. Operators receive explicit scoped operational notices only. Existing staff command gate is unchanged.
CREATE OR REPLACE FUNCTION proguard_private.mary_proactive_enroll(p_staff uuid, p_thread uuid, p_template uuid, p_consent text, p_active boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare t proguard_private.mary_threads%rowtype; a uuid:=auth.uid();
begin
 if not proguard_private.ops_is_admin() then raise exception 'Super admin MFA required' using errcode='42501';end if;
 if p_staff is null or p_active is null then raise exception 'Invalid enrollment' using errcode='22023';end if;
 if not p_active then
  update proguard_private.mary_proactive_contacts set active=false,ops_access=false,updated_at=clock_timestamp(),verified_by=a where staff_user=p_staff;
  if found then insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(a,p_staff,'mary_proactive_contact','revoked');return true;end if;
  return false;
 end if;
 if char_length(trim(coalesce(p_consent,''))) not between 3 and 400 or not exists(select 1 from public.memberships where user_id=p_staff and active and role in ('admin','manager','finance','operator')) then raise exception 'Verified staff and consent required' using errcode='42501';end if;
 select * into t from proguard_private.mary_threads where id=p_thread and channel='whatsapp' and account_ref='1172289471849809' and recipient_ref='1418409091364984' and state='review_only';
 if not found or not exists(select 1 from proguard_private.channel_inbox i where i.channel=t.channel and i.provider_account_id=t.account_ref and i.provider_recipient_id=t.recipient_ref and i.sender_ref=t.sender_ref and i.department_id=t.department_id and i.provider_event_at<=now())
 or exists(select 1 from proguard_private.mary_customer_links l where l.thread_id=t.id and l.state in ('verified','pending','shared'))
 or exists(select 1 from proguard_private.meta_contact_blocks b where (b.channel,b.account_ref,b.recipient_ref,b.sender_ref)=(t.channel,t.account_ref,t.recipient_ref,t.sender_ref)) then raise exception 'Staff thread must be verified and separate from customer records' using errcode='42501';end if;
 if p_template is not null and not exists(select 1 from proguard_private.meta_send_assets s where s.id=p_template and (s.channel,s.account_ref,s.recipient_ref)=(t.channel,t.account_ref,t.recipient_ref) and s.kind='template' and s.active and s.expires_at>now()) then raise exception 'Active provider-approved template required' using errcode='23514';end if;
 insert into proguard_private.mary_proactive_contacts(staff_user,thread_id,template_id,consent_evidence,active,verified_by,expires_at)
 values(p_staff,p_thread,p_template,trim(p_consent),true,a,clock_timestamp()+interval '180 days')
 on conflict(staff_user) do update set thread_id=excluded.thread_id,template_id=excluded.template_id,consent_evidence=excluded.consent_evidence,active=true,ops_access=false,verified_by=a,expires_at=excluded.expires_at,updated_at=clock_timestamp();
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(a,p_staff,'mary_proactive_contact','enrolled');
 return true;
end;$function$
;
create or replace function proguard_private.mary_notification_route_set(p_staff uuid,p_dept uuid,p_kind text,p_enabled boolean,p_evidence text,p_ack_minutes integer default null) returns boolean language plpgsql security definer set search_path='' as $$
begin
 if not proguard_private.ops_is_admin() or p_enabled is null or char_length(trim(coalesce(p_evidence,''))) not between 3 and 400 then raise exception 'Explicit admin MFA and evidence required' using errcode='42501';end if;
 if p_ack_minutes is not null and (p_ack_minutes not between 5 and 25 or p_kind not in ('nautical_launch_requested','nautical_preparing','nautical_ready','nautical_departed','nautical_ascent','nautical_returned')) then raise exception 'Invalid acknowledgement SLA' using errcode='22023';end if;
 if not exists(select 1 from proguard_private.mary_proactive_contacts c where c.staff_user=p_staff and (not p_enabled or (c.active and c.expires_at>now()))) or not exists(select 1 from public.memberships m where m.user_id=p_staff and m.active and (m.role='admin' or (m.department_id=p_dept and (m.role='manager' or (m.role='operator' and p_kind in ('nautical_launch_requested','nautical_preparing','nautical_ready','nautical_departed','nautical_ascent','nautical_returned','nautical_operations','maintenance_overdue')) or (m.role='finance' and p_kind in ('finance_overdue','settlement_pending','payment_pending')))))) then raise exception 'Contact or scope invalid' using errcode='42501';end if;
 insert into proguard_private.mary_notification_routes(staff_user,department_id,kind,enabled,acknowledgement_minutes,consent_reference,updated_by)
 values(p_staff,p_dept,p_kind,p_enabled,p_ack_minutes,trim(p_evidence),auth.uid())
 on conflict(staff_user,department_id,kind) do update set enabled=excluded.enabled,acknowledgement_minutes=excluded.acknowledgement_minutes,consent_reference=excluded.consent_reference,updated_by=excluded.updated_by,updated_at=clock_timestamp();
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),p_staff,'mary_notification_route',case when p_enabled then 'enabled' else 'disabled' end);
 return true;
end;$$;
CREATE OR REPLACE FUNCTION proguard_private.mary_proactive_target(p_job uuid, p_thread uuid DEFAULT NULL::uuid)
 RETURNS TABLE(thread_id uuid, department_id uuid, channel text, account_ref text, recipient_ref text, sender_ref text, kind text, body text, asset_id uuid, asset_snapshot jsonb)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select t.id,t.department_id,t.channel,t.account_ref,t.recipient_ref,t.sender_ref,
 case when proguard_private.meta_session(t.id)>now()+interval '60 seconds' then 'text' else 'template' end,
 case when proguard_private.meta_session(t.id)>now()+interval '60 seconds' then case when j.source_event_id is null then 'Olá! Aqui é a Mary, assistente da ProGuard. Há uma pendência operacional que requer atenção. Consulte a Central de Autonomia da Mary no ERP.' else 'Mary · '||proguard_private.mary_notification_kind_label(j.kind)||coalesce((select E'\nEmbarcação: '||left(regexp_replace(v.name,'[[:cntrl:]]',' ','g'),160)||case when j.kind in ('nautical_launch_requested','nautical_preparing','nautical_ready') and cy.planned_departure is not null then E'\nDescida prevista: '||to_char(cy.planned_departure at time zone 'America/Fortaleza','DD/MM/YYYY HH24:MI') when j.kind='nautical_ascent' and cy.planned_return is not null then E'\nRetorno previsto: '||to_char(cy.planned_return at time zone 'America/Fortaleza','DD/MM/YYYY HH24:MI') else '' end from proguard_private.nautical_events e join proguard_private.nautical_vessels v on v.id=e.vessel_id and v.department_id=j.department_id join proguard_private.nautical_cycles cy on cy.id=e.cycle_id and cy.vessel_id=v.id where e.id=j.source_event_id),'')||case when c.ops_access and m.role in ('admin','manager') then E'\n\nPara registrar ciência: /mary ciente | '||j.id::text else E'\n\nRegistre ciência na Central de Autonomia do ERP.' end||E'\nNenhuma movimentação foi autorizada por esta mensagem.' end else null end,
 case when proguard_private.meta_session(t.id)>now()+interval '60 seconds' then null else s.id end,
 case when proguard_private.meta_session(t.id)>now()+interval '60 seconds' then null else jsonb_build_object('provider_ref',s.provider_ref,'language',s.language,'kind',s.kind,'label',s.label) end
 from proguard_private.mary_proactive_jobs j
 left join proguard_private.ops_alerts al on j.source_event_id is null and al.department_id=j.department_id and al.kind=j.kind and al.state in ('open','escalated') and al.occurrence_count>0
 join public.memberships m on m.active and (m.role='admin' or (m.department_id=j.department_id and (m.role='manager' or (m.role='operator' and j.kind in ('nautical_launch_requested','nautical_preparing','nautical_ready','nautical_departed','nautical_ascent','nautical_returned','nautical_operations','maintenance_overdue')) or (m.role='finance' and j.kind in ('finance_overdue','settlement_pending','payment_pending')))))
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
  or (m.role<>'operator' and j.source_event_id is null and not exists(select 1 from proguard_private.mary_notification_routes nr where nr.department_id=j.department_id and nr.kind=j.kind))
 )
 and (proguard_private.meta_session(t.id)>now()+interval '60 seconds' or s.id is not null)
 and not proguard_private.mary_notification_quiet(c.staff_user,j.kind,now())
 and not exists(select 1 from proguard_private.meta_contact_blocks b where (b.channel,b.account_ref,b.recipient_ref,b.sender_ref)=(t.channel,t.account_ref,t.recipient_ref,t.sender_ref))
 and not exists(select 1 from proguard_private.mary_customer_links l where l.thread_id=t.id and l.state in ('verified','pending','shared'))
 order by case when m.role='manager' then 0 when m.role='finance' then 1 else 2 end,c.updated_at desc,t.id
 limit 1
$function$;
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
 'staff',case when admin then coalesce((select jsonb_agg(jsonb_build_object('user_id',m.user_id,'role',m.role,'department',d.name)) from public.memberships m left join public.departments d on d.id=m.department_id where m.active and m.role in ('admin','manager','finance','operator')),'[]'::jsonb) else '[]'::jsonb end,
 'threads',case when admin then coalesce((select jsonb_agg(to_jsonb(x)) from (select t.id,right(t.sender_ref,4) suffix,t.updated_at from proguard_private.mary_threads t where t.channel='whatsapp' and t.account_ref='1172289471849809' and t.recipient_ref='1418409091364984' and t.state='review_only' and not exists(select 1 from proguard_private.mary_customer_links l where l.thread_id=t.id and l.state in ('verified','pending','shared')) and not exists(select 1 from proguard_private.meta_contact_blocks b where (b.channel,b.account_ref,b.recipient_ref,b.sender_ref)=(t.channel,t.account_ref,t.recipient_ref,t.sender_ref)) order by t.updated_at desc limit 100)x),'[]'::jsonb) else '[]'::jsonb end,
 'templates',case when admin then coalesce((select jsonb_agg(jsonb_build_object('id',s.id,'label',s.label,'provider_ref',s.provider_ref)) from proguard_private.meta_send_assets s where s.channel='whatsapp' and s.account_ref='1172289471849809' and s.recipient_ref='1418409091364984' and s.kind='template' and s.active and s.expires_at>now()),'[]'::jsonb) else '[]'::jsonb end);
end;$function$;