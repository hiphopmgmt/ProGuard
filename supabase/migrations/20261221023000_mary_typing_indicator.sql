-- WhatsApp shows a typing indicator only when the inbound message is marked
-- read and the reply is still being prepared. The worker needs the queued
-- message ids, and the outbound claim needs the same id so the indicator can
-- be refreshed immediately before the reply.

create or replace function proguard_private.mary_typing_targets(p_limit integer) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if (select auth.jwt()->>'role') is distinct from 'service_role' then raise exception 'Service required' using errcode='42501'; end if;
 if p_limit is null or p_limit not between 1 and 20 then raise exception 'Invalid batch' using errcode='22023'; end if;
 return coalesce((
  select jsonb_agg(provider_event_id order by received_at, id)
  from (
   select provider_event_id, received_at, id
   from proguard_private.channel_inbox
   where channel='whatsapp' and status='queued'
     and provider_event_id ~ '^wamid\.[A-Za-z0-9._=-]{8,240}$'
     and received_at > clock_timestamp() - interval '10 minutes'
   order by received_at, id
   limit p_limit
  ) queued
 ), '[]'::jsonb);
end;
$$;
revoke all on function proguard_private.mary_typing_targets(integer) from public, anon, authenticated, service_role;
grant execute on function proguard_private.mary_typing_targets(integer) to service_role;

create or replace function public.mary_typing_targets(p_limit integer) returns jsonb
language sql stable security invoker set search_path='' as $$
 select proguard_private.mary_typing_targets(p_limit)
$$;
revoke all on function public.mary_typing_targets(integer) from public, anon, authenticated, service_role;
grant execute on function public.mary_typing_targets(integer) to service_role;

CREATE OR REPLACE FUNCTION proguard_private.claim_meta_outbound(p_channel text, p_account text, p_recipient text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare o proguard_private.meta_outbound%rowtype;t proguard_private.mary_threads%rowtype;l uuid; inbound text;
begin
 if (select auth.jwt()->>'role') is distinct from 'service_role' then raise exception 'Service required' using errcode='42501';end if;
 if not exists(select 1 from proguard_private.meta_channel_accounts a where a.channel=p_channel and a.provider_account_id=p_account and a.provider_recipient_id=p_recipient and a.active and a.outbound_enabled) then return null;end if;
 update proguard_private.meta_outbound set status='uncertain',error_code='lease_expired',lease=null,lease_until=null where channel=p_channel and account_ref=p_account and recipient_ref=p_recipient and status='sending' and lease_until<=clock_timestamp();
 for o in select * from proguard_private.meta_outbound where channel=p_channel and account_ref=p_account and recipient_ref=p_recipient and status='queued' and next_at<=clock_timestamp() order by next_at,id limit 20 for update skip locked loop
 select * into t from proguard_private.mary_threads where id=o.thread_id;
 if o.expires_at<=clock_timestamp() or o.attempts>=3 or (o.auto_proactive_id is not null and not proguard_private.mary_proactive_eligible(o.id)) or (o.auto_proactive_id is null and not proguard_private.meta_allowed(o.thread_id,o.kind,o.asset_id)) or (o.auto_public_topic is not null and not proguard_private.mary_public_outbound_eligible(o.id)) or (o.nautical_direct_vessel_id is not null and not proguard_private.nautical_direct_eligible(o.id)) or (o.nautical_direct_vessel_id is null and o.auto_proactive_id is null and o.auto_public_topic is null and (not exists(select 1 from public.memberships m where m.user_id=o.approved_by and m.active and (m.role='admin' or (m.role='manager' and m.department_id=o.department_id))) or not exists(select 1 from public.memberships m where m.user_id=o.created_by and m.active and (m.role='admin' or (m.role in ('manager','operator') and m.department_id=o.department_id))) or (o.auto_knowledge_id is not null and not proguard_private.mary_auto_eligible(o.id)))) or (t.state='human_owned' and t.owner_id is distinct from o.created_by) or (o.asset_id is not null and not exists(select 1 from proguard_private.meta_send_assets s where s.id=o.asset_id and jsonb_build_object('provider_ref',s.provider_ref,'language',s.language,'kind',s.kind,'label',s.label)=o.asset_snapshot)) then
 update proguard_private.meta_outbound set status='cancelled',error_code='eligibility_changed' where id=o.id;
 insert into proguard_private.meta_send_audit(outbound_id,operation) values(o.id,'eligibility_changed');continue;end if;
 l:=gen_random_uuid();
 update proguard_private.meta_outbound set status='sending',attempts=attempts+1,lease=l,lease_until=clock_timestamp()+interval '2 minutes' where id=o.id;
 insert into proguard_private.meta_send_audit(outbound_id,operation) values(o.id,'claimed');
 select i.provider_event_id into inbound from proguard_private.channel_inbox i where i.id=o.inbox_id;
 return jsonb_build_object('id',o.id,'lease',l,'channel',o.channel,'account',o.account_ref,'recipient',o.recipient_ref,'to',o.sender_ref,'audience',o.recipient_kind,'kind',o.kind,'text',o.body,'asset',o.asset_snapshot,'attempt',o.attempts+1,'inbound_message_id',inbound);
 end loop;return null;
end; $function$;
