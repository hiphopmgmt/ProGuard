begin;
create table proguard_private.mary_media_reviews(
 inbox_id uuid primary key references proguard_private.channel_inbox(id),
 thread_id uuid not null references proguard_private.mary_threads(id),
 customer_id uuid not null references public.customers(id),
 link_id uuid not null references proguard_private.mary_customer_links(id),
 kind text not null check(kind in ('image','document','video','contact','location')),
 details jsonb not null check(octet_length(details::text)<=3000),
 state text not null default 'queued' check(state in ('queued','processing','review','failed')),
 lease uuid, lease_until timestamptz,
 result jsonb, error_code text,
 expires_at timestamptz not null default (clock_timestamp()+interval '24 hours')
);
create index mary_media_thread on proguard_private.mary_media_reviews(thread_id,expires_at);
create index mary_media_customer on proguard_private.mary_media_reviews(customer_id);
create index mary_media_link on proguard_private.mary_media_reviews(link_id);
create index mary_media_expiry on proguard_private.mary_media_reviews(expires_at);
alter table proguard_private.mary_media_reviews enable row level security;
revoke all on proguard_private.mary_media_reviews from public,anon,authenticated,service_role;

create function proguard_private.mary_media_review_allowed(p_thread uuid,p_link uuid,p_customer uuid)
returns boolean language sql stable set search_path='' as $$
 select p_customer=proguard_private.mary_verified_customer(p_thread)
 and exists(select 1 from proguard_private.mary_customer_links l where l.id=p_link
   and l.thread_id=p_thread and l.customer_id=p_customer and l.state='verified' and l.closed_at is null)
 and exists(select 1 from proguard_private.mary_customer_consents c where c.customer_id=p_customer and c.channel='whatsapp'
  and c.purpose='personalization' and c.status='granted' and c.expires_at>now() and c.notice_version='mary-media-review-v1')
$$;
create function proguard_private.receive_mary_review_media(
 p_channel text,p_account text,p_recipient text,p_hash text,p_events jsonb,p_receipts jsonb
) returns integer language plpgsql security definer set search_path='' as $$
declare total integer; e jsonb; d jsonb;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' or p_channel<>'whatsapp' then
  raise exception 'Worker only' using errcode='42501';
 end if;
 total:=proguard_private.receive_meta_communication(p_channel,p_account,p_recipient,p_hash,p_events,p_receipts);
 for e in select value from jsonb_array_elements(p_events) where value?'review' loop
  d:=e->'review';
  if jsonb_typeof(d) is distinct from 'object' or octet_length(d::text)>3000
    or d->>'kind' not in ('image','document','video','contact','location')
    or (d->>'kind' in ('image','video','document') and
      (d->>'kind'<>e->>'kind' or coalesce(e->>'media_ref','')!~'^[0-9]{1,32}$'
       or jsonb_typeof(d->'caption') is distinct from 'string'
       or d-ARRAY['kind','caption']<>'{}'::jsonb))
    or (d->>'kind'='contact' and (coalesce(d->>'ending','')!~'^[0-9]{4}$' or d-ARRAY['kind','ending']<>'{}'::jsonb))
    or (d->>'kind'='location' and (jsonb_typeof(d->'latitude') is distinct from 'number'
       or jsonb_typeof(d->'longitude') is distinct from 'number'
       or abs((d->>'latitude')::numeric)>90 or abs((d->>'longitude')::numeric)>180
       or d-ARRAY['kind','latitude','longitude']<>'{}'::jsonb)) then continue; end if;
  insert into proguard_private.mary_media_reviews(inbox_id,thread_id,customer_id,link_id,kind,details)
  select i.id,t.id,l.customer_id,l.id,d->>'kind',d
  from proguard_private.channel_inbox i
  join proguard_private.mary_threads t on (t.channel,t.account_ref,t.recipient_ref,t.sender_ref,t.department_id)=
   (i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref,i.department_id)
  join proguard_private.mary_customer_links l on l.thread_id=t.id
  where (i.channel,i.provider_account_id,i.provider_recipient_id,i.provider_event_id)=(p_channel,p_account,p_recipient,e->>'event_id')
   and i.provider_event_at between now()-interval '10 minutes' and now()
   and i.provider_event_at>=l.verified_at and i.body_sha256=p_hash
   and exists(select 1 from proguard_private.mary_customer_consents c
    where c.customer_id=l.customer_id and c.channel='whatsapp' and c.purpose='personalization'
     and c.recorded_at<=i.provider_event_at)
   and proguard_private.mary_media_review_allowed(t.id,l.id,l.customer_id)
  on conflict(inbox_id) do nothing;
 end loop;
 return total;
end; $$;
create function public.receive_mary_review_media(p_channel text,p_account text,p_recipient text,p_hash text,p_events jsonb,p_receipts jsonb)
returns integer language sql security invoker set search_path='' as $$
 select proguard_private.receive_mary_review_media(p_channel,p_account,p_recipient,p_hash,p_events,p_receipts)
$$;

create function proguard_private.mary_media_claim(p_account text,p_recipient text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare job proguard_private.mary_media_reviews%rowtype; media_id text; token uuid:=gen_random_uuid();
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Worker only' using errcode='42501';end if;
 delete from proguard_private.mary_media_reviews r where r.inbox_id in (
  select x.inbox_id from proguard_private.mary_media_reviews x where x.expires_at<=now() order by x.expires_at limit 200 for update skip locked);
 select r.* into job from proguard_private.mary_media_reviews r
 join proguard_private.channel_inbox i on i.id=r.inbox_id
 where (i.channel,i.provider_account_id,i.provider_recipient_id)=('whatsapp',p_account,p_recipient)
 and (r.state='queued' or (r.state='processing' and r.lease_until<=now())) and r.expires_at>now()
 and proguard_private.mary_media_review_allowed(r.thread_id,r.link_id,r.customer_id)
 order by i.received_at,r.inbox_id limit 1 for update of r skip locked;
 if not found then return null;end if;
 select i.media_ref into media_id from proguard_private.channel_inbox i where i.id=job.inbox_id;
 update proguard_private.mary_media_reviews set state='processing',lease=token,lease_until=clock_timestamp()+interval '5 minutes' where inbox_id=job.inbox_id;
 return jsonb_build_object('inbox_id',job.inbox_id,'lease',token,'kind',job.kind,'details',job.details,'media_id',media_id,'account',p_account,'recipient',p_recipient);
end; $$;
create function public.mary_media_claim(p_account text,p_recipient text) returns jsonb
language sql security invoker set search_path='' as $$select proguard_private.mary_media_claim(p_account,p_recipient)$$;

create function proguard_private.mary_media_finish(p_inbox uuid,p_lease uuid,p_review jsonb,p_error text) returns boolean
language plpgsql security definer set search_path='' as $$
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Worker only' using errcode='42501';end if;
 if (p_review is null)=(p_error is null)
  or (p_error is not null and p_error not in ('decode','format','duration','document','busy','config','timeout','unavailable'))
  or (p_review is not null and (p_review->'reviewOnly' is distinct from 'true'::jsonb
    or jsonb_typeof(p_review->'summary') is distinct from 'string' or length(p_review->>'summary')>3200
    or jsonb_typeof(p_review->'clarification') is distinct from 'string' or length(p_review->>'clarification')>500
    or p_review-ARRAY['reviewOnly','reason','summary','clarification']<>'{}'::jsonb))
 then raise exception 'Invalid review' using errcode='22023';end if;
 update proguard_private.mary_media_reviews r set state=case when p_error is null then 'review' else 'failed' end,
  lease=null,lease_until=null,details='{}'::jsonb,result=p_review,error_code=p_error
 where r.inbox_id=p_inbox and r.state='processing' and r.lease=p_lease and r.lease_until>now()
 and r.expires_at>now() and proguard_private.mary_media_review_allowed(r.thread_id,r.link_id,r.customer_id);
 return found;
end; $$;
create function public.mary_media_finish(p_inbox uuid,p_lease uuid,p_review jsonb,p_error text) returns boolean
language sql security invoker set search_path='' as $$select proguard_private.mary_media_finish(p_inbox,p_lease,p_review,p_error)$$;

create function proguard_private.mary_media_read(p_thread uuid) returns jsonb
language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(x.result),'[]'::jsonb) from (
  select r.result from proguard_private.mary_media_reviews r join proguard_private.mary_threads t on t.id=r.thread_id
  where t.id=p_thread and public.can_access_crm(t.department_id) and r.state='review' and r.expires_at>now()
  and (proguard_private.mary_media_review_allowed(r.thread_id,r.link_id,r.customer_id)
   or (t.state='human_owned' and t.owner_id=auth.uid() and exists(
     select 1 from proguard_private.mary_customer_links l
     join public.customers c on c.id=l.customer_id and c.department_id=t.department_id and c.archived_at is null
     join proguard_private.mary_customer_consents s on s.customer_id=c.id and s.channel='whatsapp'
      and s.purpose='personalization' and s.status='granted' and s.expires_at>now() and s.notice_version='mary-media-review-v1'
     where l.id=r.link_id and l.thread_id=t.id and l.customer_id=r.customer_id and l.state='verified'
      and l.closed_at is null and l.expires_at>now()
      and not exists(select 1 from proguard_private.mary_privacy_requests pr where pr.customer_id=c.id
       and pr.kind in ('deletion','anonymization','restriction')))))
  order by r.expires_at desc limit 10
 ) x
$$;
create function public.mary_media_read(p_thread uuid) returns jsonb
language sql stable security invoker set search_path='' as $$select proguard_private.mary_media_read(p_thread)$$;
revoke all on function proguard_private.mary_media_review_allowed(uuid,uuid,uuid),
 proguard_private.receive_mary_review_media(text,text,text,text,jsonb,jsonb),public.receive_mary_review_media(text,text,text,text,jsonb,jsonb),
 proguard_private.mary_media_claim(text,text),public.mary_media_claim(text,text),
 proguard_private.mary_media_finish(uuid,uuid,jsonb,text),public.mary_media_finish(uuid,uuid,jsonb,text),
 proguard_private.mary_media_read(uuid),public.mary_media_read(uuid) from public,anon,authenticated,service_role;
grant execute on function proguard_private.receive_mary_review_media(text,text,text,text,jsonb,jsonb),public.receive_mary_review_media(text,text,text,text,jsonb,jsonb),
 proguard_private.mary_media_claim(text,text),public.mary_media_claim(text,text),proguard_private.mary_media_finish(uuid,uuid,jsonb,text),public.mary_media_finish(uuid,uuid,jsonb,text) to service_role;
grant execute on function proguard_private.mary_media_read(uuid),public.mary_media_read(uuid) to authenticated;

create function proguard_private.mary_prune_revoked_media() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 if tg_table_name='mary_customer_links' then
  delete from proguard_private.mary_media_reviews where link_id=old.id;
 else
  delete from proguard_private.mary_media_reviews where customer_id=new.customer_id;
 end if;
 return new;
end; $$;
revoke all on function proguard_private.mary_prune_revoked_media() from public,anon,authenticated,service_role;
create trigger mary_prune_revoked_media_consent after insert or update on proguard_private.mary_customer_consents
 for each row when(new.channel='whatsapp' and new.purpose='personalization'
   and (new.status<>'granted' or new.notice_version<>'mary-media-review-v1'))
 execute function proguard_private.mary_prune_revoked_media();
create trigger mary_prune_revoked_media_privacy after insert on proguard_private.mary_privacy_requests
 for each row when(new.kind in ('deletion','anonymization','restriction'))
 execute function proguard_private.mary_prune_revoked_media();
create trigger mary_prune_revoked_media_link after update on proguard_private.mary_customer_links
 for each row when(old.state='verified' and (new.state<>'verified' or new.customer_id is distinct from old.customer_id
 or new.closed_at is distinct from old.closed_at))
 execute function proguard_private.mary_prune_revoked_media();
commit;
