-- Close the open Sprint 05 items. Notices fail closed unless one reviewed
-- recipient is current. Complementary offers recheck catalog, stock, rate and
-- consent. Management export stays closed and audited.
begin;
set local lock_timeout='3s';

create table proguard_private.mary_subject_bindings(
 id uuid primary key default gen_random_uuid(),
 subject_kind text not null check(subject_kind in ('document','maintenance')),
 subject_id uuid not null,
 customer_id uuid not null references public.customers(id),
 department_id uuid not null references public.departments(id),
 evidence_ref text not null check(char_length(trim(evidence_ref)) between 3 and 160),
 status text not null default 'pending' check(status in ('pending','active','rejected','revoked')),
 requested_by uuid not null,
 request_key uuid not null,
 reviewed_by uuid,
 reviewed_at timestamptz,
 unique(requested_by,request_key),
 check((status='pending' and reviewed_by is null and reviewed_at is null)
   or (status<>'pending' and reviewed_by is not null and reviewed_by<>requested_by and reviewed_at is not null))
);
create unique index mary_subject_one_pending on proguard_private.mary_subject_bindings(subject_kind,subject_id) where status='pending';
create unique index mary_subject_one_active on proguard_private.mary_subject_bindings(subject_kind,subject_id) where status='active';
alter table proguard_private.mary_subject_bindings enable row level security;
revoke all on proguard_private.mary_subject_bindings from public,anon,authenticated,service_role;

create table proguard_private.mary_catalog_addons(
 id uuid primary key default gen_random_uuid(),
 parent_service_id uuid not null references proguard_private.services(id),
 addon_service_id uuid not null references proguard_private.services(id),
 item_id uuid references public.inventory_items(id),
 price_id uuid not null references proguard_private.service_prices(id),
 amount_minor bigint not null check(amount_minor between 1 and 1000000000000),
 status text not null default 'pending' check(status in ('pending','approved','revoked')),
 created_by uuid not null,
 request_key uuid not null,
 reviewed_by uuid,
 reviewed_at timestamptz,
 unique(created_by,request_key),
 check(parent_service_id<>addon_service_id),
 check((status='pending' and reviewed_by is null and reviewed_at is null)
   or (status<>'pending' and reviewed_by is not null and reviewed_by<>created_by and reviewed_at is not null))
);
create unique index mary_addon_one_open on proguard_private.mary_catalog_addons(parent_service_id,addon_service_id) where status in ('pending','approved');
alter table proguard_private.mary_catalog_addons enable row level security;
revoke all on proguard_private.mary_catalog_addons from public,anon,authenticated,service_role;

create table proguard_private.mary_addon_exposures(
 id uuid primary key default gen_random_uuid(),
 addon_id uuid not null references proguard_private.mary_catalog_addons(id),
 quote_id uuid not null references proguard_private.mary_sales_quotes(id),
 actor_id uuid not null,
 request_key uuid not null,
 price_id uuid not null,
 amount_minor bigint not null check(amount_minor between 1 and 1000000000000),
 created_at timestamptz not null default clock_timestamp(),
 unique(actor_id,request_key),
 unique(quote_id,addon_id)
);
alter table proguard_private.mary_addon_exposures enable row level security;
revoke all on proguard_private.mary_addon_exposures from public,anon,authenticated,service_role;

create function proguard_private.mary_notice_thread(p_customer uuid,p_department uuid,p_category text)
returns uuid language plpgsql stable set search_path='' as $$
declare n integer; chosen uuid;
begin
 select count(*), case when count(*)=1 then min(t.id::text)::uuid else null end
   into n, chosen
 from proguard_private.mary_threads t
 join proguard_private.mary_delivery_subscriptions s on s.thread_id=t.id
 where t.department_id=p_department and t.channel='whatsapp'
   and p_category=any(s.categories)
   and proguard_private.mary_verified_customer(t.id)=p_customer
   and proguard_private.mary_dispatch_opted_in(t.id,p_customer,s.revision,p_category);
 if n is distinct from 1 then return null; end if;
 return chosen;
end; $$;
revoke all on function proguard_private.mary_notice_thread(uuid,uuid,text) from public,anon,authenticated,service_role;

create or replace function proguard_private.mary_update_text(p_event uuid,p_thread uuid) returns text
language plpgsql stable set search_path='' as $$
declare e proguard_private.outbox%rowtype; customer uuid:=proguard_private.mary_verified_customer(p_thread);
begin
 if customer is null then return null; end if;
 select * into e from proguard_private.outbox where id=p_event and created_at>now()-interval '24 hours';
 if not found then return null; end if;
 if e.event_type in ('mary.commercial.followup','mary.commercial.reactivation') then
  if e.payload->>'thread_id'=p_thread::text and proguard_private.mary_commercial_eligible(e.aggregate_id,p_thread,(e.payload->>'version')::int,e.event_type) then
   return case when e.event_type='mary.commercial.followup' then 'Oi! Posso ajudar com alguma dúvida sobre a sua solicitação?' else 'Olá! Quer retomar a conversa sobre o seu passeio? Posso ajudar a consultar as opções.' end;
  end if;
 elsif e.event_type in ('nautical.requested','nautical.preparing','nautical.ready','nautical.navigating','nautical.ascent','nautical.returned') then
  if exists(select 1 from proguard_private.nautical_cycles c join proguard_private.nautical_vessels v on v.id=c.vessel_id
    join proguard_private.mary_threads t on t.id=p_thread and t.department_id=v.department_id
    where c.id=e.aggregate_id and v.owner_id=customer and c.version::text=e.payload->>'version' and e.event_type='nautical.'||c.stage) then
   return case e.event_type when 'nautical.requested' then 'Sua solicitação de descida foi registrada.'
    when 'nautical.preparing' then 'A equipe iniciou a preparação da sua embarcação.'
    when 'nautical.ready' then 'Sua embarcação está pronta. Confirme o embarque com a equipe.'
    when 'nautical.navigating' then 'A saída da sua embarcação foi registrada. Bom passeio!'
    when 'nautical.ascent' then 'A equipe registrou o retorno e está preparando o recolhimento.'
    when 'nautical.returned' then 'O recolhimento da sua embarcação foi concluído.' end;
  end if;
 elsif e.event_type='operations.delay' then
  if exists(select 1 from proguard_private.nautical_cycles c join proguard_private.nautical_vessels v on v.id=c.vessel_id
    join proguard_private.mary_threads t on t.id=p_thread and t.department_id=v.department_id
    where c.id=e.aggregate_id and v.owner_id=customer and c.version::text=e.payload->>'version'
     and ((c.stage in ('requested','preparing','ready') and c.planned_departure<clock_timestamp())
       or (c.stage='navigating' and c.planned_return<clock_timestamp()))) then
   return case when exists(select 1 from proguard_private.nautical_cycles c where c.id=e.aggregate_id and c.stage='navigating')
    then 'O retorno previsto da sua embarcação está atrasado. A equipe náutica está acompanhando.'
    else 'A descida prevista da sua embarcação está atrasada. A equipe náutica está acompanhando.' end;
  end if;
 elsif e.event_type='finance.due' then
  if proguard_private.mary_finance_disclosure(p_thread) and exists(
    select 1 from public.finance_obligations o
    join proguard_private.mary_receivable_links l on l.obligation_id=o.id and l.status='approved' and l.customer_id=customer
    where o.id=e.aggregate_id and o.direction='receivable' and o.due_date::text=e.payload->>'version'
     and o.due_date<=(clock_timestamp() at time zone 'America/Fortaleza')::date) then
   return 'Há um vencimento registrado para você. A equipe financeira confirma o valor na área autenticada.';
  end if;
 elsif e.event_type='documents.notice' then
  if exists(select 1 from public.business_documents d
    join proguard_private.mary_subject_bindings b on b.subject_kind='document' and b.subject_id=d.id and b.status='active' and b.customer_id=customer and b.department_id=d.department_id
    join proguard_private.mary_threads t on t.id=p_thread and t.department_id=d.department_id
    where d.id=e.aggregate_id and d.status='approved' and d.expires_on::text=e.payload->>'version'
     and d.expires_on<=(clock_timestamp() at time zone 'America/Fortaleza')::date+30) then
   return 'Há um documento vinculado à sua conta com vencimento próximo. Peça a via atualizada à equipe.';
  end if;
 elsif e.event_type='maintenance.notice' then
  if exists(select 1 from public.maintenance_orders m
    join public.company_assets a on a.id=m.asset_id and a.department_id=m.department_id
    join proguard_private.mary_subject_bindings b on b.subject_kind='maintenance' and b.subject_id=m.id and b.status='active' and b.customer_id=customer and b.department_id=m.department_id
    join proguard_private.mary_threads t on t.id=p_thread and t.department_id=m.department_id
    where m.id=e.aggregate_id and m.status in ('planned','in_progress') and m.planned_start::text=e.payload->>'version'
     and (m.planned_end<clock_timestamp() or m.planned_start<=clock_timestamp()+interval '2 days')) then
   return 'A manutenção programada do bem vinculado à sua conta precisa da sua atenção. A equipe confirma o horário.';
  end if;
 elsif e.event_type='booking.completed' then
  if exists(select 1 from proguard_private.bookings b join proguard_private.mary_sales_quotes q on q.booking_id=b.id
   where b.id=e.aggregate_id and b.customer_id=customer and q.thread_id=p_thread and b.status='COMPLETED'
    and b.version::text=e.payload->>'version') then
   return 'Obrigada pela visita! Como foi sua experiência com a nossa equipe?';
  end if;
 elsif e.event_type='finance.pix_settled' then
  if exists(select 1 from proguard_private.mary_pix_charges c where c.id=e.aggregate_id and c.customer_id=customer
   and c.mode='live' and c.status='settled' and proguard_private.mary_finance_disclosure(p_thread)) then
   return 'A equipe confirmou o recebimento do seu Pix. Se precisar do recibo, posso orientar você.';
  end if;
 end if;
 return null;
end; $$;
revoke all on function proguard_private.mary_update_text(uuid,uuid) from public,anon,authenticated,service_role;

create or replace function proguard_private.mary_schedule_committed_update() returns trigger
language plpgsql set search_path='' as $$
declare target record; category text;
begin
 category:=case when new.event_type like 'mary.commercial.%' then 'commercial'
  when new.event_type='booking.completed' then 'satisfaction'
  when new.event_type in ('finance.pix_settled','finance.due') then 'finance'
  when new.event_type='documents.notice' then 'documents'
  when new.event_type='maintenance.notice' then 'maintenance'
  when new.event_type like 'nautical.%' or new.event_type='operations.delay' then 'operations' end;
 if category is null then return new; end if;
 select t.id, l.customer_id,s.revision,count(*) over() as matches into target
 from proguard_private.mary_delivery_subscriptions s
 join proguard_private.mary_threads t on t.id=s.thread_id and t.channel='whatsapp'
 join proguard_private.mary_customer_links l on l.id=s.link_id and l.thread_id=t.id
 where category=any(s.categories)
 and proguard_private.mary_dispatch_opted_in(t.id,l.customer_id,s.revision,category)
 and proguard_private.mary_update_text(new.id,t.id) is not null limit 1;
 if found and target.matches=1 then
  insert into proguard_private.mary_delivery_jobs(thread_id,customer_id,revision,category,topic,event_id,entity_id,entity_version,dedup_key,due_at,expires_at)
  values(target.id,target.customer_id,target.revision,category,new.event_type,new.id,new.aggregate_id,new.payload->>'version',
   'committed:'||new.id,now(),now()+interval '2 hours') on conflict do nothing;
 end if;
 return new;
end; $$;
revoke all on function proguard_private.mary_schedule_committed_update() from public,anon,authenticated,service_role;
drop trigger mary_schedule_committed_update on proguard_private.outbox;
create trigger mary_schedule_committed_update after insert on proguard_private.outbox
 for each row when (new.event_type in ('mary.commercial.followup','mary.commercial.reactivation','booking.completed','finance.pix_settled','finance.due','documents.notice','maintenance.notice','operations.delay',
 'nautical.requested','nautical.preparing','nautical.ready','nautical.navigating','nautical.ascent','nautical.returned'))
 execute function proguard_private.mary_schedule_committed_update();

create function proguard_private.mary_bind_subject(p_kind text,p_subject uuid,p_customer uuid,p_evidence text,p_key uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare dept uuid; prior proguard_private.mary_subject_bindings%rowtype; created uuid; owner uuid;
begin
 if auth.uid() is null or auth.jwt()->>'aal' is distinct from 'aal2' or p_kind not in ('document','maintenance') or p_key is null or p_evidence is null or char_length(trim(p_evidence)) not between 3 and 160 then
  raise exception 'Invalid subject binding' using errcode='22023';
 end if;
 if p_kind='document' then
  select department_id into dept from public.business_documents where id=p_subject and status='approved';
 else
  select m.department_id into dept from public.maintenance_orders m
   join public.company_assets a on a.id=m.asset_id and a.department_id=m.department_id
   where m.id=p_subject and m.status in ('planned','in_progress');
 end if;
 select department_id into owner from public.customers where id=p_customer and archived_at is null;
 if dept is null or owner is distinct from dept or not public.can_manage_catalog(dept) then
  raise exception 'Subject binding denied' using errcode='42501';
 end if;
 select * into prior from proguard_private.mary_subject_bindings where requested_by=auth.uid() and request_key=p_key;
 if found then
  if (prior.subject_kind,prior.subject_id,prior.customer_id,prior.evidence_ref) is distinct from (p_kind,p_subject,p_customer,trim(p_evidence)) then
   raise exception 'Reference changed' using errcode='23505';
  end if;
  return prior.id;
 end if;
 insert into proguard_private.mary_subject_bindings(subject_kind,subject_id,customer_id,department_id,evidence_ref,requested_by,request_key)
 values(p_kind,p_subject,p_customer,dept,trim(p_evidence),auth.uid(),p_key) returning id into created;
 return created;
end; $$;
create function public.mary_bind_subject(p_kind text,p_subject uuid,p_customer uuid,p_evidence text,p_key uuid)
returns uuid language sql security invoker set search_path='' as $$select proguard_private.mary_bind_subject(p_kind,p_subject,p_customer,p_evidence,p_key)$$;

create function proguard_private.mary_review_subject_binding(p_id uuid,p_approve boolean)
returns text language plpgsql security definer set search_path='' as $$
declare b proguard_private.mary_subject_bindings%rowtype; next_status text;
begin
 select * into b from proguard_private.mary_subject_bindings where id=p_id for update;
 if not found or auth.uid() is null or auth.jwt()->>'aal' is distinct from 'aal2' or auth.uid()=b.requested_by or not public.can_manage_catalog(b.department_id) or p_approve is null then
  raise exception 'Independent review required' using errcode='42501';
 end if;
 if b.status<>'pending' then return b.status; end if;
 next_status:=case when p_approve then 'active' else 'rejected' end;
 if p_approve and (
   (b.subject_kind='document' and not exists(select 1 from public.business_documents d where d.id=b.subject_id and d.department_id=b.department_id and d.status='approved'))
   or (b.subject_kind='maintenance' and not exists(select 1 from public.maintenance_orders m where m.id=b.subject_id and m.department_id=b.department_id and m.status in ('planned','in_progress')))
 ) then raise exception 'Subject no longer eligible' using errcode='23514'; end if;
 update proguard_private.mary_subject_bindings set status=next_status,reviewed_by=auth.uid(),reviewed_at=clock_timestamp() where id=b.id;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),b.id,'mary_subject_binding',next_status);
 return next_status;
end; $$;
create function public.mary_review_subject_binding(p_id uuid,p_approve boolean)
returns text language sql security invoker set search_path='' as $$select proguard_private.mary_review_subject_binding(p_id,p_approve)$$;

create function proguard_private.request_mary_notice(p_kind text,p_subject uuid,p_version text,p_key uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare
 actor uuid:=auth.uid(); customer uuid; dept uuid; version_text text; category text; thread_id uuid;
 prior proguard_private.mary_operation_receipts%rowtype; fingerprint text; event_id uuid; allowed boolean:=false;
begin
 if actor is null or auth.jwt()->>'aal' is distinct from 'aal2' or p_key is null or p_version is null or p_kind is null then
  raise exception 'Invalid notice' using errcode='22023';
 end if;
 if p_kind='operations.delay' then
  category:='operations';
  select v.owner_id,v.department_id,c.version::text into customer,dept,version_text
  from proguard_private.nautical_cycles c join proguard_private.nautical_vessels v on v.id=c.vessel_id
  where c.id=p_subject and ((c.stage in ('requested','preparing','ready') and c.planned_departure<clock_timestamp())
    or (c.stage='navigating' and c.planned_return<clock_timestamp()));
  allowed:=dept is not null and public.can_manage_catalog(dept);
 elsif p_kind='finance.due' then
  category:='finance';
  select l.customer_id,o.department_id,o.due_date::text into customer,dept,version_text
  from public.finance_obligations o join proguard_private.mary_receivable_links l on l.obligation_id=o.id and l.status='approved'
  where o.id=p_subject and o.direction='receivable' and o.due_date<=(clock_timestamp() at time zone 'America/Fortaleza')::date;
  allowed:=dept is not null and public.can_access_finance(dept);
 elsif p_kind='documents.notice' then
  category:='documents';
  select b.customer_id,d.department_id,d.expires_on::text into customer,dept,version_text
  from public.business_documents d join proguard_private.mary_subject_bindings b
    on b.subject_kind='document' and b.subject_id=d.id and b.status='active' and b.department_id=d.department_id
  where d.id=p_subject and d.status='approved' and d.expires_on<=(clock_timestamp() at time zone 'America/Fortaleza')::date+30;
  allowed:=dept is not null and public.can_manage_catalog(dept);
 elsif p_kind='maintenance.notice' then
  category:='maintenance';
  select b.customer_id,m.department_id,m.planned_start::text into customer,dept,version_text
  from public.maintenance_orders m join proguard_private.mary_subject_bindings b
    on b.subject_kind='maintenance' and b.subject_id=m.id and b.status='active' and b.department_id=m.department_id
  where m.id=p_subject and m.status in ('planned','in_progress')
    and (m.planned_end<clock_timestamp() or m.planned_start<=clock_timestamp()+interval '2 days');
  allowed:=dept is not null and public.can_manage_catalog(dept);
 else raise exception 'Unknown notice' using errcode='22023';
 end if;
 if not allowed then raise exception 'Notice denied' using errcode='42501'; end if;
 if version_text is null or version_text is distinct from p_version then raise exception 'Notice changed' using errcode='23514'; end if;
 fingerprint:=encode(sha256(convert_to(jsonb_build_array('notice',p_kind,p_subject,p_version)::text,'UTF8')),'hex');
 select * into prior from proguard_private.mary_operation_receipts where actor_id=actor and request_key=p_key;
 if found then
  if prior.fingerprint<>fingerprint or prior.department_id<>dept then raise exception 'Reference changed' using errcode='23505'; end if;
  return (prior.result->>'outbox_id')::uuid;
 end if;
 thread_id:=proguard_private.mary_notice_thread(customer,dept,category);
 if thread_id is null or (p_kind='finance.due' and not proguard_private.mary_finance_disclosure(thread_id)) then
  raise exception 'Uncertain recipient' using errcode='23514';
 end if;
 insert into proguard_private.outbox(event_key,event_type,aggregate_id,payload)
 values('notice:'||p_kind||':'||p_subject::text||':'||p_version,p_kind,p_subject,
  jsonb_build_object('version',p_version,'department_id',dept,'customer_id',customer))
 returning id into event_id;
 insert into proguard_private.mary_operation_receipts(actor_id,request_key,department_id,fingerprint,result)
 values(actor,p_key,dept,fingerprint,jsonb_build_object('outbox_id',event_id));
 return event_id;
end; $$;
create function public.request_mary_notice(p_kind text,p_subject uuid,p_version text,p_key uuid)
returns uuid language sql security invoker set search_path='' as $$select proguard_private.request_mary_notice(p_kind,p_subject,p_version,p_key)$$;

create function proguard_private.mary_propose_addon(p_parent uuid,p_addon uuid,p_item uuid,p_price uuid,p_key uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare parent proguard_private.services%rowtype; addon proguard_private.services%rowtype; price proguard_private.service_prices%rowtype; prior proguard_private.mary_catalog_addons%rowtype; created uuid;
begin
 if auth.uid() is null or auth.jwt()->>'aal' is distinct from 'aal2' or p_key is null then raise exception 'Invalid offer' using errcode='22023'; end if;
 select * into parent from proguard_private.services where id=p_parent;
 select * into addon from proguard_private.services where id=p_addon;
 select * into price from proguard_private.service_prices where id=p_price;
 if parent.id is null or addon.id is null or parent.id=addon.id or parent.department_id<>addon.department_id or not parent.active or not addon.active
  or price.service_id is distinct from addon.id or price.amount_minor<1 or price.currency<>'BRL'
  or price.valid_from>clock_timestamp() or (price.valid_until is not null and price.valid_until<=clock_timestamp())
  or not public.can_manage_catalog(parent.department_id) then
  raise exception 'Offer not eligible' using errcode='23514';
 end if;
 if exists(select 1 from proguard_private.service_prices newer where newer.service_id=addon.id and newer.valid_from>price.valid_from and newer.valid_from<=clock_timestamp() and (newer.valid_until is null or newer.valid_until>clock_timestamp())) then
  raise exception 'Rate is not current' using errcode='23514';
 end if;
 if p_item is not null and not exists(select 1 from public.inventory_items i where i.id=p_item and i.department_id=parent.department_id and i.active and i.stock>=1) then
  raise exception 'Inventory not eligible' using errcode='23514';
 end if;
 select * into prior from proguard_private.mary_catalog_addons where created_by=auth.uid() and request_key=p_key;
 if found then
  if (prior.parent_service_id,prior.addon_service_id,prior.item_id,prior.price_id,prior.amount_minor) is distinct from (parent.id,addon.id,p_item,price.id,price.amount_minor) then
   raise exception 'Reference changed' using errcode='23505';
  end if;
  return prior.id;
 end if;
 insert into proguard_private.mary_catalog_addons(parent_service_id,addon_service_id,item_id,price_id,amount_minor,created_by,request_key)
 values(parent.id,addon.id,p_item,price.id,price.amount_minor,auth.uid(),p_key) returning id into created;
 return created;
end; $$;
create function public.mary_propose_addon(p_parent uuid,p_addon uuid,p_item uuid,p_price uuid,p_key uuid)
returns uuid language sql security invoker set search_path='' as $$select proguard_private.mary_propose_addon(p_parent,p_addon,p_item,p_price,p_key)$$;

create function proguard_private.mary_approve_addon(p_id uuid)
returns text language plpgsql security definer set search_path='' as $$
declare row proguard_private.mary_catalog_addons%rowtype; dept uuid;
begin
 select * into row from proguard_private.mary_catalog_addons where id=p_id for update;
 select department_id into dept from proguard_private.services where id=row.parent_service_id;
 if not found or auth.uid() is null or auth.jwt()->>'aal' is distinct from 'aal2' or auth.uid()=row.created_by or not public.can_manage_catalog(dept) then
  raise exception 'Independent catalog review required' using errcode='42501';
 end if;
 if row.status<>'pending' then return row.status; end if;
 if not exists(select 1 from proguard_private.service_prices price where price.id=row.price_id and price.amount_minor=row.amount_minor and price.valid_from<=clock_timestamp() and (price.valid_until is null or price.valid_until>clock_timestamp())) then
  raise exception 'Rate changed before approval' using errcode='23514';
 end if;
 update proguard_private.mary_catalog_addons set status='approved',reviewed_by=auth.uid(),reviewed_at=clock_timestamp() where id=row.id;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),row.id,'mary_catalog_addon','approved');
 return 'approved';
end; $$;
create function public.mary_approve_addon(p_id uuid)
returns text language sql security invoker set search_path='' as $$select proguard_private.mary_approve_addon(p_id)$$;

create function proguard_private.mary_expose_addon(p_quote uuid,p_addon uuid,p_key uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare q proguard_private.mary_sales_quotes%rowtype; offer proguard_private.mary_catalog_addons%rowtype; price proguard_private.service_prices%rowtype; prior proguard_private.mary_addon_exposures%rowtype; created uuid; thread_channel text;
begin
 if auth.uid() is null or auth.jwt()->>'aal' is distinct from 'aal2' or p_key is null then raise exception 'Invalid exposure' using errcode='22023'; end if;
 select * into q from proguard_private.mary_sales_quotes where id=p_quote;
 select * into offer from proguard_private.mary_catalog_addons where id=p_addon and status='approved';
 if q.id is null or offer.id is null or q.service_id<>offer.parent_service_id or q.department_id<>(select department_id from proguard_private.services where id=offer.addon_service_id)
  or q.status<>'offered' or q.expires_at<=clock_timestamp() or q.thread_id is null or not public.can_manage_catalog(q.department_id) then
  raise exception 'Offer not eligible' using errcode='23514';
 end if;
 select t.channel into thread_channel from proguard_private.mary_threads t where t.id=q.thread_id and t.department_id=q.department_id;
 if thread_channel is null or not exists(select 1 from proguard_private.mary_customer_consents c where c.customer_id=q.customer_id and c.channel=thread_channel and c.purpose='marketing' and c.status='granted' and c.expires_at>clock_timestamp()) then
  raise exception 'Consent required' using errcode='42501';
 end if;
 select * into price from proguard_private.service_prices where id=offer.price_id and service_id=offer.addon_service_id and amount_minor=offer.amount_minor and currency='BRL' and valid_from<=clock_timestamp() and (valid_until is null or valid_until>clock_timestamp());
 if price.id is null or exists(select 1 from proguard_private.service_prices newer where newer.service_id=offer.addon_service_id and newer.valid_from>price.valid_from and newer.valid_from<=clock_timestamp() and (newer.valid_until is null or newer.valid_until>clock_timestamp())) then
  raise exception 'Rate changed' using errcode='23514';
 end if;
 if not exists(select 1 from proguard_private.services s where s.id=offer.addon_service_id and s.active) then raise exception 'Catalog inactive' using errcode='23514'; end if;
 if offer.item_id is not null and not exists(select 1 from public.inventory_items i where i.id=offer.item_id and i.department_id=q.department_id and i.active and i.stock>=1) then
  raise exception 'Inventory changed' using errcode='23514';
 end if;
 select * into prior from proguard_private.mary_addon_exposures where actor_id=auth.uid() and request_key=p_key;
 if found then
  if prior.quote_id<>q.id or prior.addon_id<>offer.id or prior.amount_minor<>price.amount_minor then raise exception 'Reference changed' using errcode='23505'; end if;
  return jsonb_build_object('id',prior.id,'amount_minor',prior.amount_minor,'currency','BRL');
 end if;
 insert into proguard_private.mary_addon_exposures(addon_id,quote_id,actor_id,request_key,price_id,amount_minor)
 values(offer.id,q.id,auth.uid(),p_key,price.id,price.amount_minor) returning id into created;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),created,'mary_addon_exposure','exposed');
 return jsonb_build_object('id',created,'amount_minor',price.amount_minor,'currency','BRL');
end; $$;
create function public.mary_expose_addon(p_quote uuid,p_addon uuid,p_key uuid)
returns jsonb language sql security invoker set search_path='' as $$select proguard_private.mary_expose_addon(p_quote,p_addon,p_key)$$;

create function proguard_private.mary_reconcile_management(p_dept uuid,p_from date,p_to date)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare report jsonb; direct_result bigint; listed bigint;
begin
 report:=proguard_private.staff_finance_classifications(p_dept,p_from,p_to);
 with scope as (select id from public.departments where public.can_access_finance(id) and (p_dept is null or id=p_dept)),
 lines as (
  select c.category,o.amount_minor from proguard_private.finance_classifications c
  join public.finance_obligations o on o.id=c.obligation_id and o.department_id=c.department_id
  join scope s on s.id=c.department_id
  where c.status='approved' and c.competence_on>=p_from and c.competence_on<p_to)
 select coalesce(sum(case category
   when 'revenue' then amount_minor when 'financial_income' then amount_minor
   when 'deduction' then -amount_minor when 'direct_cost' then -amount_minor
   when 'operating_expense' then -amount_minor when 'financial_expense' then -amount_minor
   when 'income_tax' then -amount_minor else 0 end),0) into direct_result from lines;
 listed:=(report->>'management_result')::bigint;
 if listed is distinct from direct_result then raise exception 'Ledger mismatch' using errcode='23514'; end if;
 return jsonb_build_object('match',true,'management_result',listed::text,'count',(report->>'count')::int,'from',p_from,'to_exclusive',p_to,'department_id',p_dept);
end; $$;
create function public.mary_reconcile_management(p_dept uuid,p_from date,p_to date)
returns jsonb language sql stable security invoker set search_path='' as $$select proguard_private.mary_reconcile_management(p_dept,p_from,p_to)$$;

create function proguard_private.mary_request_management_export(p_from date,p_to date)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null then raise exception 'Export denied' using errcode='42501'; end if;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation)
 values(auth.uid(),auth.uid(),'management_export','denied');
 return jsonb_build_object('allowed',false,'reason','bulk_export_not_authorized');
end; $$;
create function public.mary_request_management_export(p_from date,p_to date)
returns jsonb language sql security invoker set search_path='' as $$select proguard_private.mary_request_management_export(p_from,p_to)$$;

revoke all on function proguard_private.mary_bind_subject(text,uuid,uuid,text,uuid),public.mary_bind_subject(text,uuid,uuid,text,uuid),
 proguard_private.mary_review_subject_binding(uuid,boolean),public.mary_review_subject_binding(uuid,boolean),
 proguard_private.request_mary_notice(text,uuid,text,uuid),public.request_mary_notice(text,uuid,text,uuid),
 proguard_private.mary_propose_addon(uuid,uuid,uuid,uuid,uuid),public.mary_propose_addon(uuid,uuid,uuid,uuid,uuid),
 proguard_private.mary_approve_addon(uuid),public.mary_approve_addon(uuid),
 proguard_private.mary_expose_addon(uuid,uuid,uuid),public.mary_expose_addon(uuid,uuid,uuid),
 proguard_private.mary_reconcile_management(uuid,date,date),public.mary_reconcile_management(uuid,date,date),
 proguard_private.mary_request_management_export(date,date),public.mary_request_management_export(date,date)
 from public,anon,authenticated,service_role;
grant execute on function proguard_private.mary_bind_subject(text,uuid,uuid,text,uuid),public.mary_bind_subject(text,uuid,uuid,text,uuid),
 proguard_private.mary_review_subject_binding(uuid,boolean),public.mary_review_subject_binding(uuid,boolean),
 proguard_private.request_mary_notice(text,uuid,text,uuid),public.request_mary_notice(text,uuid,text,uuid),
 proguard_private.mary_propose_addon(uuid,uuid,uuid,uuid,uuid),public.mary_propose_addon(uuid,uuid,uuid,uuid,uuid),
 proguard_private.mary_approve_addon(uuid),public.mary_approve_addon(uuid),
 proguard_private.mary_expose_addon(uuid,uuid,uuid),public.mary_expose_addon(uuid,uuid,uuid),
 proguard_private.mary_reconcile_management(uuid,date,date),public.mary_reconcile_management(uuid,date,date),
 proguard_private.mary_request_management_export(date,date),public.mary_request_management_export(date,date)
 to authenticated;
commit;
