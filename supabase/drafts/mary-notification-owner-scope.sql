-- Review candidate only. Requires fanout, personal preferences and operator scope.
-- Owner notices are text-only, explicit opt-in, same department, current verified identity.
create table proguard_private.mary_owner_notification_routes(
 vessel_id uuid not null references proguard_private.nautical_vessels(id),
 kind text not null check(kind in ('nautical_launch_requested','nautical_preparing','nautical_ready','nautical_departed','nautical_ascent','nautical_returned')),
 customer_id uuid not null references public.customers(id),
 link_id uuid not null references proguard_private.mary_customer_links(id),
 enabled boolean not null default false,
 evidence_ref text not null check(char_length(trim(evidence_ref)) between 3 and 160),
 updated_by uuid not null references auth.users(id),
 updated_at timestamptz not null default clock_timestamp(),
 primary key(vessel_id,kind)
);
alter table proguard_private.mary_owner_notification_routes enable row level security;
revoke all on proguard_private.mary_owner_notification_routes from public,anon,authenticated,service_role;
create function proguard_private.mary_owner_notice_link_allowed(p_vessel uuid,p_link uuid,p_customer uuid) returns boolean language sql stable security invoker set search_path='' as $$
 select exists(select 1 from proguard_private.nautical_vessels v
 join public.customers c on c.id=v.owner_id and c.archived_at is null and c.department_id=v.department_id
 join proguard_private.mary_customer_links l on l.id=p_link and l.customer_id=c.id and l.state='verified' and l.expires_at>now()
 join proguard_private.mary_threads t on t.id=l.thread_id and t.department_id=c.department_id and t.channel='whatsapp' and t.state='review_only'
 join proguard_private.meta_channel_accounts a on (a.channel,a.provider_account_id,a.provider_recipient_id,a.department_id)=(t.channel,t.account_ref,t.recipient_ref,t.department_id) and a.active and a.outbound_enabled
 join proguard_private.mary_customer_consents k on k.customer_id=c.id and k.channel='whatsapp' and k.purpose='service_updates' and k.status='granted' and k.expires_at>now()
 where v.id=p_vessel and c.id=p_customer
 and not exists(select 1 from proguard_private.mary_customer_links l2 where l2.thread_id=t.id and l2.id<>l.id and l2.state in ('verified','pending','shared'))
 and not exists(select 1 from proguard_private.mary_proactive_contacts s where s.thread_id=t.id and s.active)
 and not exists(select 1 from proguard_private.mary_privacy_requests pr where pr.customer_id=c.id and pr.kind in ('deletion','anonymization','restriction'))
 and not exists(select 1 from proguard_private.meta_contact_blocks b where (b.channel,b.account_ref,b.recipient_ref,b.sender_ref)=(t.channel,t.account_ref,t.recipient_ref,t.sender_ref)))
$$;
create function proguard_private.mary_owner_notice_route_set(p_vessel uuid,p_kind text,p_link uuid,p_enabled boolean,p_evidence text) returns boolean language plpgsql security definer set search_path='' as $$
declare v proguard_private.nautical_vessels%rowtype;
begin
 if not proguard_private.ops_is_admin() or p_enabled is null or char_length(trim(coalesce(p_evidence,''))) not between 3 and 160 then raise exception 'Admin MFA and evidence required' using errcode='42501';end if;
 select * into v from proguard_private.nautical_vessels where id=p_vessel;
 if not found then raise exception 'Vessel unavailable' using errcode='42501';end if;
 if not p_enabled then
  update proguard_private.mary_owner_notification_routes set enabled=false,evidence_ref=trim(p_evidence),updated_by=auth.uid(),updated_at=clock_timestamp() where vessel_id=p_vessel and kind=p_kind;
  if not found then return false;end if;
 else
  if not proguard_private.mary_owner_notice_link_allowed(v.id,p_link,v.owner_id) then raise exception 'Verified owner and service-update consent required' using errcode='42501';end if;
  insert into proguard_private.mary_owner_notification_routes(vessel_id,kind,customer_id,link_id,enabled,evidence_ref,updated_by)
  values(v.id,p_kind,v.owner_id,p_link,true,trim(p_evidence),auth.uid())
  on conflict(vessel_id,kind) do update set customer_id=excluded.customer_id,link_id=excluded.link_id,enabled=true,evidence_ref=excluded.evidence_ref,updated_by=excluded.updated_by,updated_at=clock_timestamp();
 end if;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),v.id,'mary_owner_notice_route',case when p_enabled then 'enabled' else 'disabled' end);
 return true;
end;$$;
create function public.mary_owner_notice_route_set(p_vessel uuid,p_kind text,p_link uuid,p_enabled boolean,p_evidence text) returns boolean language sql security invoker set search_path='' as $$select proguard_private.mary_owner_notice_route_set(p_vessel,p_kind,p_link,p_enabled,p_evidence)$$;
create function proguard_private.mary_owner_notice_routes_read() returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not proguard_private.ops_is_admin() then raise exception 'Admin MFA required' using errcode='42501';end if;
 return jsonb_build_object('routes',coalesce((select jsonb_agg(to_jsonb(x)) from (select r.vessel_id,v.name vessel_name,r.kind,r.link_id,r.enabled,proguard_private.mary_owner_notice_link_allowed(r.vessel_id,r.link_id,r.customer_id) eligible from proguard_private.mary_owner_notification_routes r join proguard_private.nautical_vessels v on v.id=r.vessel_id order by v.name,r.kind limit 500)x),'[]'::jsonb),
 'choices',coalesce((select jsonb_agg(to_jsonb(x)) from (select v.id vessel_id,v.name vessel_name,l.id link_id,right(t.sender_ref,4) suffix from proguard_private.nautical_vessels v join proguard_private.mary_customer_links l on l.customer_id=v.owner_id join proguard_private.mary_threads t on t.id=l.thread_id where proguard_private.mary_owner_notice_link_allowed(v.id,l.id,v.owner_id) order by v.name,l.id limit 300)x),'[]'::jsonb));
end;$$;
create function public.mary_owner_notice_routes_read() returns jsonb language sql stable security invoker set search_path='' as $$select proguard_private.mary_owner_notice_routes_read()$$;
create function proguard_private.mary_notification_owner_target(p_job uuid,p_thread uuid default null) returns table(thread_id uuid,department_id uuid,channel text,account_ref text,recipient_ref text,sender_ref text,kind text,body text,asset_id uuid,asset_snapshot jsonb) language sql stable security invoker set search_path='' as $$
 select t.id,t.department_id,t.channel,t.account_ref,t.recipient_ref,t.sender_ref,'text'::text,
 'Mary · '||proguard_private.mary_notification_kind_label(j.kind)||E'\nEmbarcação: '||left(regexp_replace(v.name,'[[:cntrl:]]',' ','g'),160)||
 case when j.kind in ('nautical_launch_requested','nautical_preparing','nautical_ready') and cy.planned_departure is not null then E'\nDescida prevista: '||to_char(cy.planned_departure at time zone 'America/Fortaleza','DD/MM/YYYY HH24:MI') else '' end||
 E'\nRegistro da operação. Se precisar de informações, fale com nossa equipe.',null::uuid,null::jsonb
 from proguard_private.mary_proactive_jobs j
 join proguard_private.nautical_events e on e.id=j.source_event_id
 join proguard_private.nautical_vessels v on v.id=e.vessel_id and v.department_id=j.department_id
 join proguard_private.nautical_cycles cy on cy.id=e.cycle_id and cy.vessel_id=v.id
 join proguard_private.mary_owner_notification_routes r on r.vessel_id=v.id and r.kind=j.kind and r.enabled and r.customer_id=v.owner_id and r.updated_at<=e.created_at
 join proguard_private.mary_customer_links l on l.id=r.link_id
 join proguard_private.mary_threads t on t.id=l.thread_id
 where j.id=p_job and j.state='open' and (p_thread is null or t.id=p_thread)
 and e.created_at>now()-interval '30 minutes' and e.created_at<=now()
 and cy.stage=case when e.operation='request' then 'requested' else e.next_stage end
 and proguard_private.mary_owner_notice_link_allowed(v.id,l.id,v.owner_id)
 and l.verified_at<=r.updated_at
 and exists(select 1 from proguard_private.mary_customer_consents k where k.customer_id=v.owner_id and k.channel='whatsapp' and k.purpose='service_updates' and k.status='granted' and k.expires_at>now() and k.recorded_at<=r.updated_at)
 and proguard_private.meta_allowed(t.id,'text',null)
$$;
revoke all on function proguard_private.mary_owner_notice_link_allowed(uuid,uuid,uuid),proguard_private.mary_notification_owner_target(uuid,uuid),proguard_private.mary_owner_notice_route_set(uuid,text,uuid,boolean,text),public.mary_owner_notice_route_set(uuid,text,uuid,boolean,text),proguard_private.mary_owner_notice_routes_read(),public.mary_owner_notice_routes_read() from public,anon,authenticated,service_role;
grant execute on function proguard_private.mary_owner_notice_route_set(uuid,text,uuid,boolean,text),public.mary_owner_notice_route_set(uuid,text,uuid,boolean,text),proguard_private.mary_owner_notice_routes_read(),public.mary_owner_notice_routes_read() to authenticated;

CREATE OR REPLACE FUNCTION proguard_private.mary_notification_staff_target(p_job uuid, p_thread uuid DEFAULT NULL::uuid)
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

revoke all on function proguard_private.mary_notification_staff_target(uuid,uuid) from public,anon,authenticated,service_role;
create or replace function proguard_private.mary_proactive_target(p_job uuid,p_thread uuid default null) returns table(thread_id uuid,department_id uuid,channel text,account_ref text,recipient_ref text,sender_ref text,kind text,body text,asset_id uuid,asset_snapshot jsonb) language sql stable set search_path='' as $$
 select * from proguard_private.mary_notification_staff_target(p_job,p_thread)
 union all select * from proguard_private.mary_notification_owner_target(p_job,p_thread) where p_thread is not null
$$;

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
    select y.* from proguard_private.mary_notification_owner_target(v_job.id,null) y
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
