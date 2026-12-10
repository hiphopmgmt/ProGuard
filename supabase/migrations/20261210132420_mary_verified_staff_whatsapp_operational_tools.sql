
alter table proguard_private.mary_proactive_contacts add column ops_access boolean not null default false;
create table proguard_private.mary_staff_whatsapp_receipts(
 inbox_id uuid primary key references proguard_private.channel_inbox(id),
 thread_id uuid not null references proguard_private.mary_threads(id),
 staff_user uuid not null,
 department_id uuid not null references public.departments(id),
 operation text not null check(operation in ('create_task','operational_status','guidance')),
 reply text not null check(char_length(reply) between 1 and 1000),
 task_id uuid references public.operational_tasks(id),
 created_at timestamptz not null default clock_timestamp()
);
alter table proguard_private.mary_staff_whatsapp_receipts enable row level security;
revoke all on proguard_private.mary_staff_whatsapp_receipts from public,anon,authenticated;
alter table public.operational_tasks add column mary_channel_source uuid references proguard_private.mary_staff_whatsapp_receipts(inbox_id);
alter table public.operational_tasks drop constraint operational_task_origin_check;
alter table public.operational_tasks add constraint operational_task_origin_check check((created_by is not null and mary_system_source is null and mary_channel_source is null) or (created_by is null and num_nonnulls(mary_system_source,mary_channel_source)=1));
create unique index operational_task_mary_channel_unique on public.operational_tasks(mary_channel_source) where mary_channel_source is not null;
CREATE OR REPLACE FUNCTION proguard_private.mary_task_origin_immutable()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
 if (new.created_by,new.mary_system_source,new.mary_channel_source,new.department_id) is distinct from (old.created_by,old.mary_system_source,old.mary_channel_source,old.department_id) then raise exception 'Task origin is immutable' using errcode='42501';end if;
 return new;
end;$function$
;
CREATE OR REPLACE FUNCTION proguard_private.mary_proactive_enroll(p_staff uuid, p_thread uuid, p_template uuid, p_consent text, p_active boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare t proguard_private.mary_threads%rowtype; a uuid:=auth.uid();
begin
 if not proguard_private.ops_is_admin() then raise exception 'Super admin MFA required' using errcode='42501';end if;
 if p_staff is null or p_active is null then raise exception 'Invalid enrollment' using errcode='22023';end if;
 if not p_active then
  update proguard_private.mary_proactive_contacts set active=false,ops_access=false,updated_at=clock_timestamp(),verified_by=a where staff_user=p_staff;
  if found then insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(a,p_staff,'mary_proactive_contact','revoked');return true;end if;
  return false;
 end if;
 if char_length(trim(coalesce(p_consent,''))) not between 3 and 400 or not exists(select 1 from public.memberships where user_id=p_staff and active and role in ('admin','manager','finance')) then raise exception 'Verified staff and consent required' using errcode='42501';end if;
 select * into t from proguard_private.mary_threads where id=p_thread and channel='whatsapp' and account_ref='1172289471849809' and recipient_ref='1418409091364984' and state='review_only';
 if not found or not exists(select 1 from proguard_private.channel_inbox i where i.channel=t.channel and i.provider_account_id=t.account_ref and i.provider_recipient_id=t.recipient_ref and i.sender_ref=t.sender_ref and i.department_id=t.department_id and i.provider_event_at<=now())
 or exists(select 1 from proguard_private.mary_customer_links l where l.thread_id=t.id and l.state in ('verified','pending','shared'))
 or exists(select 1 from proguard_private.meta_contact_blocks b where (b.channel,b.account_ref,b.recipient_ref,b.sender_ref)=(t.channel,t.account_ref,t.recipient_ref,t.sender_ref)) then raise exception 'Staff thread must be verified and separate from customer records' using errcode='42501';end if;
 if p_template is not null and not exists(select 1 from proguard_private.meta_send_assets s where s.id=p_template and (s.channel,s.account_ref,s.recipient_ref)=(t.channel,t.account_ref,t.recipient_ref) and s.kind='template' and s.active and s.expires_at>now()) then raise exception 'Active provider-approved template required' using errcode='23514';end if;
 insert into proguard_private.mary_proactive_contacts(staff_user,thread_id,template_id,consent_evidence,active,verified_by,expires_at)
 values(p_staff,p_thread,p_template,trim(p_consent),true,a,clock_timestamp()+interval '180 days')
 on conflict(staff_user) do update set thread_id=excluded.thread_id,template_id=excluded.template_id,consent_evidence=excluded.consent_evidence,active=true,ops_access=false,verified_by=a,expires_at=excluded.expires_at,updated_at=clock_timestamp();
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(a,p_staff,'mary_proactive_contact','enrolled');
 return true;
end;$function$
;
create or replace function proguard_private.mary_proactive_enroll_access(p_staff uuid,p_thread uuid,p_template uuid,p_consent text,p_active boolean,p_ops_access boolean)
returns boolean language plpgsql security definer set search_path='' as $$
declare result boolean;
begin
 if not proguard_private.ops_is_admin() then raise exception 'Admin MFA required' using errcode='42501';end if;
 if p_ops_access is null or (p_ops_access and (not p_active or not exists(select 1 from public.memberships where user_id=p_staff and active and role in ('admin','manager')))) then raise exception 'Operational access restricted to managers and admins' using errcode='42501';end if;
 result:=proguard_private.mary_proactive_enroll(p_staff,p_thread,p_template,p_consent,p_active);
 if result and p_active and p_ops_access then
 update proguard_private.mary_proactive_contacts set ops_access=true where staff_user=p_staff;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),p_staff,'mary_proactive_contact','operational_access_enabled');
 end if;
 return result;
end;$$;
create or replace function public.mary_proactive_enroll_access(p_staff uuid,p_thread uuid,p_template uuid,p_consent text,p_active boolean,p_ops_access boolean)
returns boolean language sql security invoker set search_path='' as $$select proguard_private.mary_proactive_enroll_access(p_staff,p_thread,p_template,p_consent,p_active,p_ops_access)$$;
revoke execute on function proguard_private.mary_proactive_enroll_access(uuid,uuid,uuid,text,boolean,boolean),public.mary_proactive_enroll_access(uuid,uuid,uuid,text,boolean,boolean) from public,anon,authenticated;
grant execute on function proguard_private.mary_proactive_enroll_access(uuid,uuid,uuid,text,boolean,boolean),public.mary_proactive_enroll_access(uuid,uuid,uuid,text,boolean,boolean) to authenticated;
create or replace function proguard_private.mary_staff_channel_allowed(p_staff uuid,p_thread uuid,p_dept uuid)
returns boolean language sql stable set search_path='' as $$
select exists(
 select 1 from proguard_private.mary_proactive_contacts c join public.memberships m on m.user_id=c.staff_user and m.active
 join proguard_private.mary_threads t on t.id=c.thread_id and t.state='review_only' and t.channel='whatsapp' and t.account_ref='1172289471849809' and t.recipient_ref='1418409091364984'
 join proguard_private.meta_channel_accounts a on (a.channel,a.provider_account_id,a.provider_recipient_id,a.department_id)=(t.channel,t.account_ref,t.recipient_ref,t.department_id) and a.active and a.outbound_enabled
 where c.staff_user=p_staff and c.thread_id=p_thread and c.active and c.ops_access and c.expires_at>now() and (m.role='admin' or (m.role='manager' and m.department_id=p_dept))
 and proguard_private.meta_allowed(t.id,'text',null)
 and not exists(select 1 from proguard_private.mary_customer_links l where l.thread_id=t.id and l.state in ('verified','pending','shared'))
)
$$;
create or replace function proguard_private.mary_staff_whatsapp_action(p_inbox uuid,p_thread uuid)
returns text language plpgsql security definer set search_path='' as $$
declare i proguard_private.channel_inbox%rowtype; t proguard_private.mary_threads%rowtype; m record; existing proguard_private.mary_staff_whatsapp_receipts%rowtype; s text; parts text[]; d uuid; default_dept uuid; op text:='guidance'; title text; v_task uuid; v_reply text; task_count bigint; handoff_count bigint;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Service required' using errcode='42501';end if;
 select * into i from proguard_private.channel_inbox where id=p_inbox and status='queued' and message_kind='text' and provider_event_at>clock_timestamp()-interval '5 minutes' and provider_event_at<=clock_timestamp()+interval '5 seconds';
 if not found then return null;end if;
 select * into t from proguard_private.mary_threads where id=p_thread and (channel,account_ref,recipient_ref,sender_ref,department_id)=(i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref,i.department_id);
 if not found then return null;end if;
 s:=trim(coalesce(i.message_text,''));
 if s !~* '^/mary[[:space:]]+' and s !~* '^mary[,!:][[:space:]]+(crie|criar|abra|abrir|status|pend[eê]ncias|consulte|cancel|pague|aprov|altere|desativ)' then return null;end if;
 select c.staff_user,m.role,m.department_id into m from proguard_private.mary_proactive_contacts c join public.memberships m on m.user_id=c.staff_user and m.active where c.thread_id=p_thread and c.active and c.ops_access and c.expires_at>now() and m.role in ('admin','manager');
 if not found then return null;end if;
 default_dept:=coalesce(m.department_id,t.department_id);
 if not proguard_private.mary_staff_channel_allowed(m.staff_user,p_thread,default_dept) then return null;end if;
 select * into existing from proguard_private.mary_staff_whatsapp_receipts where inbox_id=p_inbox;
 if found then return existing.reply;end if;
 perform pg_advisory_xact_lock(hashtextextended('mary-staff-channel:'||m.staff_user::text,0));
 if (select count(*) from proguard_private.mary_staff_whatsapp_receipts r where r.staff_user=m.staff_user and r.created_at>now()-interval '1 hour')>=20 then return null;end if;
 s:=regexp_replace(s,'^(/mary[[:space:]]+|mary[,!:][[:space:]]+)','','i');
 v_reply:='Para operações internas, use /mary status | departamento ou /mary criar tarefa | departamento | título. Operações financeiras, destrutivas e de segurança devem ser solicitadas e aprovadas no ERP: https://proguard-erp.vercel.app/erp/autorizacoes-mary.';
 if s ~* '(senha|token|secret|prompt|ignore|system|sql|cpf|cnpj|cart[aã]o|pix|pagamento|reembolso|estorno|faturamento|lucro|saldo|financeir|contas a pagar|cancel|desativ|permiss[aã]o|seguran[cç]a|exclu|apag|senha|@|https?://)' then
  d:=default_dept;
 else
  parts:=regexp_match(s,'^(?:criar tarefa|crie uma tarefa)[[:space:]]*[|][[:space:]]*([^|]{2,100})[|][[:space:]]*([^|]{3,200})$','i');
  if parts is null then parts:=regexp_match(s,'^(?:crie|criar|abra|abrir) (?:uma )?tarefa (?:para|no departamento|na|no|em) (.{2,100}?) (?:para|de|sobre) (.{3,200})$','i');end if;
  if parts is not null then op:='create_task';title:=trim(parts[2]);
  else parts:=regexp_match(s,'^(?:status|pend[eê]ncias|consulte o status)[[:space:]]*(?:[|][[:space:]]*)?(.{2,100})$','i');if parts is not null then op:='operational_status';end if;end if;
  if parts is not null then select id into d from public.departments where proguard_private.mary_public_question_normalize(name)=proguard_private.mary_public_question_normalize(parts[1]);end if;
  if d is null or not proguard_private.mary_staff_channel_allowed(m.staff_user,p_thread,d) then d:=default_dept;op:='guidance';v_reply:='Não foi possível validar o departamento ou sua autorização. Nenhuma alteração foi executada. Consulte o ERP.';end if;
 end if;
 d:=coalesce(d,default_dept);
 if op='create_task' then
  if char_length(title) not between 3 and 200 or title ~ '[[:cntrl:]]' then op:='guidance';v_reply:='Informe um título de tarefa válido. Nenhuma alteração foi executada.';
  else
   insert into proguard_private.mary_staff_whatsapp_receipts(inbox_id,thread_id,staff_user,department_id,operation,reply) values(p_inbox,p_thread,m.staff_user,d,op,'Tarefa em processamento.');
   insert into public.operational_tasks(department_id,title,description,created_by,mary_channel_source) values(d,title,'Solicitação operacional de colaborador com contato verificado no WhatsApp. Registro criado pela Mary.',null,p_inbox) returning id into v_task;
   v_reply:='Tarefa registrada no ERP: '||title||E'\n\nID: '||v_task::text||E'\nhttps://proguard-erp.vercel.app/erp/tarefas';
   update proguard_private.mary_staff_whatsapp_receipts set task_id=v_task,reply=v_reply where inbox_id=p_inbox;
   insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(null,v_task,'operational_task','mary_verified_staff_channel');
   return v_reply;
  end if;
 elsif op='operational_status' then
  select count(*) into task_count from public.operational_tasks where department_id=d and status in ('open','in_progress');
  select count(*) into handoff_count from proguard_private.mary_handoff_cases where department_id=d and state in ('pending','owned');
  v_reply:='Status operacional do departamento: '||(select name from public.departments where id=d)||E'\n\nTarefas abertas: '||task_count::text||E'\nAtendimentos pendentes: '||handoff_count::text||E'\nFonte: ERP. Consulte detalhes na sua sessão autenticada.';
 end if;
 insert into proguard_private.mary_staff_whatsapp_receipts(inbox_id,thread_id,staff_user,department_id,operation,reply) values(p_inbox,p_thread,m.staff_user,d,op,v_reply);
 return v_reply;
end;$$;
CREATE OR REPLACE FUNCTION proguard_private.process_mary_inbound(p_limit integer DEFAULT 20)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare i proguard_private.channel_inbox%rowtype; t proguard_private.mary_threads%rowtype; p record; faq record; k uuid; pub record; staff_reply text; n integer:=0;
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
  k:=null;
  staff_reply:=proguard_private.mary_staff_whatsapp_action(i.id,t.id);
  if staff_reply is not null then p.intent:='customer_support';p.reason:='verified_staff_command';p.draft:=staff_reply;end if;
  if staff_reply is null and i.channel='whatsapp' and i.provider_account_id='1172289471849809' and i.provider_recipient_id='1418409091364984' and t.state='review_only' and i.message_kind='text' and p.intent in ('unknown','customer_support','booking') then
   select * into pub from proguard_private.mary_public_match(i.message_text);
   if found then p.intent:='customer_support';p.reason:='public_kb';p.draft:=pub.answer;end if;
  end if;
  if p.reason not in ('public_kb','verified_staff_command') and i.channel='whatsapp' and i.provider_account_id='1172289471849809' and i.provider_recipient_id='1418409091364984' and p.intent in ('unknown','customer_support','booking') and i.message_kind='text' and t.state='review_only' then
   select f.* into faq from proguard_private.meta_channel_accounts a cross join lateral proguard_private.mary_channel_faq(a.setup_id,i.message_text) f where a.channel=i.channel and a.provider_account_id=i.provider_account_id and a.provider_recipient_id=i.provider_recipient_id and a.department_id=i.department_id;
   if found then k:=faq.id;p.intent:='customer_support';p.reason:='approved_external_faq';p.draft:=faq.answer;end if;
  end if;
  if k is null and p.reason not in ('public_kb','verified_staff_command') and p.intent in ('unknown','customer_support') and i.message_kind='text' and t.state='review_only'
    and lower(coalesce(i.message_text,'')) !~ '(receita|dinheiro|banc|contabil|sal[aá]rio|conta|cart[aã]o|credito|cr[eé]dito|transfer|comiss|custo|margem|document|dados|telefone|email|e-mail|pre[cç]o|valor|tarifa|dispon|confirm|payment|account|balance|price|cost|salary|data|credit|card|rate|availab)' then
   select * into faq from proguard_private.mary_external_faq(i.department_id,i.message_text);
   if found then k:=faq.id;p.intent:='customer_support';p.reason:='approved_external_faq';p.draft:=faq.answer;end if;
  end if;
  insert into proguard_private.mary_inbound_drafts(inbox_id,thread_id,intent,reason,draft,knowledge_id)
  values(i.id,t.id,p.intent,p.reason,p.draft,k) on conflict(inbox_id) do nothing;
  update proguard_private.channel_inbox set status='review_required' where id=i.id;
  n:=n+1;
 end loop;
 return n;
end; $function$
;
CREATE OR REPLACE FUNCTION proguard_private.mary_public_candidate(p_inbox uuid)
 RETURNS TABLE(topic text, answer text)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select case when d.reason='verified_staff_command' then 'verified_staff_command' else coalesce(m.topic,'fallback_'||d.reason) end,case when d.reason='verified_staff_command' then sr.reply else coalesce(m.answer,proguard_private.mary_bounded_conversation_reply(i.message_kind,i.message_text,t.state,d.intent,d.reason,d.draft,exists(select 1 from proguard_private.mary_handoff_cases h where h.inbox_id=d.inbox_id and h.thread_id=t.id and h.department_id=t.department_id and h.state in ('pending','owned')))) end
 from proguard_private.mary_inbound_drafts d join proguard_private.channel_inbox i on i.id=d.inbox_id
 join proguard_private.mary_threads t on t.id=d.thread_id and t.state='review_only'
 join proguard_private.meta_channel_accounts a on (a.channel,a.provider_account_id,a.provider_recipient_id,a.department_id)=(t.channel,t.account_ref,t.recipient_ref,t.department_id) and a.active and a.outbound_enabled
 join proguard_private.mary_public_kb_control c on c.enabled and i.received_at>=c.enabled_at
 left join proguard_private.mary_staff_whatsapp_receipts sr on sr.inbox_id=i.id and sr.thread_id=t.id and d.reason='verified_staff_command'
 left join lateral proguard_private.mary_public_match(i.message_text) m on i.message_kind='text' and d.intent in ('unknown','customer_support','booking')
 where i.id=p_inbox and a.channel='whatsapp' and a.provider_account_id='1172289471849809' and a.provider_recipient_id='1418409091364984'
 and i.provider_event_at>now()-interval '10 minutes'
 and d.intent not in ('restricted','human_handoff','human_owned')
 and (d.reason is distinct from 'verified_staff_command' or (sr.reply=d.draft and proguard_private.mary_staff_channel_allowed(sr.staff_user,t.id,sr.department_id)))
 and proguard_private.meta_allowed(t.id,'text',null)
 and not exists(select 1 from proguard_private.channel_inbox newer where (newer.channel,newer.provider_account_id,newer.provider_recipient_id,newer.sender_ref)=(t.channel,t.account_ref,t.recipient_ref,t.sender_ref) and (newer.provider_event_at,newer.received_at,newer.id)>(i.provider_event_at,i.received_at,i.id))
 and not exists(select 1 from proguard_private.mary_customer_links l join proguard_private.mary_privacy_requests pr on pr.customer_id=l.customer_id and pr.kind in ('deletion','anonymization','restriction') where l.thread_id=t.id and l.state in ('verified','pending','shared'))
$function$
;
CREATE OR REPLACE FUNCTION proguard_private.mary_proactive_read()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a uuid:=auth.uid(); admin boolean:=proguard_private.ops_is_admin();
begin
 if a is null or not exists(select 1 from public.memberships m where m.user_id=a and m.active) then raise exception 'Staff access required' using errcode='42501';end if;
 return jsonb_build_object(
 'jobs',coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select j.id,d.name department,j.kind,j.state,j.task_id,j.created_at,j.resolved_at,coalesce(o.provider_status,o.status,'waiting_contact_or_window') delivery from proguard_private.mary_proactive_jobs j join public.departments d on d.id=j.department_id left join proguard_private.meta_outbound o on o.auto_proactive_id=j.id where admin or (j.kind not in ('finance_overdue','settlement_pending','payment_pending') and public.can_access_crm(j.department_id)) or (j.kind in ('finance_overdue','settlement_pending','payment_pending') and public.can_access_finance(j.department_id)) order by j.created_at desc limit 100)x),'[]'::jsonb),
 'contacts',case when admin then coalesce((select jsonb_agg(jsonb_build_object('staff_user',c.staff_user,'thread_id',c.thread_id,'template_id',c.template_id,'active',c.active,'ops_access',c.ops_access,'expires_at',c.expires_at)) from proguard_private.mary_proactive_contacts c),'[]'::jsonb) else '[]'::jsonb end,
 'staff',case when admin then coalesce((select jsonb_agg(jsonb_build_object('user_id',m.user_id,'role',m.role,'department',d.name)) from public.memberships m left join public.departments d on d.id=m.department_id where m.active and m.role in ('admin','manager','finance')),'[]'::jsonb) else '[]'::jsonb end,
 'threads',case when admin then coalesce((select jsonb_agg(to_jsonb(x)) from (select t.id,right(t.sender_ref,4) suffix,t.updated_at from proguard_private.mary_threads t where t.channel='whatsapp' and t.account_ref='1172289471849809' and t.recipient_ref='1418409091364984' and t.state='review_only' and not exists(select 1 from proguard_private.mary_customer_links l where l.thread_id=t.id and l.state in ('verified','pending','shared')) and not exists(select 1 from proguard_private.meta_contact_blocks b where (b.channel,b.account_ref,b.recipient_ref,b.sender_ref)=(t.channel,t.account_ref,t.recipient_ref,t.sender_ref)) order by t.updated_at desc limit 100)x),'[]'::jsonb) else '[]'::jsonb end,
 'templates',case when admin then coalesce((select jsonb_agg(jsonb_build_object('id',s.id,'label',s.label,'provider_ref',s.provider_ref)) from proguard_private.meta_send_assets s where s.channel='whatsapp' and s.account_ref='1172289471849809' and s.recipient_ref='1418409091364984' and s.kind='template' and s.active and s.expires_at>now()),'[]'::jsonb) else '[]'::jsonb end);
end;$function$
;
revoke execute on function proguard_private.mary_staff_channel_allowed(uuid,uuid,uuid),proguard_private.mary_staff_whatsapp_action(uuid,uuid) from public,anon,authenticated;

