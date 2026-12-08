
-- Release setup: no credential storage or provider provisioning. All newly registered accounts disabled.
alter table proguard_private.meta_channel_accounts add column setup_id uuid not null default gen_random_uuid() unique;
alter table proguard_private.meta_channel_accounts add column setup_evidence text;
alter table proguard_private.meta_outbound add column auto_knowledge_id uuid references public.mary_knowledge(id);
create table proguard_private.mary_auto_faq_policy(
 account_id uuid not null references proguard_private.meta_channel_accounts(setup_id),
 knowledge_id uuid not null references public.mary_knowledge(id),
 answer_hash text not null check(answer_hash ~ '^[a-f0-9]{64}$'),
 enabled boolean not null default false,
 approved_by uuid not null,
 evidence text not null check(char_length(trim(evidence)) between 3 and 400),
 expires_at timestamptz not null,updated_at timestamptz not null default clock_timestamp(),
 primary key(account_id,knowledge_id)
);
alter table proguard_private.mary_auto_faq_policy enable row level security;
revoke all on proguard_private.mary_auto_faq_policy from public,anon,authenticated,service_role;
create function proguard_private.admin_register_meta_account(p_channel text,p_account text,p_recipient text,p_dept uuid,p_evidence text) returns uuid language plpgsql security definer set search_path='' as $$ 
declare a proguard_private.meta_channel_accounts%rowtype;i uuid;
begin
 if not proguard_private.ops_is_admin() then raise exception 'Admin MFA required' using errcode='42501';end if;
 if p_channel is null or p_channel not in ('whatsapp','instagram') or p_account is null or p_account !~ '^[0-9]{1,32}$' or p_recipient is null or p_recipient !~ '^[0-9]{1,32}$' or (p_channel='instagram' and p_account<>p_recipient) or p_dept is null or p_evidence is null or char_length(trim(p_evidence)) not between 3 and 400 then raise exception 'Invalid configuration' using errcode='22023';end if;
 insert into proguard_private.meta_channel_accounts(channel,provider_account_id,provider_recipient_id,department_id,setup_evidence) values(p_channel,p_account,p_recipient,p_dept,trim(p_evidence)) on conflict do nothing returning setup_id into i;
 if i is null then select * into a from proguard_private.meta_channel_accounts where channel=p_channel and provider_account_id=p_account and provider_recipient_id=p_recipient;
 if not found or a.department_id<>p_dept then raise exception 'Account already assigned' using errcode='23505';end if;return a.setup_id;end if;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),i,'meta_account','registered_disabled');return i;
end; $$;
revoke all on function proguard_private.admin_register_meta_account(text,text,text,uuid,text) from public,anon,authenticated,service_role;
grant execute on function proguard_private.admin_register_meta_account(text,text,text,uuid,text) to authenticated;
create function public.admin_register_meta_account(p_channel text,p_account text,p_recipient text,p_dept uuid,p_evidence text) returns uuid language sql security invoker set search_path='' as $$ select proguard_private.admin_register_meta_account(p_channel,p_account,p_recipient,p_dept,p_evidence); $$;
revoke all on function public.admin_register_meta_account(text,text,text,uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.admin_register_meta_account(text,text,text,uuid,text) to authenticated;
create function proguard_private.admin_set_meta_account(p_id uuid,p_ingress boolean,p_outbound boolean,p_evidence text) returns boolean language plpgsql security definer set search_path='' as $$ 
declare a proguard_private.meta_channel_accounts%rowtype;
begin
 if not proguard_private.ops_is_admin() then raise exception 'Admin MFA required' using errcode='42501';end if;
 if p_ingress is null or p_outbound is null or (p_outbound and not p_ingress) or p_evidence is null or char_length(trim(p_evidence)) not between 3 and 400 then raise exception 'Invalid configuration' using errcode='22023';end if;
 select * into a from proguard_private.meta_channel_accounts where setup_id=p_id for update;
 if not found then raise exception 'Unknown account' using errcode='22023';end if;
 update proguard_private.meta_channel_accounts set active=p_ingress,outbound_enabled=p_outbound,setup_evidence=trim(p_evidence) where setup_id=p_id;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),p_id,'meta_account',case when p_outbound then 'outbound_enabled' when p_ingress then 'ingress_enabled' else 'disabled' end);return true;
end; $$;
revoke all on function proguard_private.admin_set_meta_account(uuid,boolean,boolean,text) from public,anon,authenticated,service_role;
grant execute on function proguard_private.admin_set_meta_account(uuid,boolean,boolean,text) to authenticated;
create function public.admin_set_meta_account(p_id uuid,p_ingress boolean,p_outbound boolean,p_evidence text) returns boolean language sql security invoker set search_path='' as $$ select proguard_private.admin_set_meta_account(p_id,p_ingress,p_outbound,p_evidence); $$;
revoke all on function public.admin_set_meta_account(uuid,boolean,boolean,text) from public,anon,authenticated,service_role;
grant execute on function public.admin_set_meta_account(uuid,boolean,boolean,text) to authenticated;
create function proguard_private.admin_register_meta_asset(p_account_id uuid,p_kind text,p_ref text,p_language text,p_label text,p_evidence text,p_days integer) returns uuid language plpgsql security definer set search_path='' as $$ 
declare a proguard_private.meta_channel_accounts%rowtype;i uuid;
begin
 if not proguard_private.ops_is_admin() then raise exception 'Admin MFA required' using errcode='42501';end if;
 select * into a from proguard_private.meta_channel_accounts where setup_id=p_account_id and channel='whatsapp';
 if not found or p_kind is null or p_kind not in ('template','image','audio','document','video') or p_ref is null or p_label is null or char_length(trim(p_label)) not between 1 and 160 or p_evidence is null or char_length(trim(p_evidence)) not between 3 and 400 or p_days is null or p_days not between 1 and 30 or (p_kind='template' and (p_ref !~ '^[a-z0-9_]{1,128}$' or p_language is null or p_language !~ '^[a-z]{2}(_[A-Z]{2})?$')) or (p_kind<>'template' and (p_ref !~ '^[0-9]{1,32}$' or p_language is not null)) then raise exception 'Invalid asset' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended(p_account_id::text||':'||p_kind||':'||p_ref||':'||coalesce(p_language,''),0));
 select id into i from proguard_private.meta_send_assets where channel=a.channel and account_ref=a.provider_account_id and recipient_ref=a.provider_recipient_id and kind=p_kind and provider_ref=p_ref and language is not distinct from p_language limit 1;
 if found then update proguard_private.meta_send_assets set active=false,label=trim(p_label),evidence_ref=trim(p_evidence),expires_at=now()+make_interval(days=>p_days) where id=i;
 else insert into proguard_private.meta_send_assets(channel,account_ref,recipient_ref,kind,provider_ref,language,label,evidence_ref,active,expires_at) values(a.channel,a.provider_account_id,a.provider_recipient_id,p_kind,p_ref,p_language,trim(p_label),trim(p_evidence),false,now()+make_interval(days=>p_days)) returning id into i;end if;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),i,'meta_asset','registered_disabled');return i;
end; $$;
revoke all on function proguard_private.admin_register_meta_asset(uuid,text,text,text,text,text,integer) from public,anon,authenticated,service_role;
grant execute on function proguard_private.admin_register_meta_asset(uuid,text,text,text,text,text,integer) to authenticated;
create function public.admin_register_meta_asset(p_account_id uuid,p_kind text,p_ref text,p_language text,p_label text,p_evidence text,p_days integer) returns uuid language sql security invoker set search_path='' as $$ select proguard_private.admin_register_meta_asset(p_account_id,p_kind,p_ref,p_language,p_label,p_evidence,p_days); $$;
revoke all on function public.admin_register_meta_asset(uuid,text,text,text,text,text,integer) from public,anon,authenticated,service_role;
grant execute on function public.admin_register_meta_asset(uuid,text,text,text,text,text,integer) to authenticated;
create function proguard_private.admin_set_meta_asset(p_id uuid,p_active boolean) returns boolean language plpgsql security definer set search_path='' as $$ 
begin
 if not proguard_private.ops_is_admin() then raise exception 'Admin MFA required' using errcode='42501';end if;
 if p_active is null then raise exception 'Invalid status' using errcode='22023';end if;
 update proguard_private.meta_send_assets set active=p_active where id=p_id and (not p_active or expires_at>now());if not found then return false;end if;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),p_id,'meta_asset',case when p_active then 'enabled' else 'disabled' end);return true;
end; $$;
revoke all on function proguard_private.admin_set_meta_asset(uuid,boolean) from public,anon,authenticated,service_role;
grant execute on function proguard_private.admin_set_meta_asset(uuid,boolean) to authenticated;
create function public.admin_set_meta_asset(p_id uuid,p_active boolean) returns boolean language sql security invoker set search_path='' as $$ select proguard_private.admin_set_meta_asset(p_id,p_active); $$;
revoke all on function public.admin_set_meta_asset(uuid,boolean) from public,anon,authenticated,service_role;
grant execute on function public.admin_set_meta_asset(uuid,boolean) to authenticated;
create function proguard_private.admin_set_mary_auto_faq(p_account uuid,p_knowledge uuid,p_enabled boolean,p_evidence text,p_days integer) returns boolean language plpgsql security definer set search_path='' as $$ 
declare a proguard_private.meta_channel_accounts%rowtype;k public.mary_knowledge%rowtype;
begin
 if not proguard_private.ops_is_admin() then raise exception 'Admin MFA required' using errcode='42501';end if;
 select * into a from proguard_private.meta_channel_accounts where setup_id=p_account;
 if not found then raise exception 'Unknown account' using errcode='22023';end if;
 select * into k from public.mary_knowledge where id=p_knowledge and department_id=a.department_id;
 if not found or p_enabled is null or p_evidence is null or char_length(trim(p_evidence)) not between 3 and 400 or p_days is null or p_days not between 1 and 30 then raise exception 'Invalid policy' using errcode='22023';end if;
 if p_enabled and (k.status<>'published' or k.audience<>'external_review' or k.reviewed_by is null or k.reviewed_by=k.created_by or auth.uid()=k.created_by or char_length(trim(k.answer)) not between 1 and 1000) then raise exception 'Independent approved FAQ required' using errcode='23514';end if;
 insert into proguard_private.mary_auto_faq_policy(account_id,knowledge_id,answer_hash,enabled,approved_by,evidence,expires_at) values(a.setup_id,k.id,encode(sha256(convert_to(k.answer,'UTF8')),'hex'),p_enabled,auth.uid(),trim(p_evidence),now()+make_interval(days=>p_days))
 on conflict(account_id,knowledge_id) do update set answer_hash=excluded.answer_hash,enabled=excluded.enabled,approved_by=excluded.approved_by,evidence=excluded.evidence,expires_at=excluded.expires_at,updated_at=clock_timestamp();
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),k.id,'mary_auto_faq',case when p_enabled then 'enabled' else 'disabled' end);return true;
end; $$;
revoke all on function proguard_private.admin_set_mary_auto_faq(uuid,uuid,boolean,text,integer) from public,anon,authenticated,service_role;
grant execute on function proguard_private.admin_set_mary_auto_faq(uuid,uuid,boolean,text,integer) to authenticated;
create function public.admin_set_mary_auto_faq(p_account uuid,p_knowledge uuid,p_enabled boolean,p_evidence text,p_days integer) returns boolean language sql security invoker set search_path='' as $$ select proguard_private.admin_set_mary_auto_faq(p_account,p_knowledge,p_enabled,p_evidence,p_days); $$;
revoke all on function public.admin_set_mary_auto_faq(uuid,uuid,boolean,text,integer) from public,anon,authenticated,service_role;
grant execute on function public.admin_set_mary_auto_faq(uuid,uuid,boolean,text,integer) to authenticated;

create function proguard_private.mary_auto_eligible(p_id uuid) returns boolean language sql stable security invoker set search_path='' as $$
 select exists(select 1 from proguard_private.meta_outbound o
 join proguard_private.mary_threads t on t.id=o.thread_id and t.state='review_only'
 join proguard_private.meta_channel_accounts a on a.channel=o.channel and a.provider_account_id=o.account_ref and a.provider_recipient_id=o.recipient_ref and a.department_id=o.department_id and a.active and a.outbound_enabled
 join proguard_private.mary_auto_faq_policy p on p.account_id=a.setup_id and p.knowledge_id=o.auto_knowledge_id and p.enabled and p.expires_at>now() and p.approved_by=o.approved_by
 join public.mary_knowledge k on k.id=p.knowledge_id and k.department_id=o.department_id and k.status='published' and k.audience='external_review' and k.answer=o.body and p.answer_hash=encode(sha256(convert_to(k.answer,'UTF8')),'hex') and k.created_by=o.created_by and k.reviewed_by is not null and k.created_by<>k.reviewed_by
 join proguard_private.channel_inbox i on i.id=o.inbox_id and i.provider_event_at>now()-interval '10 minutes'
 join proguard_private.mary_inbound_drafts d on d.inbox_id=i.id and d.thread_id=t.id and d.knowledge_id=k.id and d.reason='approved_external_faq' and d.draft=k.answer
 where o.id=p_id and proguard_private.meta_allowed(t.id,'text',null) and exists(select 1 from proguard_private.mary_external_faq(o.department_id,i.message_text) f where f.id=k.id and f.answer=k.answer)
 and not exists(select 1 from proguard_private.channel_inbox newer where newer.channel=t.channel and newer.provider_account_id=t.account_ref and newer.provider_recipient_id=t.recipient_ref and newer.sender_ref=t.sender_ref and newer.provider_event_at>i.provider_event_at)
 and not exists(select 1 from proguard_private.mary_customer_links l join proguard_private.mary_privacy_requests pr on pr.customer_id=l.customer_id and pr.kind in ('deletion','anonymization','restriction') where l.thread_id=t.id and l.state in ('verified','pending','shared'))
 and exists(select 1 from public.memberships m where m.user_id=k.reviewed_by and m.active and (m.role='admin' or (m.role='manager' and m.department_id=o.department_id)))
 );
$$;
revoke all on function proguard_private.mary_auto_eligible(uuid) from public,anon,authenticated,service_role;
create function proguard_private.queue_mary_auto_faq(p_limit integer) returns integer language plpgsql security definer set search_path='' as $$ 
declare r record;i uuid;n integer:=0;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Service required' using errcode='42501';end if;
 if p_limit is null or p_limit not between 1 and 20 then raise exception 'Invalid batch' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended('mary-auto-faq',0));
 for r in select d.inbox_id,d.thread_id,k.id knowledge_id,k.answer,k.created_by,p.approved_by,t.department_id,t.channel,t.account_ref,t.recipient_ref,t.sender_ref
 from proguard_private.mary_inbound_drafts d join proguard_private.mary_threads t on t.id=d.thread_id and t.state='review_only'
 join proguard_private.channel_inbox q on q.id=d.inbox_id and q.provider_event_at>now()-interval '10 minutes'
 join proguard_private.meta_channel_accounts a on a.channel=t.channel and a.provider_account_id=t.account_ref and a.provider_recipient_id=t.recipient_ref and a.department_id=t.department_id and a.active and a.outbound_enabled
 join proguard_private.mary_auto_faq_policy p on p.account_id=a.setup_id and p.knowledge_id=d.knowledge_id and p.enabled and p.expires_at>now()
 join public.mary_knowledge k on k.id=p.knowledge_id and k.status='published' and k.audience='external_review' and k.answer=d.draft and char_length(trim(k.answer)) between 1 and 1000 and p.answer_hash=encode(sha256(convert_to(k.answer,'UTF8')),'hex')
 where d.reason='approved_external_faq' and not exists(select 1 from proguard_private.meta_outbound o where o.inbox_id=d.inbox_id)
 order by q.provider_event_at,d.inbox_id limit p_limit
 loop
 if not proguard_private.meta_allowed(r.thread_id,'text',null) then continue;end if;
 insert into proguard_private.meta_outbound(thread_id,inbox_id,department_id,channel,account_ref,recipient_ref,sender_ref,kind,body,status,request_key,created_by,approved_by,approved_at,auto_knowledge_id,expires_at)
 values(r.thread_id,r.inbox_id,r.department_id,r.channel,r.account_ref,r.recipient_ref,r.sender_ref,'text',r.answer,'queued',gen_random_uuid(),r.created_by,r.approved_by,clock_timestamp(),r.knowledge_id,clock_timestamp()+interval '5 minutes') on conflict do nothing returning id into i;
 if i is null then continue;end if;
 if not proguard_private.mary_auto_eligible(i) then update proguard_private.meta_outbound set status='cancelled',error_code='auto_ineligible' where id=i;
 else n:=n+1;end if;
 insert into proguard_private.meta_send_audit(outbound_id,operation) values(i,'auto_faq_evaluated');
 end loop;return n;
end; $$;
revoke all on function proguard_private.queue_mary_auto_faq(integer) from public,anon,authenticated,service_role;
grant execute on function proguard_private.queue_mary_auto_faq(integer) to service_role;
create function public.queue_mary_auto_faq(p_limit integer) returns integer language sql security invoker set search_path='' as $$ select proguard_private.queue_mary_auto_faq(p_limit); $$;
revoke all on function public.queue_mary_auto_faq(integer) from public,anon,authenticated,service_role;
grant execute on function public.queue_mary_auto_faq(integer) to service_role;
CREATE OR REPLACE FUNCTION proguard_private.claim_meta_outbound(p_channel text, p_account text, p_recipient text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ 
declare o proguard_private.meta_outbound%rowtype;t proguard_private.mary_threads%rowtype;l uuid;
begin
 if (select auth.jwt()->>'role') is distinct from 'service_role' then raise exception 'Service required' using errcode='42501';end if;
 if not exists(select 1 from proguard_private.meta_channel_accounts a where a.channel=p_channel and a.provider_account_id=p_account and a.provider_recipient_id=p_recipient and a.active and a.outbound_enabled) then return null;end if;
 update proguard_private.meta_outbound set status='uncertain',error_code='lease_expired',lease=null,lease_until=null where channel=p_channel and account_ref=p_account and recipient_ref=p_recipient and status='sending' and lease_until<=clock_timestamp();
 for o in select * from proguard_private.meta_outbound where channel=p_channel and account_ref=p_account and recipient_ref=p_recipient and status='queued' and next_at<=clock_timestamp() order by next_at,id limit 20 for update skip locked loop
 select * into t from proguard_private.mary_threads where id=o.thread_id;
 if o.expires_at<=clock_timestamp() or o.attempts>=3 or not proguard_private.meta_allowed(o.thread_id,o.kind,o.asset_id) or not exists(select 1 from public.memberships m where m.user_id=o.approved_by and m.active and (m.role='admin' or (m.role='manager' and m.department_id=o.department_id))) or not exists(select 1 from public.memberships m where m.user_id=o.created_by and m.active and (m.role='admin' or (m.role in ('manager','operator') and m.department_id=o.department_id))) or (o.auto_knowledge_id is not null and not proguard_private.mary_auto_eligible(o.id)) or (t.state='human_owned' and t.owner_id is distinct from o.created_by) or (o.asset_id is not null and not exists(select 1 from proguard_private.meta_send_assets s where s.id=o.asset_id and jsonb_build_object('provider_ref',s.provider_ref,'language',s.language,'kind',s.kind,'label',s.label)=o.asset_snapshot)) then
 update proguard_private.meta_outbound set status='cancelled',error_code='eligibility_changed' where id=o.id;
 insert into proguard_private.meta_send_audit(outbound_id,operation) values(o.id,'eligibility_changed');continue;end if;
 l:=gen_random_uuid();
 update proguard_private.meta_outbound set status='sending',attempts=attempts+1,lease=l,lease_until=clock_timestamp()+interval '2 minutes' where id=o.id;
 insert into proguard_private.meta_send_audit(outbound_id,operation) values(o.id,'claimed');
 return jsonb_build_object('id',o.id,'lease',l,'channel',o.channel,'account',o.account_ref,'recipient',o.recipient_ref,'to',o.sender_ref,'kind',o.kind,'text',o.body,'asset',o.asset_snapshot,'attempt',o.attempts+1);
 end loop;return null;
end; $function$;
create function proguard_private.admin_meta_setup_read() returns jsonb language plpgsql stable security definer set search_path='' as $$ 
begin
 if not proguard_private.ops_is_admin() then raise exception 'Admin MFA required' using errcode='42501';end if;
 return jsonb_build_object('accounts',(select coalesce(jsonb_agg(jsonb_build_object('id',setup_id,'channel',channel,'account',provider_account_id,'recipient',provider_recipient_id,'department_id',department_id,'active',active,'outbound_enabled',outbound_enabled,'evidence',setup_evidence)),'[]'::jsonb) from proguard_private.meta_channel_accounts),
 'assets',(select coalesce(jsonb_agg(to_jsonb(x)),'[]'::jsonb) from (select s.id,a.setup_id account_id,s.kind,s.provider_ref,s.language,s.label,s.active,s.expires_at from proguard_private.meta_send_assets s join proguard_private.meta_channel_accounts a on a.channel=s.channel and a.provider_account_id=s.account_ref and a.provider_recipient_id=s.recipient_ref order by s.expires_at desc limit 200)x),
 'faqs',(select coalesce(jsonb_agg(to_jsonb(x)),'[]'::jsonb) from (select id,department_id,title,answer from public.mary_knowledge where audience='external_review' and status='published' and char_length(trim(answer)) between 1 and 1000 order by title limit 200)x),
 'policies',(select coalesce(jsonb_agg(to_jsonb(x)),'[]'::jsonb) from (select account_id,knowledge_id,enabled,expires_at from proguard_private.mary_auto_faq_policy order by updated_at desc limit 200)x));
end; $$;
revoke all on function proguard_private.admin_meta_setup_read() from public,anon,authenticated,service_role;
grant execute on function proguard_private.admin_meta_setup_read() to authenticated;
create function public.admin_meta_setup_read() returns jsonb language sql stable security invoker set search_path='' as $$ select proguard_private.admin_meta_setup_read(); $$;
revoke all on function public.admin_meta_setup_read() from public,anon,authenticated,service_role;
grant execute on function public.admin_meta_setup_read() to authenticated;
