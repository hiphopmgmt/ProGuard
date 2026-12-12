-- Review candidate: apply after the fanout draft. Personal preferences never
-- expand contact authorization. Only low-risk aggregate alerts can be muted.
create table proguard_private.mary_notification_preferences(
 actor_id uuid primary key references auth.users(id) on delete cascade,
 quiet_start time,
 quiet_end time,
 updated_at timestamptz not null default clock_timestamp(),
 check ((quiet_start is null and quiet_end is null) or (quiet_start is not null and quiet_end is not null and quiet_start<>quiet_end))
);
alter table proguard_private.mary_notification_preferences enable row level security;
revoke all on proguard_private.mary_notification_preferences from public,anon,authenticated,service_role;
create function proguard_private.mary_notification_quiet(p_actor uuid,p_kind text,p_at timestamptz) returns boolean language sql stable security invoker set search_path='' as $$
 select coalesce((select case when p.quiet_start<p.quiet_end then (p_at at time zone 'America/Fortaleza')::time>=p.quiet_start and (p_at at time zone 'America/Fortaleza')::time<p.quiet_end else (p_at at time zone 'America/Fortaleza')::time>=p.quiet_start or (p_at at time zone 'America/Fortaleza')::time<p.quiet_end end from proguard_private.mary_notification_preferences p where p.actor_id=p_actor and p.quiet_start is not null and p.quiet_end is not null and p_kind in ('quote_expiring','quote_expired')),false)
$$;
create function proguard_private.mary_notification_preferences_read() returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not exists(select 1 from public.memberships m where m.user_id=auth.uid() and m.active) then raise exception 'Staff required' using errcode='42501';end if;
 return coalesce((select jsonb_build_object('quiet_start',to_char(p.quiet_start,'HH24:MI'),'quiet_end',to_char(p.quiet_end,'HH24:MI')) from proguard_private.mary_notification_preferences p where p.actor_id=auth.uid()),jsonb_build_object('quiet_start',null,'quiet_end',null));
end;$$;
create function proguard_private.mary_notification_preferences_set(p_start text,p_end text) returns boolean language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or not exists(select 1 from public.memberships m where m.user_id=auth.uid() and m.active) then raise exception 'Staff required' using errcode='42501';end if;
 if not ((p_start is null and p_end is null) or (p_start is not null and p_end is not null and p_start~'^([01][0-9]|2[0-3]):[0-5][0-9]$' and p_end~'^([01][0-9]|2[0-3]):[0-5][0-9]$' and p_start<>p_end)) then raise exception 'Invalid quiet hours' using errcode='22023';end if;
 insert into proguard_private.mary_notification_preferences(actor_id,quiet_start,quiet_end) values(auth.uid(),p_start::time,p_end::time)
 on conflict(actor_id) do update set quiet_start=excluded.quiet_start,quiet_end=excluded.quiet_end,updated_at=clock_timestamp();
 return true;
end;$$;
create function public.mary_notification_preferences_read() returns jsonb language sql stable security invoker set search_path='' as $$select proguard_private.mary_notification_preferences_read()$$;
create function public.mary_notification_preferences_set(p_start text,p_end text) returns boolean language sql security invoker set search_path='' as $$select proguard_private.mary_notification_preferences_set(p_start,p_end)$$;
revoke all on function proguard_private.mary_notification_quiet(uuid,text,timestamptz),proguard_private.mary_notification_preferences_read(),proguard_private.mary_notification_preferences_set(text,text),public.mary_notification_preferences_read(),public.mary_notification_preferences_set(text,text) from public,anon,authenticated,service_role;
grant execute on function proguard_private.mary_notification_preferences_read(),proguard_private.mary_notification_preferences_set(text,text),public.mary_notification_preferences_read(),public.mary_notification_preferences_set(text,text) to authenticated;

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
 and not proguard_private.mary_notification_quiet(c.staff_user,j.kind,now())
 and not exists(select 1 from proguard_private.meta_contact_blocks b where (b.channel,b.account_ref,b.recipient_ref,b.sender_ref)=(t.channel,t.account_ref,t.recipient_ref,t.sender_ref))
 and not exists(select 1 from proguard_private.mary_customer_links l where l.thread_id=t.id and l.state in ('verified','pending','shared'))
 order by case when m.role='manager' then 0 when m.role='finance' then 1 else 2 end,c.updated_at desc,t.id
 limit 1
$function$;
