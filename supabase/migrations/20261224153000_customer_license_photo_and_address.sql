-- Profile photo taken from the nautical license, plus the structured client address.
alter table proguard_private.crm_profiles
 add column if not exists address text check(address is null or char_length(trim(address)) between 5 and 300),
 add column if not exists document text check(document is null or document ~ '^[0-9]{11}$' or document ~ '^[0-9]{14}$');

create table if not exists proguard_private.customer_photos(
 customer_id uuid primary key references public.customers(id) on delete cascade,
 mime text not null check(mime in ('image/jpeg','image/png')),
 bytes bytea not null check(octet_length(bytes) between 16 and 350000),
 updated_at timestamptz not null default now()
);
alter table proguard_private.customer_photos enable row level security;
revoke all on proguard_private.customer_photos from public,anon,authenticated;

create or replace function proguard_private.customer_photo_put(p_customer uuid,p_mime text,p_base64 text) returns boolean
language plpgsql security definer set search_path='' as $$
declare v_dept uuid; v_bytes bytea;
begin
 if auth.uid() is null then raise exception 'Access denied' using errcode='42501';end if;
 select department_id into v_dept from public.customers where id=p_customer and archived_at is null;
 if v_dept is null or not public.can_access_crm(v_dept) then raise exception 'Access denied' using errcode='42501';end if;
 if p_mime not in ('image/jpeg','image/png') or p_base64 is null or char_length(p_base64)>470000 then raise exception 'Invalid photo' using errcode='22023';end if;
 begin
  v_bytes:=decode(p_base64,'base64');
 exception when others then raise exception 'Invalid photo' using errcode='22023';
 end;
 if octet_length(v_bytes) not between 16 and 350000 then raise exception 'Invalid photo' using errcode='22023';end if;
 if p_mime='image/jpeg' and substring(v_bytes from 1 for 3)<>'\xffd8ff'::bytea then raise exception 'Invalid photo' using errcode='22023';end if;
 if p_mime='image/png' and substring(v_bytes from 1 for 8)<>'\x89504e470d0a1a0a'::bytea then raise exception 'Invalid photo' using errcode='22023';end if;
 insert into proguard_private.customer_photos(customer_id,mime,bytes) values(p_customer,p_mime,v_bytes)
 on conflict(customer_id) do update set mime=excluded.mime,bytes=excluded.bytes,updated_at=now();
 return true;
end $$;

create or replace function proguard_private.customer_photo_read(p_customer uuid) returns jsonb
language sql stable security definer set search_path='' as $$
 select jsonb_build_object('mime',photo.mime,'base64',encode(photo.bytes,'base64'))
 from proguard_private.customer_photos photo
 join public.customers customer on customer.id=photo.customer_id
 where photo.customer_id=p_customer and customer.archived_at is null and auth.uid() is not null and public.can_access_crm(customer.department_id)
$$;

create or replace function public.customer_photo_put(p_customer uuid,p_mime text,p_base64 text) returns boolean
language sql security invoker set search_path='' as $$ select proguard_private.customer_photo_put(p_customer,p_mime,p_base64) $$;
create or replace function public.customer_photo_read(p_customer uuid) returns jsonb
language sql security invoker set search_path='' as $$ select proguard_private.customer_photo_read(p_customer) $$;

revoke all on function proguard_private.customer_photo_put(uuid,text,text),proguard_private.customer_photo_read(uuid),public.customer_photo_put(uuid,text,text),public.customer_photo_read(uuid) from public,anon;
grant execute on function proguard_private.customer_photo_put(uuid,text,text),proguard_private.customer_photo_read(uuid),public.customer_photo_put(uuid,text,text),public.customer_photo_read(uuid) to authenticated;

create or replace function proguard_private.save_crm_profile(p_customer uuid,p_dept uuid,p_version integer,p_key uuid,p_data jsonb) returns uuid language plpgsql security definer set search_path='' as $$
declare a uuid:=auth.uid();c public.customers%rowtype;pr proguard_private.crm_profiles%rowtype;cid uuid;tags text[];interests text[];nm text;em text;ph text;addr text;doc text;
begin
 if a is null or p_key is null or p_data is null or jsonb_typeof(p_data)<>'object' then raise exception 'Invalid request' using errcode='22023';end if;
 nm:=trim(p_data->>'name');em:=nullif(trim(p_data->>'email'),'');ph:=nullif(trim(p_data->>'phone'),'');
 addr:=nullif(trim(p_data->>'address'),'');doc:=nullif(regexp_replace(coalesce(p_data->>'document',''),'\D','','g'),'');
 if nm is null or char_length(nm) not between 2 and 150 or coalesce(char_length(em),0)>254 or coalesce(char_length(ph),0)>30 then raise exception 'Invalid contact' using errcode='22023';end if;
 if addr is not null and char_length(addr) not between 5 and 300 then raise exception 'Invalid address' using errcode='22023';end if;
 if doc is not null and doc !~ '^[0-9]{11}$' and doc !~ '^[0-9]{14}$' then raise exception 'Invalid document' using errcode='22023';end if;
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
 insert into proguard_private.crm_profiles(id,department_id,entity_type,lifecycle,source,company_name,city,region,country,preferred_channel,interests,tags,next_followup,address,document,created_by,request_key)
 values(cid,p_dept,coalesce(p_data->>'entity_type','person'),coalesce(p_data->>'lifecycle','unclassified'),coalesce(p_data->>'source','unknown'),nullif(trim(p_data->>'company_name'),''),nullif(trim(p_data->>'city'),''),nullif(trim(p_data->>'region'),''),nullif(trim(p_data->>'country'),''),coalesce(p_data->>'preferred_channel','unknown'),interests,tags,nullif(p_data->>'next_followup','')::date,addr,doc,a,p_key)
 on conflict(id) do update set entity_type=excluded.entity_type,lifecycle=excluded.lifecycle,source=excluded.source,company_name=excluded.company_name,city=excluded.city,region=excluded.region,country=excluded.country,preferred_channel=excluded.preferred_channel,interests=excluded.interests,tags=excluded.tags,next_followup=excluded.next_followup,address=excluded.address,document=excluded.document,version=proguard_private.crm_profiles.version+1,updated_at=now();
 return cid;
end; $$;

create or replace function proguard_private.crm_directory(p_customer uuid default null) returns jsonb language sql stable security definer set search_path='' as $$
 with scoped as (select c.* from public.customers c where c.archived_at is null and auth.uid() is not null and public.can_access_crm(c.department_id) and (p_customer is null or c.id=p_customer) order by c.created_at desc,c.id limit 200)
 select coalesce(jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'email',c.email,'phone',c.phone,'department_id',c.department_id,'created_at',c.created_at,'updated_at',c.updated_at,
 'entity_type',coalesce(p.entity_type,'person'),'lifecycle',coalesce(p.lifecycle,'unclassified'),'source',coalesce(p.source,'unknown'),'company_name',p.company_name,'city',p.city,'region',p.region,'country',p.country,'preferred_channel',coalesce(p.preferred_channel,'unknown'),'interests',coalesce(p.interests,'{}'::text[]),'tags',coalesce(p.tags,'{}'::text[]),'next_followup',p.next_followup,'version',coalesce(p.version,0),
 'address',p.address,'document',p.document,'has_photo',exists(select 1 from proguard_private.customer_photos photo where photo.customer_id=c.id),
 'last_contact',greatest((select max(a.occurred_at) from proguard_private.crm_activities a where a.customer_id=c.id and a.department_id=c.department_id and a.kind='contact'),(select max(i.received_at) from proguard_private.mary_customer_links l join proguard_private.mary_threads t on t.id=l.thread_id join proguard_private.mary_inbound_drafts m on m.thread_id=t.id join proguard_private.channel_inbox i on i.id=m.inbox_id where l.customer_id=c.id and l.state='verified' and l.expires_at>now() and t.department_id=c.department_id and i.department_id=c.department_id and i.received_at>=l.verified_at)),
 'last_visit',greatest((select max(a.occurred_at) from proguard_private.crm_activities a where a.customer_id=c.id and a.department_id=c.department_id and a.kind='visit'),(select max(e.occurred_at) from proguard_private.bookings b join proguard_private.booking_events e on e.booking_id=b.id where b.customer_id=c.id and b.department_id=c.department_id and e.next_status='CHECKED_IN')),
 'last_purchase',case when public.can_access_finance(c.department_id) then (select max(m.settlement_date) from proguard_private.bookings b join proguard_private.booking_payment_terms t on t.booking_id=b.id join public.finance_obligations o on o.draft_id=t.draft_id and o.department_id=c.department_id and o.direction='receivable' join public.finance_cash_movements m on m.obligation_id=o.id and m.department_id=c.department_id and m.direction='receivable' where b.customer_id=c.id and b.department_id=c.department_id) else null end,
 'finance_visible',public.can_access_finance(c.department_id),'completed_count',(select count(*) from proguard_private.bookings b where b.customer_id=c.id and b.department_id=c.department_id and b.status='COMPLETED'),
 'next_booking',(select min(b.service_start) from proguard_private.bookings b where b.customer_id=c.id and b.department_id=c.department_id and b.status='CONFIRMED' and b.service_start>=now()),
 'activities',case when p_customer is not null then coalesce((select jsonb_agg(to_jsonb(z) order by z.occurred_at desc) from (select a.id,a.kind,a.channel,a.occurred_at,a.note from proguard_private.crm_activities a where a.customer_id=c.id and a.department_id=c.department_id order by a.occurred_at desc limit 30)z),'[]'::jsonb) else '[]'::jsonb end
 ) order by c.created_at desc,c.id),'[]'::jsonb) from scoped c left join proguard_private.crm_profiles p on p.id=c.id and p.department_id=c.department_id;
$$;
