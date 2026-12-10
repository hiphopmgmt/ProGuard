create or replace function proguard_private.admin_enable_mary_pilot_faqs(p_account uuid,p_knowledge_ids uuid[],p_evidence text,p_days integer)
returns integer language plpgsql security definer set search_path to '' as $bulk$
declare kid uuid; n integer:=0;
begin
 if not proguard_private.ops_is_admin() then raise exception 'Admin MFA required' using errcode='42501';end if;
 if p_knowledge_ids is null or cardinality(p_knowledge_ids) not between 1 and 10 or array_position(p_knowledge_ids,null) is not null or p_days is null or p_days not between 1 and 30 or p_evidence is null or char_length(trim(p_evidence)) not between 3 and 400 then raise exception 'Invalid pilot approval' using errcode='22023';end if;
 if not exists(select 1 from proguard_private.meta_channel_accounts a where a.setup_id=p_account and a.channel='whatsapp' and a.provider_account_id='1172289471849809' and a.provider_recipient_id='1418409091364984' and a.active and a.outbound_enabled) then raise exception 'Official enabled account required' using errcode='42501';end if;
 for kid in select distinct unnest(p_knowledge_ids) loop
  if not exists(select 1 from public.mary_knowledge k where k.id=kid and k.status='published' and k.audience='external_review' and proguard_private.mary_public_pilot_match(k.title,k.answer,null)) then raise exception 'Invalid public pilot FAQ' using errcode='23514';end if;
  perform proguard_private.admin_set_mary_auto_faq(p_account,kid,true,p_evidence,p_days);
  n:=n+1;
 end loop;
 return n;
end;$bulk$;
revoke all on function proguard_private.admin_enable_mary_pilot_faqs(uuid,uuid[],text,integer) from public,anon;
grant execute on function proguard_private.admin_enable_mary_pilot_faqs(uuid,uuid[],text,integer) to authenticated;
create or replace function public.admin_enable_mary_pilot_faqs(p_account uuid,p_knowledge_ids uuid[],p_evidence text,p_days integer) returns integer language sql set search_path to '' as $bulk$ select proguard_private.admin_enable_mary_pilot_faqs(p_account,p_knowledge_ids,p_evidence,p_days); $bulk$;
revoke all on function public.admin_enable_mary_pilot_faqs(uuid,uuid[],text,integer) from public,anon;
grant execute on function public.admin_enable_mary_pilot_faqs(uuid,uuid[],text,integer) to authenticated;
