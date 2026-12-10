CREATE OR REPLACE FUNCTION proguard_private.admin_set_mary_auto_faq(p_account uuid, p_knowledge uuid, p_enabled boolean, p_evidence text, p_days integer)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ 
declare a proguard_private.meta_channel_accounts%rowtype;k public.mary_knowledge%rowtype;
begin
 if not proguard_private.ops_is_admin() then raise exception 'Admin MFA required' using errcode='42501';end if;
 select * into a from proguard_private.meta_channel_accounts where setup_id=p_account;
 if not found then raise exception 'Unknown account' using errcode='22023';end if;
 select * into k from public.mary_knowledge mk where mk.id=p_knowledge and (mk.department_id=a.department_id or (a.channel='whatsapp' and a.provider_account_id='1172289471849809' and a.provider_recipient_id='1418409091364984' and proguard_private.mary_public_pilot_match(mk.title,mk.answer,null)) or (p_enabled=false and exists(select 1 from proguard_private.mary_auto_faq_policy p where p.account_id=a.setup_id and p.knowledge_id=mk.id)));
 if not found or p_enabled is null or p_evidence is null or char_length(trim(p_evidence)) not between 3 and 400 or p_days is null or p_days not between 1 and 30 then raise exception 'Invalid policy' using errcode='22023';end if;
 if p_enabled and (k.status<>'published' or k.audience<>'external_review' or k.reviewed_by is null or ((k.reviewed_by=k.created_by or auth.uid()=k.created_by) and not (a.channel='whatsapp' and a.provider_account_id='1172289471849809' and a.provider_recipient_id='1418409091364984' and k.reviewed_by=k.created_by and auth.uid()=k.created_by and proguard_private.mary_public_pilot_match(k.title,k.answer,null))) or char_length(trim(k.answer)) not between 1 and 1000) then raise exception 'Independent approved FAQ required' using errcode='23514';end if;
 insert into proguard_private.mary_auto_faq_policy(account_id,knowledge_id,answer_hash,enabled,approved_by,evidence,expires_at) values(a.setup_id,k.id,encode(sha256(convert_to(k.answer,'UTF8')),'hex'),p_enabled,auth.uid(),trim(p_evidence),now()+make_interval(days=>p_days))
 on conflict(account_id,knowledge_id) do update set answer_hash=excluded.answer_hash,enabled=excluded.enabled,approved_by=excluded.approved_by,evidence=excluded.evidence,expires_at=excluded.expires_at,updated_at=clock_timestamp();
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),k.id,'mary_auto_faq',case when p_enabled and (a.channel='whatsapp' and a.provider_account_id='1172289471849809' and a.provider_recipient_id='1418409091364984' and k.reviewed_by=k.created_by and auth.uid()=k.created_by and proguard_private.mary_public_pilot_match(k.title,k.answer,null)) then 'enabled_admin_low_risk' when p_enabled then 'enabled' else 'disabled' end);return true;
end; $function$
;
