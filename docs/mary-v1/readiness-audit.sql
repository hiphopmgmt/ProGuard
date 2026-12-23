-- Read-only Mary v1.0 release diagnostics. Run as an authorized administrator.
-- Counts and boolean evidence only; never expose customer data or credentials.
select jsonb_build_object(
 'observed_at',clock_timestamp(),
 'semantic', (select jsonb_build_object('at',created_at,'total',total,'passed',passed,'failed',failed)
   from proguard_private.mary_cognitive_certification where suite='semantic_v3'
   order by created_at desc, failed desc, id desc limit 1),
 'database',jsonb_build_object(
   'context_migration',exists(select 1 from information_schema.columns where table_schema='proguard_private' and table_name='mary_contextual_turns' and column_name='service_subject'),
   'nautical_migration',to_regprocedure('proguard_private.nautical_mary_edit_payload(jsonb,jsonb)') is not null
    and exists(select from pg_proc where oid=to_regprocedure('proguard_private.nautical_action(text,jsonb,uuid,text)')
     and position('proguard_private.nautical_mary_edit_payload(' in prosrc)>0),
   'erp_integration',to_regprocedure('proguard_private.mary_crm_link(uuid,uuid)') is not null
    and to_regprocedure('proguard_private.mary_language_plan(text)') is not null
    and to_regprocedure('public.reschedule_booking_hold(uuid,bigint,timestamptz)') is not null
    and to_regprocedure('public.mary_read_shortcut(text,text,text,text)') is not null
    and to_regprocedure('public.record_asaas_sandbox_evidence(text,text,text,uuid,bigint,text)') is not null
    and exists(select from pg_trigger where tgrelid=to_regclass('proguard_private.mary_threads')
      and tgname='mary_guard_resume' and tgenabled in ('O','A') and tgfoid=to_regprocedure('proguard_private.mary_guard_resume()')),
   'repeat_history_migration',to_regprocedure('proguard_private.mary_repeat_service(uuid,uuid)') is not null,
   'public_knowledge_enabled',exists(select 1 from proguard_private.mary_public_kb_control where enabled)),
 'catalog',jsonb_build_object(
   'services_total',(select count(*) from proguard_private.services),
   'services_active',(select count(*) from proguard_private.services where active),
   'services_active_priced',(select count(*) from proguard_private.services s where s.active and exists(select 1 from proguard_private.service_prices p where p.service_id=s.id and p.valid_from<=now() and (p.valid_until is null or p.valid_until>now()))),
   'resources_total',(select count(*) from proguard_private.booking_resources),
   'resources_active',(select count(*) from proguard_private.booking_resources where active),
   'jetski_resources_active',(select count(*) from proguard_private.booking_resources where kind='jetski' and active)),
 'channels',jsonb_build_object(
   'whatsapp_enabled',exists(select 1 from proguard_private.meta_channel_accounts where channel='whatsapp' and active and outbound_enabled),
   'instagram_enabled',exists(select 1 from proguard_private.meta_channel_accounts where channel='instagram' and active and outbound_enabled),
   'outbound_accepted',(select count(*) from proguard_private.meta_outbound where channel='whatsapp' and status='accepted'),
   'outbound_delivered_or_read',(select count(*) from proguard_private.meta_outbound o where o.channel='whatsapp' and o.status='accepted'
     and exists(select from proguard_private.meta_channel_accounts a
      where (a.channel,a.provider_account_id,a.provider_recipient_id,a.department_id)=(o.channel,o.account_ref,o.recipient_ref,o.department_id)
       and a.active and a.outbound_enabled) and o.provider_status in ('delivered','read') and exists(select 1 from proguard_private.meta_delivery_events e where (e.channel,e.account_ref,e.recipient_ref,e.provider_id,e.sender_ref)=(o.channel,o.account_ref,o.recipient_ref,o.provider_id,o.sender_ref) and e.status in ('delivered','read'))),
   'instagram_delivered_or_read',(select count(*) from proguard_private.meta_outbound o where o.channel='instagram' and o.status='accepted'
     and exists(select from proguard_private.meta_channel_accounts a
      where (a.channel,a.provider_account_id,a.provider_recipient_id,a.department_id)=(o.channel,o.account_ref,o.recipient_ref,o.department_id)
       and a.active and a.outbound_enabled) and o.provider_status in ('delivered','read') and exists(select 1 from proguard_private.meta_delivery_events e where (e.channel,e.account_ref,e.recipient_ref,e.provider_id,e.sender_ref)=(o.channel,o.account_ref,o.recipient_ref,o.provider_id,o.sender_ref) and e.status in ('delivered','read'))),
   'instagram_uncertain',(select count(*) from proguard_private.meta_outbound where channel='instagram' and status='uncertain'),
   'expired_sends',(select count(*) from proguard_private.meta_outbound where status='sending' and (lease_until is null or lease_until<=clock_timestamp())),
   'outbound_uncertain',(select count(*) from proguard_private.meta_outbound where channel='whatsapp' and status='uncertain'),
   'audio_jobs_total',(select count(*) from proguard_private.mary_audio_jobs),
   'audio_jobs_transcribed',(select count(*) from proguard_private.mary_audio_jobs where state='transcribed')),
 'operations',jsonb_build_object(
   'pending_handoffs',(select count(*) from proguard_private.mary_handoff_cases where state='pending'),
   'memory_events',(select count(*) from proguard_private.mary_memory_events),
   'release_check_attestations',(select count(*) from proguard_private.ops_release_checks))
) as readiness_evidence;
