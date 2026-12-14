-- M10, M22. Meta IDs are scoped to the receiving account. Keep existing rows.
begin;
set local lock_timeout = '3s';

alter table proguard_private.channel_inbox
  add constraint channel_inbox_account_event unique nulls not distinct
    (channel,provider_account_id,provider_recipient_id,provider_event_id),
  drop constraint channel_inbox_channel_provider_event_id_key;
create index mary_inbox_latest on proguard_private.channel_inbox
 (channel,provider_account_id,provider_recipient_id,sender_ref,received_at desc);

-- The ingress controller authenticates the raw signed envelope. A retransmitted
-- envelope may have a different hash because individual messages are rebatched.
-- Deduplicate by event, comparing the immutable contents, not the envelope.
create or replace function proguard_private.receive_meta_events(
 p_channel text,p_account text,p_recipient text,p_body_hash text,p_events jsonb
) returns integer language plpgsql security definer set search_path='' as $$
declare
 d uuid; e jsonb; n integer:=0; seen proguard_private.channel_inbox%rowtype;
 event_at timestamptz;
begin
 if (select auth.jwt()->>'role') is distinct from 'service_role' then
   raise exception 'Ingress access denied' using errcode='42501';
 end if;
 if p_channel not in ('whatsapp','instagram') or p_body_hash is null
    or p_body_hash !~ '^[a-f0-9]{64}$' or jsonb_typeof(p_events) is distinct from 'array'
    or jsonb_array_length(p_events)>1000 then
   raise exception 'Invalid ingress batch' using errcode='22023';
 end if;
 select department_id into d from proguard_private.meta_channel_accounts
 where channel=p_channel and provider_account_id=p_account and provider_recipient_id=p_recipient and active;
 if not found then raise exception 'Channel not configured' using errcode='42501'; end if;
 for e in select value from jsonb_array_elements(p_events) loop
   if jsonb_typeof(e) is distinct from 'object' or e->>'event_id' is null
      or e->>'sender_ref' is null or e->>'kind' is null then
     raise exception 'Invalid ingress event' using errcode='22023';
   end if;
   event_at:=(e->>'provider_at')::timestamptz;
   if event_at<=timestamptz '2000-01-01 UTC' or event_at>clock_timestamp() then event_at:=null; end if;
   insert into proguard_private.channel_inbox
     (channel,provider_event_id,body_sha256,provider_account_id,provider_recipient_id,
      department_id,sender_ref,message_kind,message_text,media_ref,provider_event_at,received_at)
   values (p_channel,e->>'event_id',p_body_hash,p_account,p_recipient,d,e->>'sender_ref',
           e->>'kind',e->>'text',e->>'media_ref',event_at,clock_timestamp())
   on conflict on constraint channel_inbox_account_event do nothing;
   if found then
     n:=n+1;
   else
     select * into strict seen from proguard_private.channel_inbox
      where (channel,provider_account_id,provider_recipient_id,provider_event_id)
        =(p_channel,p_account,p_recipient,e->>'event_id');
     if (seen.department_id,seen.sender_ref,seen.message_kind,seen.message_text,seen.media_ref,seen.provider_event_at)
        is distinct from (d,e->>'sender_ref',e->>'kind',e->>'text',e->>'media_ref',event_at) then
       raise exception 'Conflicting inbound replay' using errcode='22023';
     end if;
   end if;
   if e->>'kind'='text' and lower(trim(coalesce(e->>'text',''))) ~
     '^(stop|pare|parar|sair|descadastrar|unsubscribe|sem lembretes|cancelar (as )?(mensagens|notificaç[õo]es|lembretes)|n[ãa]o (me envie|quero receber)( mais)? (mensagens|lembretes))[.! ]*$' then
     insert into proguard_private.meta_contact_blocks(channel,account_ref,recipient_ref,sender_ref)
      values(p_channel,p_account,p_recipient,e->>'sender_ref') on conflict do nothing;
   end if;
 end loop;
 return n;
end; $$;

-- The staff console replaces these read-only switches later. Independent of
-- these pause controls, no dispatch account, cost, template or consent is seeded.
create function proguard_private.mary_global_enabled() returns boolean
language sql stable set search_path='' as $$ select true $$;
create function proguard_private.mary_reminders_enabled() returns boolean
language sql stable set search_path='' as $$ select true $$;
create function proguard_private.mary_automation_allowed(p_thread uuid)
returns boolean language sql stable set search_path='' as $$
 select proguard_private.mary_global_enabled() and exists (
   select 1 from proguard_private.mary_threads t
   join proguard_private.meta_channel_accounts a
     on (a.channel,a.provider_account_id,a.provider_recipient_id,a.department_id)
      =(t.channel,t.account_ref,t.recipient_ref,t.department_id) and a.active and a.outbound_enabled
   where t.id=p_thread and t.state='review_only'
     and not exists (select from proguard_private.mary_handoff_cases h
       where h.thread_id=t.id and h.state in ('pending','owned'))
     and not exists (select from proguard_private.meta_contact_blocks b
       where (b.channel,b.account_ref,b.recipient_ref,b.sender_ref)
        =(t.channel,t.account_ref,t.recipient_ref,t.sender_ref))
 )
$$;
revoke all on function proguard_private.mary_global_enabled(),
 proguard_private.mary_reminders_enabled(),proguard_private.mary_automation_allowed(uuid)
 from public,anon,authenticated,service_role;
commit;
