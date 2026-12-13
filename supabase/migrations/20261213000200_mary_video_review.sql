begin;
create or replace function proguard_private.authorize_wa_media(p_inbox uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare i proguard_private.channel_inbox%rowtype;
begin
 select q.* into i from proguard_private.channel_inbox q join proguard_private.meta_channel_accounts a on a.channel=q.channel and a.provider_account_id=q.provider_account_id and a.provider_recipient_id=q.provider_recipient_id and a.department_id=q.department_id and a.active
 where q.id=p_inbox and q.channel='whatsapp' and q.message_kind in ('audio','image','document','video') and q.media_ref ~ '^[0-9]{1,32}$';
 if auth.uid() is null or not found or not public.can_access_crm(i.department_id) then raise exception 'Media unavailable' using errcode='42501';end if;
 if not proguard_private.consume_mary_request() then return null;end if;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),i.id,'channel_media','download_requested');
 return jsonb_build_object('account',i.provider_account_id,'recipient',i.provider_recipient_id,'media',i.media_ref,'kind',i.message_kind);
end; $$;
create or replace function proguard_private.begin_mary_media(p_operation text,p_inbox uuid,p_digest text,p_bytes integer,p_limit integer) returns uuid
language plpgsql security definer set search_path='' as $$
declare r text:=proguard_private.mary_core_role();i proguard_private.channel_inbox%rowtype;j uuid;
begin
 if auth.uid() is null or r is null then raise exception 'Mary access denied' using errcode='42501';end if;
 if p_operation is null or p_operation not in ('transcription','vision','text','local_scan','speech') or p_bytes is null or p_bytes not between 1 and 3500000 or (p_operation='speech' and (p_inbox is not null or p_digest is not null or p_bytes>4800)) or (p_operation<>'speech' and (p_digest is null or p_digest !~ '^[a-f0-9]{64}$')) then raise exception 'Invalid media operation' using errcode='22023';end if;
 if p_inbox is not null then
  select * into i from proguard_private.channel_inbox where id=p_inbox;
  if not found or not public.can_access_crm(i.department_id) then raise exception 'Inbox access denied' using errcode='42501';end if;
  if i.message_kind is null or not ((i.message_kind='video' and p_operation='vision') or (i.message_kind='audio' and p_operation='transcription') or (i.message_kind='image' and p_operation in ('vision','local_scan')) or (i.message_kind='document' and p_operation in ('text','local_scan','vision'))) then raise exception 'Media kind mismatch' using errcode='22023';end if;
 end if;
 if not proguard_private.consume_mary_request() then return null;end if;
 if p_operation in ('transcription','vision','speech') then
  if p_limit is null or p_limit not between 1 and 30 then raise exception 'Invalid media budget' using errcode='22023';end if;
  if not proguard_private.reserve_mary_model_call(p_limit) then return null;end if;
 end if;
 insert into proguard_private.mary_media_jobs(actor_id,inbox_id,operation,digest,byte_count) values(auth.uid(),p_inbox,p_operation,p_digest,p_bytes) returning id into j;
 return j;
end; $$;
commit;
