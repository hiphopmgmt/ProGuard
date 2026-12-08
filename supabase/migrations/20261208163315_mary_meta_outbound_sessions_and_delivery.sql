
alter table proguard_private.meta_channel_accounts add column outbound_enabled boolean not null default false;
alter table proguard_private.channel_inbox add column provider_event_at timestamptz;
create index channel_inbox_session_idx on proguard_private.channel_inbox(channel,provider_account_id,provider_recipient_id,sender_ref,provider_event_at desc);
create table proguard_private.meta_contact_blocks(
 channel text not null,account_ref text not null,recipient_ref text not null,sender_ref text not null,
 blocked_at timestamptz not null default clock_timestamp(),
 primary key(channel,account_ref,recipient_ref,sender_ref)
);
create table proguard_private.meta_send_assets(
 id uuid primary key default gen_random_uuid(),channel text not null check(channel='whatsapp'),
 account_ref text not null,recipient_ref text not null,
 kind text not null check(kind in ('template','image','audio','document','video')),
 provider_ref text not null check(char_length(provider_ref) between 1 and 128),
 language text, label text not null check(char_length(label) between 1 and 160),
 evidence_ref text not null check(char_length(evidence_ref) between 3 and 400),
 active boolean not null default false,expires_at timestamptz not null,
 check((kind='template')=(language is not null)),
 unique(channel,account_ref,recipient_ref,kind,provider_ref,language),
 foreign key(channel,account_ref,recipient_ref) references proguard_private.meta_channel_accounts(channel,provider_account_id,provider_recipient_id)
);
create table proguard_private.meta_outbound(
 id uuid primary key default gen_random_uuid(),thread_id uuid not null references proguard_private.mary_threads(id),
 inbox_id uuid references proguard_private.channel_inbox(id),department_id uuid not null references public.departments(id),
 channel text not null,account_ref text not null,recipient_ref text not null,sender_ref text not null,
 kind text not null check(kind in ('text','template','image','audio','document','video')),
 body text check(char_length(body) between 1 and 1000),asset_id uuid references proguard_private.meta_send_assets(id),
 asset_snapshot jsonb,
 status text not null default 'pending' check(status in ('pending','queued','sending','accepted','failed','uncertain','cancelled')),
 provider_status text check(provider_status in ('sent','delivered','read','failed')),
 provider_id text check(char_length(provider_id) between 1 and 255),
 request_key uuid not null,created_by uuid not null,approved_by uuid,created_at timestamptz not null default clock_timestamp(),approved_at timestamptz,
 expires_at timestamptz not null default(clock_timestamp()+interval '30 minutes'),
 attempts integer not null default 0 check(attempts between 0 and 3),next_at timestamptz not null default clock_timestamp(),
 lease uuid,lease_until timestamptz,error_code text check(char_length(error_code)<=80),
 unique(created_by,request_key),unique(channel,account_ref,recipient_ref,provider_id),
 check((kind='text')=(body is not null)),check((kind<>'text')=(asset_id is not null and asset_snapshot is not null))
);
create unique index meta_one_reply on proguard_private.meta_outbound(inbox_id) where inbox_id is not null and status not in ('failed','cancelled');
create index meta_outbound_queue on proguard_private.meta_outbound(channel,account_ref,recipient_ref,status,next_at);
create table proguard_private.meta_delivery_events(
 channel text not null,account_ref text not null,recipient_ref text not null,provider_id text not null,
 sender_ref text not null,status text not null check(status in ('sent','delivered','read','failed')),
 provider_at timestamptz not null,received_at timestamptz not null default clock_timestamp(),
 primary key(channel,account_ref,recipient_ref,provider_id,sender_ref,status,provider_at)
);
create table proguard_private.meta_send_audit(
 id uuid primary key default gen_random_uuid(),outbound_id uuid not null references proguard_private.meta_outbound(id),
 operation text not null,actor_id uuid,created_at timestamptz not null default clock_timestamp()
);
alter table proguard_private.meta_contact_blocks enable row level security; revoke all on proguard_private.meta_contact_blocks from public,anon,authenticated,service_role;
alter table proguard_private.meta_send_assets enable row level security; revoke all on proguard_private.meta_send_assets from public,anon,authenticated,service_role;
alter table proguard_private.meta_outbound enable row level security; revoke all on proguard_private.meta_outbound from public,anon,authenticated,service_role;
alter table proguard_private.meta_delivery_events enable row level security; revoke all on proguard_private.meta_delivery_events from public,anon,authenticated,service_role;
alter table proguard_private.meta_send_audit enable row level security; revoke all on proguard_private.meta_send_audit from public,anon,authenticated,service_role;
create function proguard_private.meta_session(p_thread uuid) returns timestamptz language sql stable security invoker set search_path='' as $$
 select max(i.provider_event_at)+interval '24 hours' from proguard_private.mary_threads t join proguard_private.channel_inbox i on i.channel=t.channel and i.provider_account_id=t.account_ref and i.provider_recipient_id=t.recipient_ref and i.sender_ref=t.sender_ref and i.department_id=t.department_id where t.id=p_thread and i.provider_event_at<=now() and i.message_kind in ('text','image','audio','video','document','interactive');
$$;
revoke all on function proguard_private.meta_session(uuid) from public,anon,authenticated,service_role;
create function proguard_private.meta_allowed(p_thread uuid,p_kind text,p_asset uuid) returns boolean language sql stable security invoker set search_path='' as $$
 select exists(select 1 from proguard_private.mary_threads t join proguard_private.meta_channel_accounts a on a.channel=t.channel and a.provider_account_id=t.account_ref and a.provider_recipient_id=t.recipient_ref and a.department_id=t.department_id and a.active
 where t.id=p_thread and not exists(select 1 from proguard_private.meta_contact_blocks b where (b.channel,b.account_ref,b.recipient_ref,b.sender_ref)=(t.channel,t.account_ref,t.recipient_ref,t.sender_ref))
 and (p_kind='text' or exists(select 1 from proguard_private.meta_send_assets s where s.id=p_asset and s.channel=t.channel and s.account_ref=t.account_ref and s.recipient_ref=t.recipient_ref and s.kind=p_kind and s.active and s.expires_at>now()))
 and ((p_kind<>'template' and proguard_private.meta_session(t.id)>now()+interval '60 seconds') or
 (p_kind='template' and t.channel='whatsapp' and exists(select 1 from proguard_private.mary_customer_links l join public.customers c on c.id=l.customer_id and c.archived_at is null and c.department_id=t.department_id join proguard_private.mary_customer_consents k on k.customer_id=c.id and k.channel=t.channel and k.purpose='service_updates' and k.status='granted' and k.expires_at>now() where l.thread_id=t.id and l.state='verified' and l.expires_at>now() and not exists(select 1 from proguard_private.mary_privacy_requests r where r.customer_id=c.id and r.kind in ('deletion','anonymization','restriction')))))
 );
$$;
revoke all on function proguard_private.meta_allowed(uuid,text,uuid) from public,anon,authenticated,service_role;
create function proguard_private.meta_apply_delivery(p_out uuid) returns void language plpgsql security invoker set search_path='' as $$
begin
 update proguard_private.meta_outbound o set provider_status=(select e.status from proguard_private.meta_delivery_events e where (e.channel,e.account_ref,e.recipient_ref,e.provider_id,e.sender_ref)=(o.channel,o.account_ref,o.recipient_ref,o.provider_id,o.sender_ref) order by case e.status when 'read' then 4 when 'delivered' then 3 when 'failed' then 2 else 1 end desc,e.provider_at desc limit 1) where o.id=p_out and o.status='accepted' and exists(select 1 from proguard_private.meta_delivery_events e where (e.channel,e.account_ref,e.recipient_ref,e.provider_id,e.sender_ref)=(o.channel,o.account_ref,o.recipient_ref,o.provider_id,o.sender_ref));
end; $$;
revoke all on function proguard_private.meta_apply_delivery(uuid) from public,anon,authenticated,service_role;
create function proguard_private.receive_meta_communication(p_channel text,p_account text,p_recipient text,p_hash text,p_events jsonb,p_receipts jsonb) returns integer language plpgsql security definer set search_path='' as $$ 
declare n integer;e jsonb;dt timestamptz;o uuid;
begin
 if (select auth.jwt()->>'role') is distinct from 'service_role' then raise exception 'Service required' using errcode='42501';end if;
 if jsonb_typeof(p_receipts) is distinct from 'array' or jsonb_array_length(p_receipts)>1000 then raise exception 'Invalid receipts' using errcode='22023';end if;
 n:=proguard_private.receive_meta_events(p_channel,p_account,p_recipient,p_hash,p_events);
 for e in select value from jsonb_array_elements(p_events) loop
 if e->>'provider_at' is not null then
 dt:=(e->>'provider_at')::timestamptz;
 if dt<=clock_timestamp() and dt>'2000-01-01'::timestamptz then
 update proguard_private.channel_inbox set provider_event_at=dt where channel=p_channel and provider_account_id=p_account and provider_recipient_id=p_recipient and provider_event_id=e->>'event_id' and sender_ref=e->>'sender_ref' and provider_event_at is null;
 end if;end if;
 if e->>'kind'='text' and lower(trim(coalesce(e->>'text',''))) in ('stop','pare','parar','sair','cancelar mensagens','descadastrar','unsubscribe','nao me envie mensagens','não me envie mensagens') then
 insert into proguard_private.meta_contact_blocks(channel,account_ref,recipient_ref,sender_ref) values(p_channel,p_account,p_recipient,e->>'sender_ref') on conflict do nothing;end if;
 end loop;
 for e in select value from jsonb_array_elements(p_receipts) loop
 if e->>'provider_id' is null or char_length(e->>'provider_id') not between 1 and 255 or e->>'sender_ref' is null or char_length(e->>'sender_ref') not between 1 and 128 or e->>'status' not in ('sent','delivered','read','failed') or e->>'provider_at' is null then raise exception 'Invalid receipt' using errcode='22023';end if;
 dt:=(e->>'provider_at')::timestamptz;
 if dt<=clock_timestamp() and dt>'2000-01-01'::timestamptz then
 insert into proguard_private.meta_delivery_events(channel,account_ref,recipient_ref,provider_id,sender_ref,status,provider_at) values(p_channel,p_account,p_recipient,e->>'provider_id',e->>'sender_ref',e->>'status',dt) on conflict do nothing;
 for o in select id from proguard_private.meta_outbound where channel=p_channel and account_ref=p_account and recipient_ref=p_recipient and provider_id=e->>'provider_id' and sender_ref=e->>'sender_ref' loop perform proguard_private.meta_apply_delivery(o);end loop;
 end if;
 end loop;
 return n;
end; $$;
revoke all on function proguard_private.receive_meta_communication(text,text,text,text,jsonb,jsonb) from public,anon,authenticated,service_role;
grant execute on function proguard_private.receive_meta_communication(text,text,text,text,jsonb,jsonb) to service_role;
create function public.receive_meta_communication(p_channel text,p_account text,p_recipient text,p_hash text,p_events jsonb,p_receipts jsonb) returns integer language sql security invoker set search_path='' as $$ select proguard_private.receive_meta_communication(p_channel,p_account,p_recipient,p_hash,p_events,p_receipts); $$;
revoke all on function public.receive_meta_communication(text,text,text,text,jsonb,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.receive_meta_communication(text,text,text,text,jsonb,jsonb) to service_role;
create function proguard_private.create_meta_outbound(p_thread uuid,p_inbox uuid,p_kind text,p_body text,p_asset uuid,p_key uuid) returns uuid language plpgsql security definer set search_path='' as $$ 
declare t proguard_private.mary_threads%rowtype;a proguard_private.meta_send_assets%rowtype;o proguard_private.meta_outbound%rowtype;i uuid;snap jsonb;
begin
 select * into t from proguard_private.mary_threads where id=p_thread for update;
 if auth.uid() is null or not found or not public.can_access_crm(t.department_id) or (t.state='human_owned' and t.owner_id<>auth.uid() and not public.can_review_mary(t.department_id,'answer_review')) then raise exception 'Thread access denied' using errcode='42501';end if;
 if p_key is null or p_kind is null or p_kind not in ('text','template','image','audio','document','video') or (p_kind='text' and (p_body is null or char_length(trim(p_body)) not between 1 and 1000 or p_asset is not null)) or (p_kind<>'text' and (p_body is not null or p_asset is null)) then raise exception 'Invalid outbound' using errcode='22023';end if;
 if p_inbox is not null and not exists(select 1 from proguard_private.mary_inbound_drafts d where d.inbox_id=p_inbox and d.thread_id=t.id) then raise exception 'Inbox mismatch' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text||':'||p_key::text,0));
 select * into o from proguard_private.meta_outbound where created_by=auth.uid() and request_key=p_key;
 if found then if (o.thread_id,o.inbox_id,o.kind,o.body,o.asset_id) is distinct from (p_thread,p_inbox,p_kind,trim(p_body),p_asset) then raise exception 'Request conflict' using errcode='23505';end if;return o.id;end if;
 if not proguard_private.meta_allowed(t.id,p_kind,p_asset) then raise exception 'Session, consent or asset unavailable' using errcode='23514';end if;
 if p_asset is not null then select * into a from proguard_private.meta_send_assets where id=p_asset;snap:=jsonb_build_object('provider_ref',a.provider_ref,'language',a.language,'kind',a.kind,'label',a.label);end if;
 insert into proguard_private.meta_outbound(thread_id,inbox_id,department_id,channel,account_ref,recipient_ref,sender_ref,kind,body,asset_id,asset_snapshot,created_by,request_key)
 values(t.id,p_inbox,t.department_id,t.channel,t.account_ref,t.recipient_ref,t.sender_ref,p_kind,trim(p_body),p_asset,snap,auth.uid(),p_key) returning id into i;
 insert into proguard_private.meta_send_audit(outbound_id,operation,actor_id) values(i,'proposed',auth.uid());return i;
end; $$;
revoke all on function proguard_private.create_meta_outbound(uuid,uuid,text,text,uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function proguard_private.create_meta_outbound(uuid,uuid,text,text,uuid,uuid) to authenticated;
create function public.create_meta_outbound(p_thread uuid,p_inbox uuid,p_kind text,p_body text,p_asset uuid,p_key uuid) returns uuid language sql security invoker set search_path='' as $$ select proguard_private.create_meta_outbound(p_thread,p_inbox,p_kind,p_body,p_asset,p_key); $$;
revoke all on function public.create_meta_outbound(uuid,uuid,text,text,uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.create_meta_outbound(uuid,uuid,text,text,uuid,uuid) to authenticated;
create function proguard_private.review_meta_outbound(p_id uuid,p_decision text) returns boolean language plpgsql security definer set search_path='' as $$ 
declare o proguard_private.meta_outbound%rowtype;
begin
 select * into o from proguard_private.meta_outbound where id=p_id for update;
 if auth.uid() is null or not found or not public.can_review_mary(o.department_id,'answer_review') or o.created_by=auth.uid() then raise exception 'Independent review required' using errcode='42501';end if;
 if p_decision is null or p_decision not in ('approve','cancel') then raise exception 'Invalid decision' using errcode='22023';end if;
 if p_decision='cancel' and o.status in ('pending','queued') then update proguard_private.meta_outbound set status='cancelled' where id=o.id;
 elsif p_decision='approve' and o.status='pending' and o.expires_at>clock_timestamp() and proguard_private.meta_allowed(o.thread_id,o.kind,o.asset_id) then
 update proguard_private.meta_outbound set status='queued',approved_by=auth.uid(),approved_at=clock_timestamp() where id=o.id;
 else return false;end if;
 insert into proguard_private.meta_send_audit(outbound_id,operation,actor_id) values(o.id,p_decision,auth.uid());return true;
end; $$;
revoke all on function proguard_private.review_meta_outbound(uuid,text) from public,anon,authenticated,service_role;
grant execute on function proguard_private.review_meta_outbound(uuid,text) to authenticated;
create function public.review_meta_outbound(p_id uuid,p_decision text) returns boolean language sql security invoker set search_path='' as $$ select proguard_private.review_meta_outbound(p_id,p_decision); $$;
revoke all on function public.review_meta_outbound(uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.review_meta_outbound(uuid,text) to authenticated;
create function proguard_private.claim_meta_outbound(p_channel text,p_account text,p_recipient text) returns jsonb language plpgsql security definer set search_path='' as $$ 
declare o proguard_private.meta_outbound%rowtype;t proguard_private.mary_threads%rowtype;l uuid;
begin
 if (select auth.jwt()->>'role') is distinct from 'service_role' then raise exception 'Service required' using errcode='42501';end if;
 if not exists(select 1 from proguard_private.meta_channel_accounts a where a.channel=p_channel and a.provider_account_id=p_account and a.provider_recipient_id=p_recipient and a.active and a.outbound_enabled) then return null;end if;
 update proguard_private.meta_outbound set status='uncertain',error_code='lease_expired',lease=null,lease_until=null where channel=p_channel and account_ref=p_account and recipient_ref=p_recipient and status='sending' and lease_until<=clock_timestamp();
 for o in select * from proguard_private.meta_outbound where channel=p_channel and account_ref=p_account and recipient_ref=p_recipient and status='queued' and next_at<=clock_timestamp() order by next_at,id limit 20 for update skip locked loop
 select * into t from proguard_private.mary_threads where id=o.thread_id;
 if o.expires_at<=clock_timestamp() or o.attempts>=3 or not proguard_private.meta_allowed(o.thread_id,o.kind,o.asset_id) or not exists(select 1 from public.memberships m where m.user_id=o.approved_by and m.active and (m.role='admin' or (m.role='manager' and m.department_id=o.department_id))) or not exists(select 1 from public.memberships m where m.user_id=o.created_by and m.active and (m.role='admin' or (m.role in ('manager','operator') and m.department_id=o.department_id))) or (t.state='human_owned' and t.owner_id is distinct from o.created_by) or (o.asset_id is not null and not exists(select 1 from proguard_private.meta_send_assets s where s.id=o.asset_id and jsonb_build_object('provider_ref',s.provider_ref,'language',s.language,'kind',s.kind,'label',s.label)=o.asset_snapshot)) then
 update proguard_private.meta_outbound set status='cancelled',error_code='eligibility_changed' where id=o.id;
 insert into proguard_private.meta_send_audit(outbound_id,operation) values(o.id,'eligibility_changed');continue;end if;
 l:=gen_random_uuid();
 update proguard_private.meta_outbound set status='sending',attempts=attempts+1,lease=l,lease_until=clock_timestamp()+interval '2 minutes' where id=o.id;
 insert into proguard_private.meta_send_audit(outbound_id,operation) values(o.id,'claimed');
 return jsonb_build_object('id',o.id,'lease',l,'channel',o.channel,'account',o.account_ref,'recipient',o.recipient_ref,'to',o.sender_ref,'kind',o.kind,'text',o.body,'asset',o.asset_snapshot,'attempt',o.attempts+1);
 end loop;return null;
end; $$;
revoke all on function proguard_private.claim_meta_outbound(text,text,text) from public,anon,authenticated,service_role;
grant execute on function proguard_private.claim_meta_outbound(text,text,text) to service_role;
create function public.claim_meta_outbound(p_channel text,p_account text,p_recipient text) returns jsonb language sql security invoker set search_path='' as $$ select proguard_private.claim_meta_outbound(p_channel,p_account,p_recipient); $$;
revoke all on function public.claim_meta_outbound(text,text,text) from public,anon,authenticated,service_role;
grant execute on function public.claim_meta_outbound(text,text,text) to service_role;
create function proguard_private.finish_meta_outbound(p_id uuid,p_lease uuid,p_outcome text,p_provider text,p_code text) returns boolean language plpgsql security definer set search_path='' as $$ 
declare o proguard_private.meta_outbound%rowtype;next_status text;
begin
 if (select auth.jwt()->>'role') is distinct from 'service_role' then raise exception 'Service required' using errcode='42501';end if;
 select * into o from proguard_private.meta_outbound where id=p_id for update;
 if not found or o.status<>'sending' or o.lease is distinct from p_lease or p_lease is null then return false;end if;
 if p_outcome is null or p_outcome not in ('accepted','failed','uncertain','rate_limited') or (p_outcome='accepted' and (p_provider is null or char_length(p_provider) not between 1 and 255)) or (p_outcome<>'accepted' and p_provider is not null) or (p_code is not null and p_code !~ '^[a-zA-Z0-9_:-]{1,80}$') then raise exception 'Invalid outcome' using errcode='22023';end if;
 next_status:=case when p_outcome='rate_limited' and o.attempts<3 then 'queued' when p_outcome='rate_limited' then 'failed' else p_outcome end;
 update proguard_private.meta_outbound set status=next_status,provider_id=p_provider,error_code=p_code,lease=null,lease_until=null,next_at=clock_timestamp()+make_interval(secs=>60*o.attempts) where id=o.id;
 insert into proguard_private.meta_send_audit(outbound_id,operation) values(o.id,p_outcome);
 if next_status='accepted' then perform proguard_private.meta_apply_delivery(o.id);end if;return true;
end; $$;
revoke all on function proguard_private.finish_meta_outbound(uuid,uuid,text,text,text) from public,anon,authenticated,service_role;
grant execute on function proguard_private.finish_meta_outbound(uuid,uuid,text,text,text) to service_role;
create function public.finish_meta_outbound(p_id uuid,p_lease uuid,p_outcome text,p_provider text,p_code text) returns boolean language sql security invoker set search_path='' as $$ select proguard_private.finish_meta_outbound(p_id,p_lease,p_outcome,p_provider,p_code); $$;
revoke all on function public.finish_meta_outbound(uuid,uuid,text,text,text) from public,anon,authenticated,service_role;
grant execute on function public.finish_meta_outbound(uuid,uuid,text,text,text) to service_role;
create function proguard_private.staff_meta_outbound(p_thread uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$ 
declare t proguard_private.mary_threads%rowtype;
begin
 select * into t from proguard_private.mary_threads where id=p_thread;
 if auth.uid() is null or not found or not public.can_access_crm(t.department_id) then raise exception 'Access denied' using errcode='42501';end if;
 return jsonb_build_object('channel',t.channel,'window_until',proguard_private.meta_session(t.id),'blocked',exists(select 1 from proguard_private.meta_contact_blocks b where (b.channel,b.account_ref,b.recipient_ref,b.sender_ref)=(t.channel,t.account_ref,t.recipient_ref,t.sender_ref)),'outbound_enabled',coalesce((select a.outbound_enabled and a.active from proguard_private.meta_channel_accounts a where a.channel=t.channel and a.provider_account_id=t.account_ref and a.provider_recipient_id=t.recipient_ref),false),'can_review',public.can_review_mary(t.department_id,'answer_review'),'can_text',proguard_private.meta_allowed(t.id,'text',null),'assets',coalesce((select jsonb_agg(jsonb_build_object('id',a.id,'label',a.label,'kind',a.kind)) from proguard_private.meta_send_assets a where a.channel=t.channel and a.account_ref=t.account_ref and a.recipient_ref=t.recipient_ref and proguard_private.meta_allowed(t.id,a.kind,a.id)),'[]'::jsonb),'messages',coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select o.id,o.kind,o.body,o.asset_snapshot->>'label' asset_label,o.status,o.provider_status,o.attempts,o.created_at,o.expires_at,o.created_by=auth.uid() own_request from proguard_private.meta_outbound o where o.thread_id=t.id order by o.created_at desc limit 50)x),'[]'::jsonb));
end; $$;
revoke all on function proguard_private.staff_meta_outbound(uuid) from public,anon,authenticated,service_role;
grant execute on function proguard_private.staff_meta_outbound(uuid) to authenticated;
create function public.staff_meta_outbound(p_thread uuid) returns jsonb language sql stable security invoker set search_path='' as $$ select proguard_private.staff_meta_outbound(p_thread); $$;
revoke all on function public.staff_meta_outbound(uuid) from public,anon,authenticated,service_role;
grant execute on function public.staff_meta_outbound(uuid) to authenticated;
