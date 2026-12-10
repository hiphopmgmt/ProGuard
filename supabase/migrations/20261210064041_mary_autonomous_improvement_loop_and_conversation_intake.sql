create table proguard_private.mary_improvement_queue (
 department_id uuid not null references public.departments(id),
 kind text not null check(kind in ('catalog_empty','resource_empty','price_missing','sales_policy_missing','faq_authorization_missing','knowledge_gap','booking_demand','media_demand','handoff_sla','delivery_uncertain','stock_minimum','followup_overdue','document_expiry','maintenance_overdue','work_overdue','task_overdue')),
 occurrence_count bigint not null check(occurrence_count>=0),
 state text not null check(state in ('open','resolved')),
 first_seen timestamptz not null default clock_timestamp(),
 updated_at timestamptz not null default clock_timestamp(),
 revision bigint not null default 1,
 primary key(department_id,kind),
 check((state='resolved')=(occurrence_count=0))
);
alter table proguard_private.mary_improvement_queue enable row level security;
revoke all on proguard_private.mary_improvement_queue from public,anon,authenticated;
create table proguard_private.mary_improvement_events (
 id uuid primary key default gen_random_uuid(),department_id uuid not null references public.departments(id),kind text not null,revision bigint not null,occurrence_count bigint not null,recorded_at timestamptz not null default clock_timestamp(),unique(department_id,kind,revision)
);
alter table proguard_private.mary_improvement_events enable row level security;
revoke all on proguard_private.mary_improvement_events from public,anon,authenticated;
create table proguard_private.mary_improvement_runs (
 id uuid primary key default gen_random_uuid(),recorded_at timestamptz not null default clock_timestamp(),signals_changed integer not null,priority_escalated integer not null
);
alter table proguard_private.mary_improvement_runs enable row level security;
revoke all on proguard_private.mary_improvement_runs from public,anon,authenticated;
create or replace function proguard_private.mary_improvement_tick() returns jsonb language plpgsql set search_path to '' as $tick$
declare r record; old proguard_private.mary_improvement_queue%rowtype; n integer:=0; e integer:=0; h record;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Worker required' using errcode='42501'; end if;
 perform pg_advisory_xact_lock(hashtextextended('mary-improvement-tick',0));
 if exists(select 1 from proguard_private.mary_improvement_runs where recorded_at>clock_timestamp()-interval '5 minutes') then return jsonb_build_object('status','throttled');end if;
 for h in
  select h.id from proguard_private.mary_handoff_cases h
  join proguard_private.mary_threads t on t.id=h.thread_id and t.state='review_only'
  join proguard_private.meta_channel_accounts a on a.channel=t.channel and a.provider_account_id=t.account_ref and a.provider_recipient_id=t.recipient_ref and a.department_id=t.department_id and a.active
  where h.state='pending' and h.priority='attention' and h.created_at<now()-interval '30 minutes'
  order by h.created_at,h.id limit 100 for update of h skip locked
 loop
  update proguard_private.mary_handoff_cases set priority='priority',updated_at=clock_timestamp() where id=h.id and state='pending' and priority='attention';
  if found then insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(null,h.id,'mary_handoff_case','mary_auto_sla_escalated');e:=e+1;end if;
 end loop;
 for r in
 with candidates as (
  select d.id department_id,'catalog_empty'::text kind,1::bigint n from public.departments d where d.name in ('Marina','Aluguel de Embarcações','Pousada','Restaurante Laté 28','Eventos','Garagem Náutica','Zeladoria Náutica') and not exists(select 1 from proguard_private.services s where s.department_id=d.id and s.active)
  union all select d.id,'resource_empty',1::bigint from public.departments d where d.name in ('Aluguel de Embarcações','Pousada','Garagem Náutica') and not exists(select 1 from proguard_private.booking_resources b where b.department_id=d.id and b.active)
  union all select s.department_id,'price_missing',count(*) from proguard_private.services s where s.active and not exists(select 1 from proguard_private.service_prices p where p.service_id=s.id and p.valid_from<=now() and (p.valid_until is null or p.valid_until>now())) group by s.department_id
  union all select s.department_id,'sales_policy_missing',count(*) from proguard_private.services s where s.active and not exists(select 1 from proguard_private.mary_sales_policies p where p.service_id=s.id and p.enabled) group by s.department_id
  union all select k.department_id,'faq_authorization_missing',count(*) from public.mary_knowledge k where k.status='published' and k.audience='external_review' and proguard_private.mary_public_pilot_match(k.title,k.answer,null) and not exists(select 1 from proguard_private.mary_auto_faq_policy p join proguard_private.meta_channel_accounts a on a.setup_id=p.account_id and a.active and a.outbound_enabled and a.provider_recipient_id='1418409091364984' where p.knowledge_id=k.id and p.enabled and p.expires_at>now() and p.answer_hash=encode(sha256(convert_to(k.answer,'UTF8')),'hex')) group by k.department_id
  union all select h.department_id,'knowledge_gap',count(*) from proguard_private.mary_handoff_cases h where h.intent='unknown' and h.created_at>=now()-interval '7 days' and h.state in ('pending','owned') group by h.department_id
  union all select h.department_id,'booking_demand',count(*) from proguard_private.mary_handoff_cases h where h.intent='booking' and h.created_at>=now()-interval '7 days' and h.state in ('pending','owned') group by h.department_id
  union all select h.department_id,'media_demand',count(*) from proguard_private.mary_handoff_cases h where h.intent='media' and h.created_at>=now()-interval '7 days' and h.state in ('pending','owned') group by h.department_id
  union all select h.department_id,'handoff_sla',count(*) from proguard_private.mary_handoff_cases h where h.state='pending' and h.created_at<now()-interval '30 minutes' group by h.department_id
  union all select o.department_id,'delivery_uncertain',count(*) from proguard_private.meta_outbound o where o.status='uncertain' group by o.department_id
  union all select i.department_id,'stock_minimum',count(*) from public.inventory_items i where i.active and i.stock<=i.minimum_stock group by i.department_id
  union all select o.department_id,'followup_overdue',count(*) from public.sales_opportunities o where o.stage not in ('won','lost') and o.next_followup<(now() at time zone 'America/Fortaleza')::date group by o.department_id
  union all select d.department_id,'document_expiry',count(*) from public.business_documents d where d.status='approved' and d.expires_on<=(now() at time zone 'America/Fortaleza')::date+30 group by d.department_id
  union all select m.department_id,'maintenance_overdue',count(*) from public.maintenance_orders m where m.status in ('planned','in_progress') and m.planned_end<now() group by m.department_id
  union all select w.department_id,'work_overdue',count(*) from public.service_work_orders w where w.status in ('open','in_progress') and w.due_at<now() group by w.department_id
  union all select t.department_id,'task_overdue',count(*) from public.operational_tasks t where t.status in ('open','in_progress') and t.due_at<now() group by t.department_id
 )
 select coalesce(c.department_id,q.department_id) department_id,coalesce(c.kind,q.kind) kind,coalesce(c.n,0) n from candidates c full join proguard_private.mary_improvement_queue q on q.department_id=c.department_id and q.kind=c.kind
 loop
  select * into old from proguard_private.mary_improvement_queue where department_id=r.department_id and kind=r.kind for update;
  if not found then
   insert into proguard_private.mary_improvement_queue(department_id,kind,occurrence_count,state) values(r.department_id,r.kind,r.n,'open');
   insert into proguard_private.mary_improvement_events(department_id,kind,revision,occurrence_count) values(r.department_id,r.kind,1,r.n);n:=n+1;
  elsif old.occurrence_count<>r.n then
   update proguard_private.mary_improvement_queue set occurrence_count=r.n,state=case when r.n=0 then 'resolved' else 'open' end,revision=revision+1,updated_at=clock_timestamp() where department_id=r.department_id and kind=r.kind;
   insert into proguard_private.mary_improvement_events(department_id,kind,revision,occurrence_count) values(r.department_id,r.kind,old.revision+1,r.n);n:=n+1;
  end if;
 end loop;
 insert into proguard_private.mary_improvement_runs(signals_changed,priority_escalated) values(n,e);
 return jsonb_build_object('status','completed','signals_changed',n,'priority_escalated',e);
end;$tick$;
revoke all on function proguard_private.mary_improvement_tick() from public,anon,authenticated;
grant execute on function proguard_private.mary_improvement_tick() to service_role;
create or replace function proguard_private.mary_improvement_read() returns jsonb language plpgsql stable security definer set search_path to '' as $read$
begin
 if auth.uid() is null or not exists(select 1 from public.memberships m where m.user_id=auth.uid() and m.active) then raise exception 'Access denied' using errcode='42501';end if;
 return jsonb_build_object('as_of',now(),'signals',coalesce((select jsonb_agg(to_jsonb(x) order by x.department,x.kind) from (select d.name department,q.kind,q.occurrence_count,q.state,q.revision,q.updated_at from proguard_private.mary_improvement_queue q join public.departments d on d.id=q.department_id where public.can_access_crm(d.id) and (q.kind not in ('document_expiry','price_missing','sales_policy_missing','faq_authorization_missing') or public.can_manage_catalog(d.id)) order by q.updated_at desc limit 160)x),'[]'::jsonb));
end;$read$;
revoke all on function proguard_private.mary_improvement_read() from public,anon,service_role;
grant execute on function proguard_private.mary_improvement_read() to authenticated;
create or replace function public.mary_improvement_read() returns jsonb language sql stable set search_path to '' as $read$ select proguard_private.mary_improvement_read(); $read$;
revoke all on function public.mary_improvement_read() from public,anon,service_role;
grant execute on function public.mary_improvement_read() to authenticated;

CREATE OR REPLACE FUNCTION proguard_private.run_ops_tick(p_id uuid, p_source text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ declare v jsonb;n integer;e integer;c integer;l integer;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Service required' using errcode='42501';end if;
 if p_id is null or p_source is null or p_source not in ('worker','n8n') then raise exception 'Invalid run' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended('proguard-ops-tick',0));
 select result into v from proguard_private.ops_runs where id=p_id;if found then return v;end if;
 if exists(select 1 from proguard_private.ops_runs where created_at>clock_timestamp()-interval '30 seconds') then return jsonb_build_object('status','throttled');end if;
 e:=proguard_private.expire_booking_holds(100);
 update proguard_private.meta_outbound set status='uncertain',error_code='lease_expired',lease=null,lease_until=null where status='sending' and lease_until<=clock_timestamp();get diagnostics l=row_count;
 update proguard_private.meta_outbound set status='cancelled',error_code='queue_expired' where status in ('pending','queued') and expires_at<=clock_timestamp();get diagnostics c=row_count;
 n:=proguard_private.ops_scan();
 perform proguard_private.mary_improvement_tick();
 v:=jsonb_build_object('status','completed','expired_holds',e,'cancelled_messages',c,'uncertain_messages',l,'changed_alerts',n);
 insert into proguard_private.ops_runs(id,source,result) values(p_id,p_source,v);return v;
end; $function$
;

CREATE OR REPLACE FUNCTION proguard_private.mary_bounded_conversation_reply(p_kind text, p_text text, p_state text, p_intent text, p_reason text, p_draft text, p_handoff boolean)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
select case
 when p_state is distinct from 'review_only' then null
 when p_kind='text' and p_intent='greeting' and p_reason='recognized_greeting_pt' and lower(trim(coalesce(p_text,''))) ~ '^(oi|ol[aá]|bom dia|boa tarde|boa noite)[!.? ]*$' then 'Olá! Sou a Mary, assistente virtual da Marina ProGuard. Como posso ajudar? Posso falar sobre nossas experiências e serviços.'
 when p_kind='text' and p_intent='greeting' and p_reason='recognized_greeting_en' and lower(trim(coalesce(p_text,''))) ~ '^(hi|hello|good morning|good afternoon|good evening)[!.? ]*$' then 'Hello! I’m Mary, Marina ProGuard’s virtual assistant. How can I help you with our experiences and services?'
 when p_handoff and p_draft is null and p_kind='text' and p_intent='booking' and p_reason='availability_and_terms_require_verification' then 'Posso ajudar com sua reserva. Caso ainda não tenha informado, me diga qual experiência deseja, a data, o horário e quantas pessoas participarão. A solicitação foi registrada; disponibilidade e valores serão confirmados pela equipe.'
 when p_handoff and p_draft is null and p_intent='media' and p_reason='media_requires_review' then 'Recebi seu arquivo ou mídia. O atendimento foi registrado para revisão da equipe.'
 when p_handoff and p_draft is null and p_intent='customer_support' and p_reason='service_requires_qualified_review' then 'Recebi sua mensagem e registrei para análise da equipe. Se desejar, envie mais detalhes sobre o serviço que procura.'
 when p_handoff and p_draft is null and p_kind='text' and p_intent='unknown' and p_reason='insufficient_context_or_language' then 'Recebi sua mensagem. Para eu ajudar melhor, pode me dizer qual serviço ou experiência procura? Registrei a solicitação para análise da equipe.'
 else null end
$function$
;

CREATE OR REPLACE FUNCTION proguard_private.queue_mary_auto_faq(p_limit integer)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ 
declare r record;i uuid;n integer:=0;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Service required' using errcode='42501';end if;
 if p_limit is null or p_limit not between 1 and 20 then raise exception 'Invalid batch' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended('mary-auto-faq',0));
 for r in select d.inbox_id,d.thread_id,k.id knowledge_id,case when d.reason='approved_external_faq' then k.answer else proguard_private.mary_bounded_conversation_reply(q.message_kind,q.message_text,t.state,d.intent,d.reason,d.draft,exists(select 1 from proguard_private.mary_handoff_cases h where h.inbox_id=d.inbox_id and h.thread_id=t.id and h.department_id=t.department_id and h.state in ('pending','owned'))) end answer,k.created_by,p.approved_by,t.department_id,t.channel,t.account_ref,t.recipient_ref,t.sender_ref
 from proguard_private.mary_inbound_drafts d join proguard_private.mary_threads t on t.id=d.thread_id and t.state='review_only'
 join proguard_private.channel_inbox q on q.id=d.inbox_id and q.provider_event_at>now()-interval '10 minutes'
 join proguard_private.meta_channel_accounts a on a.channel=t.channel and a.provider_account_id=t.account_ref and a.provider_recipient_id=t.recipient_ref and a.department_id=t.department_id and a.active and a.outbound_enabled
 join proguard_private.mary_auto_faq_policy p on p.account_id=a.setup_id and (p.knowledge_id=d.knowledge_id or (d.knowledge_id is null and d.reason in ('recognized_greeting_pt','recognized_greeting_en','availability_and_terms_require_verification','media_requires_review','service_requires_qualified_review','insufficient_context_or_language') and a.channel='whatsapp' and a.provider_recipient_id='1418409091364984')) and p.enabled and p.expires_at>now()
 join public.mary_knowledge k on k.id=p.knowledge_id and k.status='published' and k.audience='external_review' and char_length(trim(k.answer)) between 1 and 1000 and p.answer_hash=encode(sha256(convert_to(k.answer,'UTF8')),'hex')
 where ((d.reason='approved_external_faq' and k.answer=d.draft) or (a.channel='whatsapp' and a.provider_account_id='1172289471849809' and a.provider_recipient_id='1418409091364984' and k.title='O que tem na Marina ProGuard?' and p.answer_hash='197d4469412a48f1ccad3888cfeaea269e6c6126d89d488cf74fcb08827c122a' and d.knowledge_id is null and proguard_private.mary_bounded_conversation_reply(q.message_kind,q.message_text,t.state,d.intent,d.reason,d.draft,exists(select 1 from proguard_private.mary_handoff_cases h where h.inbox_id=d.inbox_id and h.thread_id=t.id and h.department_id=t.department_id and h.state in ('pending','owned'))) is not null and not exists(select 1 from proguard_private.meta_outbound prev join proguard_private.mary_inbound_drafts prior on prior.inbox_id=prev.inbox_id and prior.reason=d.reason where prev.thread_id=t.id and prev.auto_knowledge_id=k.id and prev.approved_at>now()-interval '5 minutes' and prev.status in ('queued','sending','accepted','uncertain')))) and not exists(select 1 from proguard_private.meta_outbound o where o.inbox_id=d.inbox_id)
 order by q.provider_event_at,d.inbox_id limit p_limit
 loop
 if not proguard_private.meta_allowed(r.thread_id,'text',null) then continue;end if;
 insert into proguard_private.meta_outbound(thread_id,inbox_id,department_id,channel,account_ref,recipient_ref,sender_ref,kind,body,status,request_key,created_by,approved_by,approved_at,auto_knowledge_id,expires_at)
 values(r.thread_id,r.inbox_id,r.department_id,r.channel,r.account_ref,r.recipient_ref,r.sender_ref,'text',r.answer,'queued',gen_random_uuid(),r.created_by,r.approved_by,clock_timestamp(),r.knowledge_id,clock_timestamp()+interval '5 minutes') on conflict do nothing returning id into i;
 if i is null then continue;end if;
 if not proguard_private.mary_auto_eligible(i) then update proguard_private.meta_outbound set status='cancelled',error_code='auto_ineligible' where id=i;
 else n:=n+1;end if;
 insert into proguard_private.meta_send_audit(outbound_id,operation) values(i,'auto_reply_evaluated');
 end loop;return n;
end; $function$
;
