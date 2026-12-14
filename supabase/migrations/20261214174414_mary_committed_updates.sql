begin;
create function proguard_private.mary_update_text(p_event uuid,p_thread uuid) returns text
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
create function proguard_private.mary_schedule_committed_update() returns trigger
language plpgsql set search_path='' as $$
declare target record; category text;
begin
 category:=case when new.event_type like 'mary.commercial.%' then 'commercial'
  when new.event_type='booking.completed' then 'satisfaction'
  when new.event_type='finance.pix_settled' then 'finance'
  when new.event_type like 'nautical.%' then 'operations' end;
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
create trigger mary_schedule_committed_update after insert on proguard_private.outbox
 for each row when (new.event_type in ('mary.commercial.followup','mary.commercial.reactivation','booking.completed','finance.pix_settled',
 'nautical.requested','nautical.preparing','nautical.ready','nautical.navigating','nautical.ascent','nautical.returned'))
 execute function proguard_private.mary_schedule_committed_update();

create function proguard_private.claim_mary_update(p_account text,p_recipient text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
 candidate record;
 j proguard_private.mary_delivery_jobs%rowtype;
 t proguard_private.mary_threads%rowtype;
 p proguard_private.mary_delivery_policies%rowtype;
 s proguard_private.mary_delivery_subscriptions%rowtype;
 message_id uuid;
 lease_id uuid;
 body_text text;
 local_minute int;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Worker only' using errcode='42501'; end if;
 perform from proguard_private.mary_center_control where singleton for share;
 update proguard_private.meta_outbound set status='uncertain',error_code='lease_expired',lease=null,lease_until=null
 where (channel,account_ref,recipient_ref)=('whatsapp',p_account,p_recipient)
   and mary_job_id is not null and status='sending' and lease_until<=clock_timestamp();
 for candidate in
  select j0.id,j0.thread_id from proguard_private.mary_delivery_jobs j0
  join proguard_private.mary_threads th on th.id=j0.thread_id
  where (th.channel,th.account_ref,th.recipient_ref)=('whatsapp',p_account,p_recipient)
    and j0.category<>'reminders' and j0.state='scheduled' and j0.due_at<=clock_timestamp()
  order by j0.due_at,j0.id limit 25
 loop
  select * into t from proguard_private.mary_threads where id=candidate.thread_id for update skip locked;
  if not found then continue; end if;
  select * into j from proguard_private.mary_delivery_jobs where id=candidate.id and state='scheduled' for update skip locked;
  if not found then continue; end if;
  if j.expires_at<=clock_timestamp() or not proguard_private.mary_dispatch_opted_in(t.id,j.customer_id,j.revision,j.category)
    or not proguard_private.meta_allowed(t.id,'text',null) then
   update proguard_private.mary_delivery_jobs set state='cancelled',reason='eligibility_changed' where id=j.id;
   continue;
  end if;
  select * into s from proguard_private.mary_delivery_subscriptions where thread_id=t.id and revision=j.revision;
  if not pg_try_advisory_xact_lock(hashtextextended('mary-reminder-contact:'||j.customer_id::text,0)) then continue; end if;
  select * into p from proguard_private.mary_delivery_policies
   where (channel,account_ref,recipient_ref,department_id)=(t.channel,t.account_ref,t.recipient_ref,t.department_id) for update;
  if not found or p.text_cost_minor is null or p.budget_minor<=0
   or not exists(select 1 from pg_timezone_names where name=p.timezone) then continue; end if;
  local_minute:=extract(hour from clock_timestamp() at time zone p.timezone)*60+extract(minute from clock_timestamp() at time zone p.timezone);
  if local_minute<greatest(s.open_minute,p.open_minute) or local_minute>=least(s.close_minute,p.close_minute)
   or exists(select 1 from proguard_private.mary_delivery_attempts a where a.customer_id=j.customer_id
      and a.created_at>clock_timestamp()-make_interval(secs=>p.gap_seconds))
   or (select count(*) from proguard_private.mary_delivery_attempts a where a.customer_id=j.customer_id
      and a.created_at>clock_timestamp()-interval '24 hours')>=p.contact_max then continue; end if;
  body_text:=proguard_private.mary_update_text(j.event_id,t.id);
  if body_text is null then
   update proguard_private.mary_delivery_jobs set state='cancelled',reason='stale_event' where id=j.id;
   continue;
  end if;
  lease_id:=gen_random_uuid();
  begin
   insert into proguard_private.meta_outbound(thread_id,department_id,channel,account_ref,recipient_ref,sender_ref,
    kind,body,status,request_key,mary_job_id,mary_preflight_at,attempts,lease,lease_until,expires_at)
   values(t.id,t.department_id,t.channel,t.account_ref,t.recipient_ref,t.sender_ref,'text',body_text,
    'sending',j.id,j.id,clock_timestamp(),1,lease_id,clock_timestamp()+interval '2 minutes',j.expires_at)
   returning id into message_id;
   insert into proguard_private.mary_delivery_attempts(outbound_id,attempt,customer_id,channel,account_ref,recipient_ref,reserved_minor)
   values(message_id,1,j.customer_id,t.channel,t.account_ref,t.recipient_ref,p.text_cost_minor);
  exception when check_violation then
   continue;
  end;
  update proguard_private.mary_delivery_jobs set state='sending' where id=j.id;
  insert into proguard_private.meta_send_audit(outbound_id,operation) values(message_id,'claimed');
  return jsonb_build_object('id',message_id,'lease',lease_id,'channel',t.channel,'account',t.account_ref,
   'recipient',t.recipient_ref,'to',t.sender_ref,'kind','text','text',body_text,'attempt',1);
 end loop;
 return null;
end; $$;
create function public.claim_mary_update(p_account text,p_recipient text) returns jsonb
language sql security invoker set search_path='' as $$select proguard_private.claim_mary_update(p_account,p_recipient)$$;
revoke all on function proguard_private.claim_mary_update(text,text),public.claim_mary_update(text,text) from public,anon,authenticated,service_role;
grant execute on function proguard_private.claim_mary_update(text,text),public.claim_mary_update(text,text) to service_role;

create function proguard_private.mary_update_customer_contact(p_customer uuid,p_version timestamptz,p_name text,p_email text,p_phone text,p_key uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare c public.customers%rowtype; prior proguard_private.mary_operation_receipts%rowtype;
 actor uuid:=auth.uid(); fingerprint text;
begin
 select * into c from public.customers where id=p_customer and archived_at is null for update;
 if not found or actor is null or public.can_access_crm(c.department_id) is not true then
  raise exception 'Customer access denied' using errcode='42501';
 end if;
 if p_key is null or p_version is null or p_name is null or length(btrim(p_name)) not between 2 and 150
  or concat(p_name,p_email,p_phone)~'[[:cntrl:]]' then raise exception 'Invalid contact' using errcode='22023';end if;
 fingerprint:=encode(sha256(convert_to(jsonb_build_array('contact',p_customer,p_version,p_name,p_email,p_phone)::text,'UTF8')),'hex');
 select * into prior from proguard_private.mary_operation_receipts where actor_id=actor and request_key=p_key;
 if found then
  if prior.fingerprint<>fingerprint or prior.department_id<>c.department_id then raise exception 'Reference changed' using errcode='23505';end if;
  return c.id;
 end if;
 if c.updated_at is distinct from p_version then raise exception 'Contact changed' using errcode='23514';end if;
 update public.customers set name=btrim(p_name),email=nullif(btrim(p_email),''),phone=nullif(btrim(p_phone),'') where id=c.id;
 insert into proguard_private.mary_operation_receipts(actor_id,request_key,department_id,fingerprint,result)
 values(actor,p_key,c.department_id,fingerprint,jsonb_build_object('id',c.id));
 return c.id;
end; $$;
create function public.mary_update_customer_contact(p_customer uuid,p_version timestamptz,p_name text,p_email text,p_phone text,p_key uuid)
returns uuid language sql security invoker set search_path='' as $$
 select proguard_private.mary_update_customer_contact(p_customer,p_version,p_name,p_email,p_phone,p_key)
$$;
revoke all on function proguard_private.mary_update_customer_contact(uuid,timestamptz,text,text,text,uuid),
 public.mary_update_customer_contact(uuid,timestamptz,text,text,text,uuid) from public,anon,authenticated,service_role;
grant execute on function proguard_private.mary_update_customer_contact(uuid,timestamptz,text,text,text,uuid),
 public.mary_update_customer_contact(uuid,timestamptz,text,text,text,uuid) to authenticated;
commit;
