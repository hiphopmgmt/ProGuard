
create table proguard_private.crm_profiles(
 id uuid primary key references public.customers(id),department_id uuid not null references public.departments(id),
 entity_type text not null default 'person' check(entity_type in ('person','company')),
 lifecycle text not null default 'unclassified' check(lifecycle in ('unclassified','lead','qualified','customer','recurring','inactive')),
 source text not null default 'unknown' check(source in ('unknown','whatsapp','instagram','website','referral','walk_in','partner','event','other')),
 company_name text check(char_length(company_name)<=160),city text check(char_length(city)<=100),region text check(char_length(region)<=80),
 country text check(char_length(country)<=80),preferred_channel text not null default 'unknown' check(preferred_channel in ('unknown','whatsapp','instagram','email','phone','in_person')),
 interests text[] not null default '{}' check(cardinality(interests)<=10 and interests <@ array['marina','garagem','zeladoria','aluguel','venda','restaurante','pousada','eventos','habilitacao']::text[]),
 tags text[] not null default '{}' check(cardinality(tags)<=12),next_followup date,version integer not null default 1 check(version>0),
 created_by uuid not null,request_key uuid not null,created_at timestamptz not null default now(),updated_at timestamptz not null default now(),unique(created_by,request_key)
);
create table proguard_private.crm_activities(
 id uuid primary key default gen_random_uuid(),customer_id uuid not null references public.customers(id),department_id uuid not null references public.departments(id),
 kind text not null check(kind in ('contact','visit')),channel text not null check(channel in ('whatsapp','instagram','email','phone','in_person','other')),
 occurred_at timestamptz not null,note text not null check(char_length(trim(note)) between 2 and 500),created_by uuid not null,request_key uuid not null,created_at timestamptz not null default now(),
 unique(created_by,request_key),check(kind<>'visit' or channel='in_person')
);
alter table proguard_private.crm_profiles enable row level security;
alter table proguard_private.crm_activities enable row level security;
revoke all on proguard_private.crm_profiles,proguard_private.crm_activities from public,anon,authenticated;
create index crm_profiles_dept_idx on proguard_private.crm_profiles(department_id);
create index crm_activities_customer_idx on proguard_private.crm_activities(customer_id,kind,occurred_at desc);
create trigger crm_profile_audit after insert or update on proguard_private.crm_profiles for each row execute function proguard_private.erp_record_audit();
create trigger crm_activity_audit after insert on proguard_private.crm_activities for each row execute function proguard_private.erp_record_audit();
create function proguard_private.save_crm_profile(p_customer uuid,p_dept uuid,p_version integer,p_key uuid,p_data jsonb) returns uuid language plpgsql security definer set search_path='' as $$
declare a uuid:=auth.uid();c public.customers%rowtype;pr proguard_private.crm_profiles%rowtype;cid uuid;tags text[];interests text[];nm text;em text;ph text;
begin
 if a is null or p_key is null or p_data is null or jsonb_typeof(p_data)<>'object' then raise exception 'Invalid request' using errcode='22023';end if;
 nm:=trim(p_data->>'name');em:=nullif(trim(p_data->>'email'),'');ph:=nullif(trim(p_data->>'phone'),'');
 if nm is null or char_length(nm) not between 2 and 150 or coalesce(char_length(em),0)>254 or coalesce(char_length(ph),0)>30 then raise exception 'Invalid contact' using errcode='22023';end if;
 select coalesce(array_agg(distinct trim(x)),'{}') into tags from jsonb_array_elements_text(coalesce(p_data->'tags','[]')) x where trim(x)<>'';
 if cardinality(tags)>12 or exists(select 1 from unnest(tags)x where char_length(x)>40) then raise exception 'Invalid tags' using errcode='22023';end if;
 select coalesce(array_agg(distinct x),'{}') into interests from jsonb_array_elements_text(coalesce(p_data->'interests','[]')) x;
 if p_customer is null then
  if not public.can_access_crm(p_dept) then raise exception 'Access denied' using errcode='42501';end if;
  perform pg_advisory_xact_lock(hashtextextended(a::text||p_key::text,0));
  select * into pr from proguard_private.crm_profiles where created_by=a and request_key=p_key;
  if found then
   if pr.department_id<>p_dept then raise exception 'Request conflict' using errcode='23505';end if;
   select * into c from public.customers where id=pr.id and archived_at is null;
   if not found or c.name<>nm or c.email is distinct from em or c.phone is distinct from ph then raise exception 'Request conflict' using errcode='23505';end if;
   return pr.id;
  end if;
  insert into public.customers(name,email,phone,department_id) values(nm,em,ph,p_dept) returning id into cid;
 else
  select * into c from public.customers where id=p_customer and archived_at is null for update;
  if not found or c.department_id<>p_dept or not public.can_access_crm(c.department_id) then raise exception 'Access denied' using errcode='42501';end if;
  select * into pr from proguard_private.crm_profiles where id=c.id for update;
  if coalesce(pr.version,0) is distinct from p_version then raise exception 'Version conflict' using errcode='23514';end if;
  update public.customers set name=nm,email=em,phone=ph where id=c.id;cid:=c.id;
 end if;
 insert into proguard_private.crm_profiles(id,department_id,entity_type,lifecycle,source,company_name,city,region,country,preferred_channel,interests,tags,next_followup,created_by,request_key)
 values(cid,p_dept,coalesce(p_data->>'entity_type','person'),coalesce(p_data->>'lifecycle','unclassified'),coalesce(p_data->>'source','unknown'),nullif(trim(p_data->>'company_name'),''),nullif(trim(p_data->>'city'),''),nullif(trim(p_data->>'region'),''),nullif(trim(p_data->>'country'),''),coalesce(p_data->>'preferred_channel','unknown'),interests,tags,nullif(p_data->>'next_followup','')::date,a,p_key)
 on conflict(id) do update set entity_type=excluded.entity_type,lifecycle=excluded.lifecycle,source=excluded.source,company_name=excluded.company_name,city=excluded.city,region=excluded.region,country=excluded.country,preferred_channel=excluded.preferred_channel,interests=excluded.interests,tags=excluded.tags,next_followup=excluded.next_followup,version=proguard_private.crm_profiles.version+1,updated_at=now();
 return cid;
end; $$;
create function proguard_private.log_crm_activity(p_customer uuid,p_kind text,p_channel text,p_at timestamptz,p_note text,p_key uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare d uuid:=proguard_private.mary_memory_customer(p_customer);a uuid:=auth.uid();v proguard_private.crm_activities%rowtype;
begin
 if p_at is null or p_at>now() or p_at<'1900-01-01'::timestamptz or p_key is null or p_note is null then raise exception 'Invalid activity' using errcode='22023';end if;
 insert into proguard_private.crm_activities(customer_id,department_id,kind,channel,occurred_at,note,created_by,request_key) values(p_customer,d,p_kind,p_channel,p_at,trim(p_note),a,p_key) on conflict(created_by,request_key) do nothing returning * into v;
 if not found then select * into v from proguard_private.crm_activities where created_by=a and request_key=p_key;if v.customer_id<>p_customer or v.kind<>p_kind or v.channel<>p_channel or v.occurred_at<>p_at or v.note<>trim(p_note) then raise exception 'Request conflict' using errcode='23505';end if;end if;return v.id;
end; $$;
create function proguard_private.crm_directory(p_customer uuid default null) returns jsonb language sql stable security definer set search_path='' as $$
 with scoped as (select c.* from public.customers c where c.archived_at is null and auth.uid() is not null and public.can_access_crm(c.department_id) and (p_customer is null or c.id=p_customer) order by c.created_at desc,c.id limit 200)
 select coalesce(jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'email',c.email,'phone',c.phone,'department_id',c.department_id,'created_at',c.created_at,'updated_at',c.updated_at,
 'entity_type',coalesce(p.entity_type,'person'),'lifecycle',coalesce(p.lifecycle,'unclassified'),'source',coalesce(p.source,'unknown'),'company_name',p.company_name,'city',p.city,'region',p.region,'country',p.country,'preferred_channel',coalesce(p.preferred_channel,'unknown'),'interests',coalesce(p.interests,'{}'::text[]),'tags',coalesce(p.tags,'{}'::text[]),'next_followup',p.next_followup,'version',coalesce(p.version,0),
 'last_contact',greatest((select max(a.occurred_at) from proguard_private.crm_activities a where a.customer_id=c.id and a.department_id=c.department_id and a.kind='contact'),(select max(i.received_at) from proguard_private.mary_customer_links l join proguard_private.mary_threads t on t.id=l.thread_id join proguard_private.mary_inbound_drafts m on m.thread_id=t.id join proguard_private.channel_inbox i on i.id=m.inbox_id where l.customer_id=c.id and l.state='verified' and l.expires_at>now() and t.department_id=c.department_id and i.department_id=c.department_id and i.received_at>=l.verified_at)),
 'last_visit',greatest((select max(a.occurred_at) from proguard_private.crm_activities a where a.customer_id=c.id and a.department_id=c.department_id and a.kind='visit'),(select max(e.occurred_at) from proguard_private.bookings b join proguard_private.booking_events e on e.booking_id=b.id where b.customer_id=c.id and b.department_id=c.department_id and e.next_status='CHECKED_IN')),
 'last_purchase',case when public.can_access_finance(c.department_id) then (select max(m.settlement_date) from proguard_private.bookings b join proguard_private.booking_payment_terms t on t.booking_id=b.id join public.finance_obligations o on o.draft_id=t.draft_id and o.department_id=c.department_id and o.direction='receivable' join public.finance_cash_movements m on m.obligation_id=o.id and m.department_id=c.department_id and m.direction='receivable' where b.customer_id=c.id and b.department_id=c.department_id) else null end,
 'finance_visible',public.can_access_finance(c.department_id),'completed_count',(select count(*) from proguard_private.bookings b where b.customer_id=c.id and b.department_id=c.department_id and b.status='COMPLETED'),
 'next_booking',(select min(b.service_start) from proguard_private.bookings b where b.customer_id=c.id and b.department_id=c.department_id and b.status='CONFIRMED' and b.service_start>=now()),
 'activities',case when p_customer is not null then coalesce((select jsonb_agg(to_jsonb(z) order by z.occurred_at desc) from (select a.id,a.kind,a.channel,a.occurred_at,a.note from proguard_private.crm_activities a where a.customer_id=c.id and a.department_id=c.department_id order by a.occurred_at desc limit 30)z),'[]'::jsonb) else '[]'::jsonb end
 ) order by c.created_at desc,c.id),'[]'::jsonb) from scoped c left join proguard_private.crm_profiles p on p.id=c.id and p.department_id=c.department_id;
$$;
revoke all on function proguard_private.save_crm_profile(uuid,uuid,integer,uuid,jsonb) from public,anon,authenticated;grant execute on function proguard_private.save_crm_profile(uuid,uuid,integer,uuid,jsonb) to authenticated;create function public.save_crm_profile(p_customer uuid,p_dept uuid,p_version integer,p_key uuid,p_data jsonb) returns uuid language sql security invoker set search_path='' as $$ select proguard_private.save_crm_profile(p_customer,p_dept,p_version,p_key,p_data); $$;revoke all on function public.save_crm_profile(uuid,uuid,integer,uuid,jsonb) from public,anon,authenticated;grant execute on function public.save_crm_profile(uuid,uuid,integer,uuid,jsonb) to authenticated;
revoke all on function proguard_private.log_crm_activity(uuid,text,text,timestamptz,text,uuid) from public,anon,authenticated;grant execute on function proguard_private.log_crm_activity(uuid,text,text,timestamptz,text,uuid) to authenticated;create function public.log_crm_activity(p_customer uuid,p_kind text,p_channel text,p_at timestamptz,p_note text,p_key uuid) returns uuid language sql security invoker set search_path='' as $$ select proguard_private.log_crm_activity(p_customer,p_kind,p_channel,p_at,p_note,p_key); $$;revoke all on function public.log_crm_activity(uuid,text,text,timestamptz,text,uuid) from public,anon,authenticated;grant execute on function public.log_crm_activity(uuid,text,text,timestamptz,text,uuid) to authenticated;
revoke all on function proguard_private.crm_directory(uuid) from public,anon,authenticated;grant execute on function proguard_private.crm_directory(uuid) to authenticated;create function public.crm_directory(p_customer uuid default null) returns jsonb language sql security invoker set search_path='' as $$ select proguard_private.crm_directory(p_customer); $$;revoke all on function public.crm_directory(uuid) from public,anon,authenticated;grant execute on function public.crm_directory(uuid) to authenticated;