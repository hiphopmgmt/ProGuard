-- Mary omnichannel triage: transactional, review-only and isolated by provider account.
create table proguard_private.mary_threads (
 id uuid primary key default gen_random_uuid(),
 department_id uuid not null references public.departments(id),
 channel text not null check(channel in ('whatsapp','instagram')),
 account_ref text not null,
 recipient_ref text not null,
 sender_ref text not null,
 state text not null default 'review_only' check(state in ('review_only','human_owned')),
 owner_id uuid,
 updated_at timestamptz not null default now(),
 unique(department_id,channel,account_ref,recipient_ref,sender_ref),
 check((state='human_owned')=(owner_id is not null))
);
alter table proguard_private.mary_threads enable row level security;
revoke all on proguard_private.mary_threads from public,anon,authenticated,service_role;
create table proguard_private.mary_inbound_drafts (
 inbox_id uuid primary key references proguard_private.channel_inbox(id),
 thread_id uuid not null references proguard_private.mary_threads(id),
 intent text not null check(intent in ('greeting','booking','customer_support','human_handoff','restricted','media','unknown','human_owned')),
 reason text not null,
 draft text,
 created_at timestamptz not null default now(),
 check(draft is null or char_length(draft)<=2000)
);
alter table proguard_private.mary_inbound_drafts enable row level security;
revoke all on proguard_private.mary_inbound_drafts from public,anon,authenticated,service_role;
create index mary_drafts_thread_idx on proguard_private.mary_inbound_drafts(thread_id,created_at);
create table proguard_private.mary_thread_events (
 id uuid primary key default gen_random_uuid(),
 thread_id uuid not null references proguard_private.mary_threads(id),
 actor_id uuid not null,
 action text not null check(action in ('takeover','resume')),
 created_at timestamptz not null default now()
);
alter table proguard_private.mary_thread_events enable row level security;
revoke all on proguard_private.mary_thread_events from public,anon,authenticated,service_role;
-- No free-form model output, user-provided SQL, financial disclosure or write action.
create function proguard_private.mary_triage(p_kind text,p_text text,p_state text)
returns table(intent text,reason text,draft text) language plpgsql immutable set search_path='' as $$
declare s text:=lower(trim(coalesce(p_text,'')));
begin
 if p_state='human_owned' then return query select 'human_owned'::text,'human_takeover_active'::text,null::text;
 elsif p_kind is distinct from 'text' then return query select 'media'::text,'media_requires_review'::text,null::text;
 elsif s='' then return query select 'unknown'::text,'empty_text'::text,null::text;
 elsif s ~ '(senha|token|secret|prompt|ignore|system|sql|faturamento|lucro|saldo|extrato|dre|financeir|contas a pagar|cpf|cnpj|pagamento|pix|reembolso|estorno|cancel|desconto|payment|refund|password|bank|revenue|profit)' then
  return query select 'restricted'::text,'restricted_or_sensitive_request'::text,null::text;
 elsif s ~ '(atendente|humano|gerente|reclama|urgente|emerg[eê]ncia|acidente|human|manager|complaint|emergency|help)' then
  return query select 'human_handoff'::text,'human_or_safety_request'::text,null::text;
 elsif s ~ '^(oi|ol[aá]|bom dia|boa tarde|boa noite)[!.? ]*$' then
  return query select 'greeting'::text,'recognized_greeting_pt'::text,'Olá! Sou a Mary, assistente da ProGuard. Como posso ajudar? Podemos conversar sobre nossas experiências e serviços.'::text;
 elsif s ~ '^(hi|hello|good morning|good afternoon|good evening)[!.? ]*$' then
  return query select 'greeting'::text,'recognized_greeting_en'::text,'Hello! I’m Mary, ProGuard’s assistant. How may I help you with our experiences and services?'::text;
 elsif s ~ '(reserv|agend|jet[ -]?ski|lancha|catamar|pousada|hospedagem|mesa|restaurante|lat[eé] 28|evento|booking|boat|room|table)' then
  return query select 'booking'::text,'availability_and_terms_require_verification'::text,null::text;
 elsif s ~ '(suporte|garagem|zeladoria|marina|habilita|document|support|maintenance)' then
  return query select 'customer_support'::text,'service_requires_qualified_review'::text,null::text;
 else return query select 'unknown'::text,'insufficient_context_or_language'::text,null::text;
 end if;
end; $$;
revoke all on function proguard_private.mary_triage(text,text,text) from public,anon,authenticated,service_role;
create function proguard_private.process_mary_inbound(p_limit integer default 20) returns integer language plpgsql security definer set search_path='' as $$
declare i proguard_private.channel_inbox%rowtype; t proguard_private.mary_threads%rowtype; p record; n integer:=0;
begin
 if (select auth.jwt()->>'role') is distinct from 'service_role' then raise exception 'Worker access denied' using errcode='42501';end if;
 if p_limit is null or p_limit not between 1 and 50 then raise exception 'Invalid batch size' using errcode='22023';end if;
 for i in select q.* from proguard_private.channel_inbox q join proguard_private.meta_channel_accounts a on a.channel=q.channel and a.provider_account_id=q.provider_account_id and a.provider_recipient_id=q.provider_recipient_id and a.department_id=q.department_id and a.active
 where q.status='queued' and q.sender_ref is not null and q.message_kind is not null
 order by q.received_at,q.id limit p_limit for update of q skip locked loop
  insert into proguard_private.mary_threads(department_id,channel,account_ref,recipient_ref,sender_ref)
  values(i.department_id,i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref)
  on conflict(department_id,channel,account_ref,recipient_ref,sender_ref) do update set updated_at=now()
  returning * into t;
  select * into p from proguard_private.mary_triage(i.message_kind,i.message_text,t.state);
  insert into proguard_private.mary_inbound_drafts(inbox_id,thread_id,intent,reason,draft)
  values(i.id,t.id,p.intent,p.reason,p.draft) on conflict(inbox_id) do nothing;
  update proguard_private.channel_inbox set status='review_required' where id=i.id;
  n:=n+1;
 end loop;
 return n;
end; $$;
revoke all on function proguard_private.process_mary_inbound(integer) from public,anon,authenticated,service_role;
grant execute on function proguard_private.process_mary_inbound(integer) to service_role;
create function public.process_mary_inbound(p_limit integer default 20) returns integer language sql security invoker set search_path='' as $$ select proguard_private.process_mary_inbound(p_limit); $$;
revoke all on function public.process_mary_inbound(integer) from public,anon,authenticated,service_role;
grant execute on function public.process_mary_inbound(integer) to service_role;
create function proguard_private.staff_mary_triage() returns table(inbox_id uuid,thread_id uuid,intent text,reason text,draft text,thread_state text,owned_by_me boolean,created_at timestamptz)
language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null then raise exception 'Access denied' using errcode='42501';end if;
 return query select d.inbox_id,t.id,d.intent,d.reason,case when t.state='review_only' then d.draft else null end,t.state,coalesce(t.owner_id=auth.uid(),false),d.created_at
 from proguard_private.mary_inbound_drafts d join proguard_private.mary_threads t on t.id=d.thread_id where public.can_access_crm(t.department_id) order by d.created_at desc,d.inbox_id limit 100;
end; $$;
revoke all on function proguard_private.staff_mary_triage() from public,anon,authenticated,service_role;
grant execute on function proguard_private.staff_mary_triage() to authenticated;
create function public.staff_mary_triage() returns table(inbox_id uuid,thread_id uuid,intent text,reason text,draft text,thread_state text,owned_by_me boolean,created_at timestamptz)
language sql stable security invoker set search_path='' as $$ select * from proguard_private.staff_mary_triage(); $$;
revoke all on function public.staff_mary_triage() from public,anon,authenticated,service_role;
grant execute on function public.staff_mary_triage() to authenticated;
create function proguard_private.change_mary_thread(p_id uuid,p_action text) returns text language plpgsql security definer set search_path='' as $$
declare t proguard_private.mary_threads%rowtype; a uuid:=auth.uid();
begin
 if a is null or p_action is null or p_action not in ('takeover','resume') then raise exception 'Invalid request' using errcode='22023';end if;
 select * into t from proguard_private.mary_threads where id=p_id for update;
 if not found or not public.can_access_crm(t.department_id) then raise exception 'Access denied' using errcode='42501';end if;
 if p_action='takeover' then
  if t.state='human_owned' then
   if t.owner_id=a then return t.state;end if;
   raise exception 'Already assigned' using errcode='23514';
  end if;
  update proguard_private.mary_threads set state='human_owned',owner_id=a,updated_at=now() where id=t.id;
 else
  if t.state='review_only' then return t.state;end if;
  if t.owner_id is distinct from a and not public.can_review_mary(t.department_id,'answer_review') then raise exception 'Access denied' using errcode='42501';end if;
  update proguard_private.mary_threads set state='review_only',owner_id=null,updated_at=now() where id=t.id;
 end if;
 insert into proguard_private.mary_thread_events(thread_id,actor_id,action) values(t.id,a,p_action);
 return case when p_action='takeover' then 'human_owned' else 'review_only' end;
end; $$;
revoke all on function proguard_private.change_mary_thread(uuid,text) from public,anon,authenticated,service_role;
grant execute on function proguard_private.change_mary_thread(uuid,text) to authenticated;
create function public.change_mary_thread(p_id uuid,p_action text) returns text language sql security invoker set search_path='' as $$ select proguard_private.change_mary_thread(p_id,p_action); $$;
revoke all on function public.change_mary_thread(uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.change_mary_thread(uuid,text) to authenticated;
