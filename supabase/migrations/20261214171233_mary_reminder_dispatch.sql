begin;
set local lock_timeout='3s';

-- Anchor once to a provider receipt for a reviewed question, never an
-- accepted-but-undelivered or free-form unclassified message.
create function proguard_private.mary_plan_reminders() returns trigger
language plpgsql set search_path='' as $$
declare subscription proguard_private.mary_delivery_subscriptions%rowtype;
 customer uuid;
 topic_name text;
 last_delivery timestamptz;
 deadline timestamptz;
begin
 if new.channel<>'whatsapp' or new.mary_job_id is not null or new.inbox_id is null
   or new.kind<>'text' or new.body!~'\?[[:space:]]*$' then return new; end if;
 select case when c.topic='launch' and c.launch_page is not null then 'launch-menu'
             when c.topic='launch' and c.launch_vessel is not null then 'launch-time'
             when c.topic='jetski' then 'jetski' when c.topic='boat' then 'boat' end,
        coalesce((to_jsonb(c)->>'launch_expires_at')::timestamptz,
          case when c.topic='launch' then c.event_at+interval '15 minutes' else 'infinity'::timestamptz end)
 into topic_name,deadline
 from proguard_private.mary_contextual_turns c
 where c.inbox_id=new.inbox_id and c.thread_id=new.thread_id and c.reply=new.body;
 if topic_name is null then return new; end if;
 select * into subscription from proguard_private.mary_delivery_subscriptions where thread_id=new.thread_id;
 customer:=proguard_private.mary_verified_customer(new.thread_id);
 if not proguard_private.mary_dispatch_opted_in(new.thread_id,customer,subscription.revision,'reminders') then return new; end if;
 select min(e.provider_at) into last_delivery from proguard_private.meta_delivery_events e
 where (e.channel,e.account_ref,e.recipient_ref,e.provider_id,e.sender_ref)=
   (new.channel,new.account_ref,new.recipient_ref,new.provider_id,new.sender_ref)
 and e.status in ('delivered','read') and e.provider_at between new.created_at and clock_timestamp();
 if last_delivery is null or exists(select 1 from proguard_private.channel_inbox i
  where (i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref,i.department_id)=
   (new.channel,new.account_ref,new.recipient_ref,new.sender_ref,new.department_id)
  and i.id<>new.inbox_id and i.received_at>=new.created_at) then return new; end if;
 insert into proguard_private.mary_delivery_jobs(thread_id,customer_id,revision,category,topic,prompt_id,step,dedup_key,due_at,expires_at)
 select new.thread_id,customer,subscription.revision,'reminders',topic_name,new.id,v.step,
   'reminder:'||new.id||':'||v.step,last_delivery+make_interval(mins=>v.step),
   least(deadline,last_delivery+make_interval(mins=>v.until_minute))
 from (values(5,20),(20,60),(60,65)) v(step,until_minute)
 where last_delivery+make_interval(mins=>v.step)<deadline
 on conflict do nothing;
 return new;
end; $$;
revoke all on function proguard_private.mary_plan_reminders() from public,anon,authenticated,service_role;
create trigger mary_plan_reminders after update of provider_status on proguard_private.meta_outbound
 for each row when(new.status='accepted' and new.provider_status in ('delivered','read'))
 execute function proguard_private.mary_plan_reminders();

-- Serialize a freshly signed reply with the reminder claim for that contact.
create function proguard_private.mary_lock_reminder_reply() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 perform from proguard_private.mary_threads t
 where (t.channel,t.account_ref,t.recipient_ref,t.sender_ref,t.department_id)=
  (new.channel,new.provider_account_id,new.provider_recipient_id,new.sender_ref,new.department_id)
 for update;
 return new;
end; $$;
revoke all on function proguard_private.mary_lock_reminder_reply() from public,anon,authenticated,service_role;
create trigger mary_lock_reminder_reply before insert on proguard_private.channel_inbox
 for each row when(new.channel='whatsapp') execute function proguard_private.mary_lock_reminder_reply();

create function proguard_private.mary_reminder_text(topic text, step integer) returns text
language sql immutable set search_path='' as $$
select case
 when step=60 then 'Vou pausar os lembretes por aqui. Quando quiser retomar, é só me chamar. ⚓'
 when topic='launch-menu' then case step when 5 then 'Oi! 😊 Qual embarcação você quer que a equipe prepare?' else 'Ainda quer seguir com a descida? Pode escolher uma das embarcações da lista.' end
 when topic='launch-time' then case step when 5 then 'Oi! 😊 Qual horário funciona melhor para a descida?' else 'Ainda quer seguir com a descida? Me diga o dia e o horário que você prefere.' end
 when topic='jetski' then case step when 5 then 'Oi! 😊 Quer ajuda para escolher o horário do jet ski?' else 'Ainda quer fazer o passeio de jet ski? Posso ajudar a consultar outro horário.' end
 when topic='boat' then case step when 5 then 'Oi! 😊 Alguma embarcação chamou sua atenção para o passeio?' else 'Ainda está planejando o passeio? Posso ajudar com as opções de embarcação.' end
end
$$;
revoke all on function proguard_private.mary_reminder_text(text,integer) from public,anon,authenticated,service_role;

create function proguard_private.claim_mary_reminder(p_account text,p_recipient text) returns jsonb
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
    and j0.category='reminders' and j0.state='scheduled' and j0.due_at<=clock_timestamp()
  order by j0.due_at,j0.id limit 25
 loop
  select * into t from proguard_private.mary_threads where id=candidate.thread_id for update skip locked;
  if not found then continue; end if;
  select * into j from proguard_private.mary_delivery_jobs where id=candidate.id and state='scheduled' for update skip locked;
  if not found then continue; end if;
  if j.expires_at<=clock_timestamp() or not proguard_private.mary_dispatch_opted_in(t.id,j.customer_id,j.revision,'reminders')
    or not exists(select 1 from proguard_private.meta_outbound o where o.id=j.prompt_id and o.provider_status in ('delivered','read')
      and not exists(select 1 from proguard_private.channel_inbox i where i.id<>o.inbox_id
       and (i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref,i.department_id)=
        (t.channel,t.account_ref,t.recipient_ref,t.sender_ref,t.department_id) and i.received_at>=o.created_at)
      and not exists(select 1 from proguard_private.meta_outbound later where later.thread_id=t.id
       and later.mary_job_id is null and later.status='accepted' and later.created_at>o.created_at))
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
  body_text:=proguard_private.mary_reminder_text(j.topic,j.step);
  if body_text is null then continue; end if;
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
create function public.claim_mary_reminder(p_account text,p_recipient text) returns jsonb
language sql security invoker set search_path='' as $$select proguard_private.claim_mary_reminder(p_account,p_recipient)$$;
revoke all on function proguard_private.claim_mary_reminder(text,text),public.claim_mary_reminder(text,text) from public,anon,authenticated,service_role;
grant execute on function proguard_private.claim_mary_reminder(text,text),public.claim_mary_reminder(text,text) to service_role;

create function proguard_private.mary_finish_dispatch_job() returns trigger
language plpgsql set search_path='' as $$
begin
 update proguard_private.mary_delivery_jobs set state=new.status,reason=new.error_code
 where id=new.mary_job_id and state='sending';
 return new;
end; $$;
revoke all on function proguard_private.mary_finish_dispatch_job() from public,anon,authenticated,service_role;
create trigger mary_finish_dispatch_job after update of status on proguard_private.meta_outbound
 for each row when (new.mary_job_id is not null and new.status in ('accepted','failed','uncertain','cancelled'))
 execute function proguard_private.mary_finish_dispatch_job();
commit;
