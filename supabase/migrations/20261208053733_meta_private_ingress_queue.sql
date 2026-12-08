
-- Disabled until real account mapping and explicit channel activation.
create table proguard_private.meta_channel_accounts(
 channel text not null check(channel in ('whatsapp','instagram')),
 provider_account_id text not null check(char_length(provider_account_id) between 1 and 128),
 provider_recipient_id text not null check(char_length(provider_recipient_id) between 1 and 128),
 department_id uuid not null references public.departments(id),
 active boolean not null default false,
 primary key(channel,provider_account_id,provider_recipient_id)
);
alter table proguard_private.meta_channel_accounts enable row level security;
revoke all on proguard_private.meta_channel_accounts from public,anon,authenticated;
alter table proguard_private.channel_inbox
 add column provider_account_id text check(char_length(provider_account_id) between 1 and 128),
 add column provider_recipient_id text check(char_length(provider_recipient_id) between 1 and 128),
 add column department_id uuid references public.departments(id),
 add column sender_ref text check(char_length(sender_ref) between 1 and 128),
 add column message_kind text check(message_kind in ('text','image','audio','video','document','interactive','other')),
 add column message_text text check(char_length(message_text)<=4000),
 add column media_ref text check(char_length(media_ref)<=255),
 add column status text not null default 'queued' check(status in ('queued','review_required','processed','failed'));
create index channel_inbox_queue_idx on proguard_private.channel_inbox(status,received_at);
create index channel_inbox_department_idx on proguard_private.channel_inbox(department_id,received_at);
create function proguard_private.receive_meta_events(p_channel text,p_account text,p_recipient text,p_body_hash text,p_events jsonb) returns integer
language plpgsql security definer set search_path='' as $$
declare d uuid; e jsonb; n integer:=0; inserted integer;
begin
 if (select auth.jwt()->>'role') is distinct from 'service_role' then raise exception 'Ingress access denied' using errcode='42501';end if;
 if p_channel not in ('whatsapp','instagram') or p_body_hash is null or p_body_hash !~ '^[a-f0-9]{64}$' or jsonb_typeof(p_events) is distinct from 'array' or jsonb_array_length(p_events)>1000 then raise exception 'Invalid ingress batch' using errcode='22023';end if;
 select department_id into d from proguard_private.meta_channel_accounts where channel=p_channel and provider_account_id=p_account and provider_recipient_id=p_recipient and active;
 if not found then raise exception 'Channel not configured' using errcode='42501';end if;
 for e in select value from jsonb_array_elements(p_events) loop
  if jsonb_typeof(e) is distinct from 'object' or e->>'event_id' is null or e->>'sender_ref' is null or e->>'kind' is null then raise exception 'Invalid ingress event' using errcode='22023';end if;
  insert into proguard_private.channel_inbox(channel,provider_event_id,body_sha256,provider_account_id,provider_recipient_id,department_id,sender_ref,message_kind,message_text,media_ref)
  values(p_channel,e->>'event_id',p_body_hash,p_account,p_recipient,d,e->>'sender_ref',e->>'kind',e->>'text',e->>'media_ref')
  on conflict(channel,provider_event_id) do nothing;
  get diagnostics inserted=row_count;n:=n+inserted;
 end loop;
 return n;
end; $$;
revoke all on function proguard_private.receive_meta_events(text,text,text,text,jsonb) from public,anon,authenticated,service_role;
grant usage on schema proguard_private to service_role;
grant execute on function proguard_private.receive_meta_events(text,text,text,text,jsonb) to service_role;
create function public.receive_meta_events(p_channel text,p_account text,p_recipient text,p_body_hash text,p_events jsonb) returns integer language sql security invoker set search_path='' as $$
 select proguard_private.receive_meta_events(p_channel,p_account,p_recipient,p_body_hash,p_events);
$$;
revoke all on function public.receive_meta_events(text,text,text,text,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.receive_meta_events(text,text,text,text,jsonb) to service_role;
