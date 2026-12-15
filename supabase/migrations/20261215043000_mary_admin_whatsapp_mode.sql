-- /adm opens ERP support mode only for an administrator whose WhatsApp number
-- was registered in the ERP. Any other number is refused. Groups never enter the mode.

create table proguard_private.mary_admin_whatsapp(
 user_id uuid primary key references auth.users(id),
 phone_digits text not null unique check(phone_digits ~ '^[0-9]{10,15}$'),
 active boolean not null default true,
 evidence text not null check(char_length(evidence) between 3 and 400),
 registered_by uuid not null,
 updated_at timestamptz not null default clock_timestamp()
);
alter table proguard_private.mary_admin_whatsapp enable row level security;
revoke all on proguard_private.mary_admin_whatsapp from public,anon,authenticated;

create table proguard_private.mary_admin_sessions(
 thread_id uuid primary key references proguard_private.mary_threads(id),
 staff_user uuid not null,
 active boolean not null,
 updated_at timestamptz not null default clock_timestamp()
);
alter table proguard_private.mary_admin_sessions enable row level security;
revoke all on proguard_private.mary_admin_sessions from public,anon,authenticated;

create table proguard_private.mary_admin_notices(
 inbox_id uuid primary key references proguard_private.channel_inbox(id),
 reply text not null check(char_length(reply) between 1 and 500)
);
alter table proguard_private.mary_admin_notices enable row level security;
revoke all on proguard_private.mary_admin_notices from public,anon,authenticated;

create function proguard_private.mary_admin_notice(p_inbox uuid,p_reply text) returns text
language plpgsql security definer set search_path='' as $$
begin
 insert into proguard_private.mary_admin_notices(inbox_id,reply) values(p_inbox,p_reply) on conflict(inbox_id) do nothing;
 return p_reply;
end; $$;
revoke all on function proguard_private.mary_admin_notice(uuid,text) from public,anon,authenticated;

create function proguard_private.mary_admin_command(p_inbox uuid,p_thread uuid) returns text
language plpgsql security definer set search_path='' as $$
declare i proguard_private.channel_inbox%rowtype; t proguard_private.mary_threads%rowtype; s text; digits text; n integer; admin_id uuid; registrar uuid; denial text:='Não autorizei o modo admin. Esse número não está cadastrado no ERP.'; welcome text:='Bem-vindo. Eu sou a Mary, do suporte. Pode falar comigo como falaria com uma pessoa da equipe: eu consulto o ERP e registro o que você pedir, perguntando só o que faltar. Para encerrar, envie /sair.';
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Service required' using errcode='42501';end if;
 select * into i from proguard_private.channel_inbox where id=p_inbox and status='queued' and message_kind in ('text','audio');
 if not found then return null;end if;
 if i.message_kind='audio' then i.message_text:=proguard_private.mary_audio_text(i.id);end if;
 s:=trim(coalesce(i.message_text,''));
 if s !~ '^/(adm|sair)[[:space:]]*$' then return null;end if;
 select * into t from proguard_private.mary_threads where id=p_thread and (channel,account_ref,recipient_ref,sender_ref,department_id)=(i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref,i.department_id);
 if not found then return null;end if;
 if i.group_ref is not null then return proguard_private.mary_admin_notice(i.id,'O modo admin só abre numa conversa particular.');end if;
 digits:=regexp_replace(t.sender_ref,'[^0-9]','','g');
 if s ~ '^/sair[[:space:]]*$' then
  if exists(select 1 from proguard_private.mary_admin_sessions sess join proguard_private.mary_admin_whatsapp w on w.user_id=sess.staff_user and w.active and w.phone_digits=digits join public.memberships m on m.user_id=sess.staff_user and m.active and m.role='admin' where sess.thread_id=t.id and sess.active) then
   update proguard_private.mary_admin_sessions set active=false,updated_at=clock_timestamp() where thread_id=t.id;
   return proguard_private.mary_admin_notice(i.id,'Atendimento encerrado. Quando quiser voltar, envie /adm.');
  end if;
  return proguard_private.mary_admin_notice(i.id,'Não há atendimento de admin aberto neste número.');
 end if;
 select count(*),min(w.user_id::text)::uuid,min(w.registered_by::text)::uuid into n,admin_id,registrar
 from proguard_private.mary_admin_whatsapp w join public.memberships m on m.user_id=w.user_id and m.active and m.role='admin'
 where w.active and w.phone_digits=digits;
 if n<>1 or t.channel<>'whatsapp' or t.account_ref<>'1172289471849809' or t.recipient_ref<>'1418409091364984' or t.state<>'review_only'
  or exists(select 1 from proguard_private.mary_customer_links l where l.thread_id=t.id and l.state in ('verified','pending','shared'))
  or exists(select 1 from proguard_private.meta_contact_blocks b where (b.channel,b.account_ref,b.recipient_ref,b.sender_ref)=(t.channel,t.account_ref,t.recipient_ref,t.sender_ref))
  or exists(select 1 from proguard_private.mary_proactive_contacts c where c.thread_id=t.id and c.staff_user<>admin_id) then
  return proguard_private.mary_admin_notice(i.id,denial);
 end if;
 begin
  insert into proguard_private.mary_proactive_contacts(staff_user,thread_id,consent_evidence,template_id,active,verified_by,expires_at,ops_access)
  values(admin_id,t.id,'Ativado por /adm com o número cadastrado no ERP.',null,true,registrar,clock_timestamp()+interval '180 days',true)
  on conflict(staff_user) do update set thread_id=excluded.thread_id,active=true,ops_access=true,expires_at=greatest(proguard_private.mary_proactive_contacts.expires_at,excluded.expires_at),verified_by=excluded.verified_by,updated_at=clock_timestamp();
 exception when unique_violation then
  return proguard_private.mary_admin_notice(i.id,denial);
 end;
 insert into proguard_private.mary_admin_sessions(thread_id,staff_user,active,updated_at) values(t.id,admin_id,true,clock_timestamp())
 on conflict(thread_id) do update set staff_user=excluded.staff_user,active=true,updated_at=clock_timestamp();
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(registrar,admin_id,'mary_admin_whatsapp','admin_mode_started');
 return proguard_private.mary_admin_notice(i.id,welcome);
end; $$;
revoke all on function proguard_private.mary_admin_command(uuid,uuid) from public,anon,authenticated;

create function proguard_private.admin_register_mary_admin_phone(p_user uuid,p_phone text,p_evidence text,p_active boolean) returns boolean
language plpgsql security definer set search_path='' as $$
declare digits text; a uuid:=auth.uid();
begin
 if not proguard_private.ops_is_admin() then raise exception 'Admin MFA required' using errcode='42501';end if;
 digits:=regexp_replace(coalesce(p_phone,''),'[^0-9]','','g');
 if p_user is null or p_active is null or digits !~ '^[0-9]{10,15}$' or char_length(trim(coalesce(p_evidence,''))) not between 3 and 400 then raise exception 'Invalid admin number' using errcode='22023';end if;
 if not exists(select 1 from public.memberships m where m.user_id=p_user and m.active and m.role='admin') then raise exception 'Active admin required' using errcode='42501';end if;
 insert into proguard_private.mary_admin_whatsapp(user_id,phone_digits,active,evidence,registered_by)
 values(p_user,digits,p_active,trim(p_evidence),a)
 on conflict(user_id) do update set phone_digits=excluded.phone_digits,active=excluded.active,evidence=excluded.evidence,registered_by=a,updated_at=clock_timestamp();
 if not p_active then update proguard_private.mary_admin_sessions set active=false,updated_at=clock_timestamp() where staff_user=p_user and active;end if;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(a,p_user,'mary_admin_whatsapp',case when p_active then 'phone_registered' else 'phone_disabled' end);
 return true;
end; $$;

create function proguard_private.admin_mary_admin_phones_read() returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if not proguard_private.ops_is_admin() then raise exception 'Admin MFA required' using errcode='42501';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('user_id',w.user_id,'suffix',right(w.phone_digits,4),'active',w.active) order by w.updated_at desc) from proguard_private.mary_admin_whatsapp w),'[]'::jsonb);
end; $$;

create function public.admin_register_mary_admin_phone(p_user uuid,p_phone text,p_evidence text,p_active boolean) returns boolean
language sql security invoker set search_path='' as $$ select proguard_private.admin_register_mary_admin_phone(p_user,p_phone,p_evidence,p_active) $$;
create function public.admin_mary_admin_phones_read() returns jsonb
language sql security invoker set search_path='' as $$ select proguard_private.admin_mary_admin_phones_read() $$;
revoke all on function proguard_private.admin_register_mary_admin_phone(uuid,text,text,boolean),proguard_private.admin_mary_admin_phones_read(),public.admin_register_mary_admin_phone(uuid,text,text,boolean),public.admin_mary_admin_phones_read() from public,anon,authenticated;
grant execute on function proguard_private.admin_register_mary_admin_phone(uuid,text,text,boolean),proguard_private.admin_mary_admin_phones_read(),public.admin_register_mary_admin_phone(uuid,text,text,boolean),public.admin_mary_admin_phones_read() to authenticated;

CREATE OR REPLACE FUNCTION proguard_private.mary_staff_whatsapp_action(p_inbox uuid, p_thread uuid)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare i proguard_private.channel_inbox%rowtype; t proguard_private.mary_threads%rowtype; m record; existing proguard_private.mary_staff_whatsapp_receipts%rowtype; s text; norm text; parts text[]; d uuid; dname text; title text; v_task uuid; v_reply text; task_count bigint; handoff_count bigint; nautical record; dlg proguard_private.mary_staff_dialogs%rowtype; place text; gkind text; op text; nmatch integer; one_dept uuid; one_name text; admin_reply text;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Service required' using errcode='42501';end if;
 select * into i from proguard_private.channel_inbox where id=p_inbox and status='queued' and message_kind in ('text','audio') and provider_event_at>clock_timestamp()-interval '5 minutes' and provider_event_at<=clock_timestamp()+interval '5 seconds';
 if not found then return null;end if;
 if i.message_kind='audio' then i.message_text:=proguard_private.mary_audio_text(i.id); if i.message_text is null then return null;end if;end if;
 select * into t from proguard_private.mary_threads where id=p_thread and (channel,account_ref,recipient_ref,sender_ref,department_id)=(i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref,i.department_id);
 if not found then return null;end if;
 admin_reply:=proguard_private.mary_admin_command(p_inbox,p_thread);
 if admin_reply is not null then return admin_reply;end if;
 if i.group_ref is not null then
  select kind into gkind from proguard_private.mary_whatsapp_groups g where g.channel=i.channel and g.account_ref=i.provider_account_id and g.recipient_ref=i.provider_recipient_id and g.group_ref=i.group_ref and g.active;
  if gkind is distinct from 'operations' then return null;end if;
 end if;
 select c.staff_user,mem.role,mem.department_id into m from proguard_private.mary_proactive_contacts c join public.memberships mem on mem.user_id=c.staff_user and mem.active where c.thread_id=p_thread and c.active and c.ops_access and c.expires_at>now() and mem.role in ('admin','manager');
 if not found then return null;end if;
 if not proguard_private.mary_staff_channel_allowed(m.staff_user,p_thread,coalesce(m.department_id,t.department_id)) then return null;end if;
 if m.role='admin' and not exists(select 1 from proguard_private.mary_admin_sessions sess join proguard_private.mary_admin_whatsapp w on w.user_id=sess.staff_user and w.active and w.phone_digits=regexp_replace(t.sender_ref,'[^0-9]','','g') join public.memberships am on am.user_id=sess.staff_user and am.active and am.role='admin' where sess.thread_id=t.id and sess.staff_user=m.staff_user and sess.active and sess.updated_at>clock_timestamp()-interval '12 hours') then return null;end if;
 if m.role='admin' then update proguard_private.mary_admin_sessions set updated_at=clock_timestamp() where thread_id=t.id and staff_user=m.staff_user and active;end if;
 select * into existing from proguard_private.mary_staff_whatsapp_receipts where inbox_id=p_inbox;
 if found then return existing.reply;end if;
 perform pg_advisory_xact_lock(hashtextextended('mary-staff-channel:'||m.staff_user::text,0));
 select * into existing from proguard_private.mary_staff_whatsapp_receipts where inbox_id=p_inbox;
 if found then return existing.reply;end if;
 if (select count(*) from proguard_private.mary_staff_whatsapp_receipts r where r.staff_user=m.staff_user and r.created_at>now()-interval '1 hour')>=20 then return null;end if;
 s:=trim(coalesce(i.message_text,''));
 place:=case when i.group_ref is not null then 'g:'||i.group_ref else 't:'||t.id::text end;
 delete from proguard_private.mary_staff_dialogs where staff_user=m.staff_user and place_key=place and updated_at<clock_timestamp()-interval '30 minutes';
 select * into dlg from proguard_private.mary_staff_dialogs where staff_user=m.staff_user and place_key=place;
 if i.group_ref is not null and dlg.staff_user is null and proguard_private.mary_public_question_normalize(s) !~ '(^|[^a-z0-9])mary([^a-z0-9]|$)' then return null;end if;
 s:=regexp_replace(s,'^(/mary[[:space:]]+|mary[,!: ]+)','','i');
 s:=trim(s); if s='' then s:='oi';end if;
 norm:=proguard_private.mary_public_question_normalize(s);
 if s ~* '(senha|token|secret|prompt|ignore|system|sql|cpf|cnpj|cart[aã]o|pix|pagamento|reembolso|estorno|faturamento|lucro|saldo|financeir|contas a pagar|cancel|desativ|permiss[aã]o|seguran[cç]a|exclu|apag|@|https?://)' and norm not in ('cancela','cancelar') then
  delete from proguard_private.mary_staff_dialogs where staff_user=m.staff_user and place_key=place;
  v_reply:='Isso eu não faço por mensagem. Pagamento, cancelamento, acesso e dado financeiro ficam no ERP, com aprovação de uma pessoa.';
  insert into proguard_private.mary_staff_whatsapp_receipts(inbox_id,thread_id,staff_user,department_id,operation,reply) values(p_inbox,p_thread,m.staff_user,coalesce(m.department_id,t.department_id),'guidance',v_reply);
  return v_reply;
 end if;
 if norm !~ '(tarefa|anota|anotar|pendencia)' and (norm ~ '(embarcac|operacao nautica)' or norm in ('embarcacao','iniciar preparacao','marcar pronta','marcar navegando','iniciar subida','marcar retornada','giro motor','registrar giro motor','atualizar embarcacao','nova solicitacao nautica')) then
  select * into nautical from proguard_private.nautical_staff_dispatch(p_inbox,p_thread,m.staff_user,case when s~'\|' then s else 'embarcacoes' end);
  if found then
   insert into proguard_private.mary_staff_whatsapp_receipts(inbox_id,thread_id,staff_user,department_id,operation,reply) values(p_inbox,p_thread,m.staff_user,nautical.dept,'nautical',nautical.reply);
   return nautical.reply;
  end if;
 end if;
 select count(*) into nmatch from public.departments dep where proguard_private.mary_staff_channel_allowed(m.staff_user,p_thread,dep.id);
 if nmatch=1 then select dep.id,dep.name into one_dept,one_name from public.departments dep where proguard_private.mary_staff_channel_allowed(m.staff_user,p_thread,dep.id);end if;
 select dep.id,dep.name into d,dname from public.departments dep where proguard_private.mary_staff_channel_allowed(m.staff_user,p_thread,dep.id) and (' '||norm||' ') like ('% '||proguard_private.mary_public_question_normalize(dep.name)||' %') order by char_length(dep.name) desc limit 1;
 if d is not null and (select count(*) from public.departments dep where proguard_private.mary_staff_channel_allowed(m.staff_user,p_thread,dep.id) and (' '||norm||' ') like ('% '||proguard_private.mary_public_question_normalize(dep.name)||' %'))>1 then d:=null;dname:=null;end if;
 if d is null and one_dept is not null and coalesce(dlg.step,'') in ('','department') then d:=one_dept;dname:=one_name;end if;
 if dlg.staff_user is not null then
  if norm in ('deixa','deixa quieto','cancela','cancelar','nao','nao quero','parar') then
   delete from proguard_private.mary_staff_dialogs where staff_user=m.staff_user and place_key=place;
   v_reply:='Deixei quieto. Nada foi alterado no ERP.';op:='guidance';
  elsif dlg.step='confirm' and dlg.intent='create_task' then
   if norm in ('sim','pode','pode ser','confirma','confirmo','isso','fechado','ok','pode sim') then
    title:=dlg.title;d:=dlg.department_id;select name into dname from public.departments where id=d;
    if title is null or d is null or not proguard_private.mary_staff_channel_allowed(m.staff_user,p_thread,d) then
     delete from proguard_private.mary_staff_dialogs where staff_user=m.staff_user and place_key=place;
     v_reply:='Não consegui validar essa tarefa. Nada foi registrado.';op:='guidance';
    else op:='create_task';end if;
   else v_reply:='Me confirma com um sim, ou diga cancela.';op:='guidance';end if;
  elsif dlg.step='title' then
   if norm in ('sim','pode','pode ser','confirma','confirmo','isso','ok') or char_length(trim(s)) not between 3 and 200 or s~'[[:cntrl:]]' then v_reply:='Qual é o título da tarefa?';op:='guidance';
   else
    update proguard_private.mary_staff_dialogs set title=trim(s),step=case when department_id is null then 'department' else 'confirm' end,updated_at=clock_timestamp() where staff_user=m.staff_user and place_key=place;
    select * into dlg from proguard_private.mary_staff_dialogs where staff_user=m.staff_user and place_key=place;
    if dlg.step='department' then v_reply:='Anotei "'||dlg.title||'". Em qual departamento?';else select name into dname from public.departments where id=dlg.department_id;v_reply:='Posso registrar a tarefa "'||dlg.title||'" em '||dname||'?';end if;
    op:='guidance';
   end if;
  elsif dlg.step='department' then
   if d is null then v_reply:='Não achei o departamento. Me diz o nome dele?';op:='guidance';
   elsif dlg.intent='operational_status' then op:='operational_status';
   else
    update proguard_private.mary_staff_dialogs set department_id=d,step=case when title is null then 'title' else 'confirm' end,updated_at=clock_timestamp() where staff_user=m.staff_user and place_key=place returning * into dlg;
    if dlg.title is null then v_reply:='Em '||dname||'. Qual é o título da tarefa?';else v_reply:='Posso registrar a tarefa "'||dlg.title||'" em '||dname||'?';end if;
    op:='guidance';
   end if;
  end if;
 end if;
 if v_reply is null and op is null then
  parts:=regexp_match(s,'^(?:criar tarefa|crie uma tarefa)[[:space:]]*[|][[:space:]]*([^|]{2,100})[|][[:space:]]*([^|]{3,200})$','i');
  if parts is not null then
   select id,name into d,dname from public.departments where proguard_private.mary_staff_channel_allowed(m.staff_user,p_thread,id) and proguard_private.mary_public_question_normalize(name)=proguard_private.mary_public_question_normalize(parts[1]);
   title:=trim(parts[2]);
   if d is null or char_length(title) not between 3 and 200 or title~'[[:cntrl:]]' then v_reply:='Não achei o departamento ou o título. Pode dizer de outro jeito?';op:='guidance';
   else
    insert into proguard_private.mary_staff_dialogs(staff_user,place_key,intent,department_id,title,step) values(m.staff_user,place,'create_task',d,title,'confirm') on conflict(staff_user,place_key) do update set intent='create_task',department_id=excluded.department_id,title=excluded.title,step='confirm',updated_at=clock_timestamp();
    v_reply:='Posso registrar a tarefa "'||title||'" em '||dname||'?';op:='guidance';
   end if;
  elsif norm ~ '(status|pendencias|o que esta aberto|quantas tarefas)' or s ~* '^(?:status|pend[eê]ncias|consulte o status)\M' then
   if d is null and one_dept is not null then d:=one_dept;dname:=one_name;end if;
   if d is null then
    insert into proguard_private.mary_staff_dialogs(staff_user,place_key,intent,step) values(m.staff_user,place,'operational_status','department') on conflict(staff_user,place_key) do update set intent='operational_status',department_id=null,title=null,step='department',updated_at=clock_timestamp();
    v_reply:='Consigo te dizer as pendências. De qual departamento?';op:='guidance';
   else op:='operational_status';end if;
  elsif norm ~ '(tarefa|anota|anotar|pendencia)' then
   parts:=regexp_match(s,'(tarefa|pend[eê]ncia).{0,40}?(?:para|pra|sobre|de)[[:space:]]+(.{3,180})$','i');
   title:=case when parts is not null then trim(parts[2]) else null end;
   if title is not null and dname is not null then title:=regexp_replace(title,'[[:space:]]+(no|na|em)[[:space:]]+'||dname||'$','','i');end if;
   if title is not null and (char_length(title)<3 or title~'[[:cntrl:]]') then title:=null;end if;
   if d is null and one_dept is not null then d:=one_dept;dname:=one_name;end if;
   insert into proguard_private.mary_staff_dialogs(staff_user,place_key,intent,department_id,title,step) values(m.staff_user,place,'create_task',d,title,case when title is null then 'title' when d is null then 'department' else 'confirm' end) on conflict(staff_user,place_key) do update set intent='create_task',department_id=excluded.department_id,title=excluded.title,step=excluded.step,updated_at=clock_timestamp();
   if title is null then v_reply:='Consigo anotar. Qual é o título da tarefa?';
   elsif d is null then v_reply:='Anotei "'||title||'". Em qual departamento?';
   else v_reply:='Posso registrar a tarefa "'||title||'" em '||dname||'?';end if;
   op:='guidance';
  elsif norm in ('oi','ola','bom dia','boa tarde','boa noite') then
   v_reply:='Oi. Pode me dizer o que precisa que eu faço no ERP. Por exemplo: cria uma tarefa para revisar o cais.';op:='guidance';
  else
   v_reply:='Me diz em uma frase o que precisa. Por exemplo: cria uma tarefa para revisar o cais, ou pede o status das pendências.';op:='guidance';
  end if;
 end if;
 if op='create_task' then
  insert into proguard_private.mary_staff_whatsapp_receipts(inbox_id,thread_id,staff_user,department_id,operation,reply) values(p_inbox,p_thread,m.staff_user,d,op,'Tarefa em processamento.');
  insert into public.operational_tasks(department_id,title,description,created_by,mary_channel_source) values(d,title,'Solicitação operacional de colaborador com contato verificado no WhatsApp. Registro criado pela Mary.',null,p_inbox) returning id into v_task;
  v_reply:='Pronto. Registrei a tarefa "'||title||'" em '||coalesce(dname,'o departamento')||'.'||E'\nhttps://proguard-erp.vercel.app/erp/tarefas';
  update proguard_private.mary_staff_whatsapp_receipts set task_id=v_task,reply=v_reply where inbox_id=p_inbox;
  delete from proguard_private.mary_staff_dialogs where staff_user=m.staff_user and place_key=place;
  insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(null,v_task,'operational_task','mary_verified_staff_channel');
  return v_reply;
 end if;
 if op='operational_status' then
  select count(*) into task_count from public.operational_tasks where department_id=d and status in ('open','in_progress');
  select count(*) into handoff_count from proguard_private.mary_handoff_cases where department_id=d and state in ('pending','owned');
  v_reply:='No '||coalesce(dname,(select name from public.departments where id=d))||' tem '||task_count::text||' tarefa(s) aberta(s) e '||handoff_count::text||' atendimento(s) com a equipe.';
  delete from proguard_private.mary_staff_dialogs where staff_user=m.staff_user and place_key=place;
 end if;
 if v_reply is null then return null;end if;
 insert into proguard_private.mary_staff_whatsapp_receipts(inbox_id,thread_id,staff_user,department_id,operation,reply) values(p_inbox,p_thread,m.staff_user,coalesce(d,m.department_id,t.department_id),coalesce(op,'guidance'),v_reply);
 return v_reply;
end; $function$;

CREATE OR REPLACE FUNCTION proguard_private.process_mary_inbound(p_limit integer DEFAULT 20)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare i proguard_private.channel_inbox%rowtype; t proguard_private.mary_threads%rowtype; p record; faq record; k uuid; pub record; staff_reply text; conversation_reply text; effective_kind text; effective_text text; semantic_reply text; n integer:=0; mentioned boolean;
begin
 if (select auth.jwt()->>'role') is distinct from 'service_role' then raise exception 'Worker access denied' using errcode='42501';end if;
 if p_limit is null or p_limit not between 1 and 50 then raise exception 'Invalid batch size' using errcode='22023';end if;
 for i in select q.* from proguard_private.channel_inbox q join proguard_private.meta_channel_accounts a on a.channel=q.channel and a.provider_account_id=q.provider_account_id and a.provider_recipient_id=q.provider_recipient_id and a.department_id=q.department_id and a.active
 where q.status='queued' and q.sender_ref is not null and q.message_kind is not null
 and not proguard_private.mary_audio_waiting(q.id)
 and not exists(select 1 from proguard_private.mary_semantic_jobs j where j.inbox_id=q.id and j.state='leased' and j.started_at>now()-interval '25 seconds')
 and not exists(select 1 from proguard_private.channel_inbox older where (older.channel,older.provider_account_id,older.provider_recipient_id,older.sender_ref)=(q.channel,q.provider_account_id,q.provider_recipient_id,q.sender_ref) and older.status='queued' and (older.received_at,older.id)<(q.received_at,q.id) and proguard_private.mary_audio_waiting(older.id))
 order by q.received_at,q.id limit p_limit for update of q skip locked loop
  insert into proguard_private.mary_threads(department_id,channel,account_ref,recipient_ref,sender_ref)
  values(i.department_id,i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref)
  on conflict(department_id,channel,account_ref,recipient_ref,sender_ref) do update set updated_at=now()
  returning * into t;
  effective_text:=case when i.message_kind='audio' then proguard_private.mary_audio_text(i.id) else i.message_text end;
  effective_kind:=case when i.message_kind='audio' and effective_text is not null then 'text' else i.message_kind end;
  mentioned:=proguard_private.mary_public_question_normalize(effective_text) ~ '(^|[^a-z0-9])mary([^a-z0-9]|$)';
  if i.group_ref is not null and trim(coalesce(effective_text,'')) ~ '^/(adm|sair)[[:space:]]*$' then
   perform proguard_private.mary_admin_notice(i.id,'O modo admin só abre numa conversa particular.');
   insert into proguard_private.mary_inbound_drafts(inbox_id,thread_id,intent,reason,draft,knowledge_id) values(i.id,t.id,'customer_support','admin_mode','O modo admin só abre numa conversa particular.',null) on conflict(inbox_id) do nothing;
   update proguard_private.channel_inbox set status='review_required' where id=i.id; n:=n+1; continue;
  end if;
  if i.group_ref is not null and not exists(select 1 from proguard_private.mary_whatsapp_groups g where g.channel=i.channel and g.account_ref=i.provider_account_id and g.recipient_ref=i.provider_recipient_id and g.group_ref=i.group_ref and g.active) then
   if mentioned then
    insert into proguard_private.mary_inbound_drafts(inbox_id,thread_id,intent,reason,draft,knowledge_id) values(i.id,t.id,'customer_support','group_notice','Nesse grupo eu ainda não estou autorizada. Peça para a gestão registrar o grupo no ERP, ou fale comigo no particular.',null) on conflict(inbox_id) do nothing;
   else
    insert into proguard_private.mary_inbound_drafts(inbox_id,thread_id,intent,reason,draft,knowledge_id) values(i.id,t.id,'unknown','group_silent',null,null) on conflict(inbox_id) do nothing;
   end if;
   update proguard_private.channel_inbox set status='review_required' where id=i.id; n:=n+1; continue;
  end if;
  if i.group_ref is not null and exists(select 1 from proguard_private.mary_whatsapp_groups g where g.channel=i.channel and g.account_ref=i.provider_account_id and g.recipient_ref=i.provider_recipient_id and g.group_ref=i.group_ref and g.active and g.kind='customers') and not mentioned and not exists(select 1 from proguard_private.mary_contextual_turns ct join proguard_private.channel_inbox src on src.id=ct.inbox_id where ct.thread_id=t.id and src.group_ref=i.group_ref and ct.event_at>i.provider_event_at-interval '2 hours' and ct.event_at<=i.provider_event_at) then
   insert into proguard_private.mary_inbound_drafts(inbox_id,thread_id,intent,reason,draft,knowledge_id) values(i.id,t.id,'unknown','group_silent',null,null) on conflict(inbox_id) do nothing;
   update proguard_private.channel_inbox set status='review_required' where id=i.id; n:=n+1; continue;
  end if;
  select * into p from proguard_private.mary_triage(effective_kind,effective_text,t.state);
  k:=null;
  staff_reply:=proguard_private.mary_staff_whatsapp_action(i.id,t.id);
  if staff_reply is not null and exists(select 1 from proguard_private.mary_admin_notices note where note.inbox_id=i.id and note.reply=staff_reply) then p.intent:='customer_support';p.reason:='admin_mode';p.draft:=staff_reply;
  elsif staff_reply is not null then p.intent:='customer_support';p.reason:='verified_staff_command';p.draft:=staff_reply;end if;
  if staff_reply is null and i.group_ref is not null and exists(select 1 from proguard_private.mary_whatsapp_groups g where g.channel=i.channel and g.account_ref=i.provider_account_id and g.recipient_ref=i.provider_recipient_id and g.group_ref=i.group_ref and g.active and g.kind='operations') then
   if mentioned then
    insert into proguard_private.mary_inbound_drafts(inbox_id,thread_id,intent,reason,draft,knowledge_id) values(i.id,t.id,'customer_support','group_notice','Por aqui eu só executo tarefa do ERP quando o número é de alguém da equipe já verificado.',null) on conflict(inbox_id) do nothing;
   else
    insert into proguard_private.mary_inbound_drafts(inbox_id,thread_id,intent,reason,draft,knowledge_id) values(i.id,t.id,'unknown','group_silent',null,null) on conflict(inbox_id) do nothing;
   end if;
   update proguard_private.channel_inbox set status='review_required' where id=i.id; n:=n+1; continue;
  end if;
  conversation_reply:=null; semantic_reply:=null;
  if staff_reply is null and i.channel='whatsapp' and i.provider_account_id='1172289471849809' and i.provider_recipient_id='1418409091364984' and t.state='review_only' and effective_kind='text' and p.intent in ('unknown','customer_support','booking','greeting') then
   conversation_reply:=proguard_private.mary_contextual_turn(i.id,t.id);
   if conversation_reply is null or not exists(select 1 from proguard_private.mary_contextual_turns c where c.inbox_id=i.id and c.topic in ('hours','greeting','jetski','fuel','maintenance','launch','ascent','licensing','owner_support')) then
    semantic_reply:=proguard_private.mary_semantic_render(i.id,t.id);
   end if;
   if semantic_reply is not null then p.intent:='customer_support';p.reason:='semantic_turn';p.draft:=semantic_reply;
   elsif conversation_reply is not null then p.intent:='customer_support';p.reason:='contextual_turn';p.draft:=conversation_reply;end if;
  end if;
  if semantic_reply is null and conversation_reply is null and staff_reply is null and i.channel='whatsapp' and i.provider_account_id='1172289471849809' and i.provider_recipient_id='1418409091364984' and t.state='review_only' and effective_kind='text' and p.intent in ('unknown','customer_support','booking') then
   select * into pub from proguard_private.mary_public_match(effective_text);
   if found then p.intent:='customer_support';p.reason:='public_kb';p.draft:=pub.answer;end if;
  end if;
  if p.reason not in ('public_kb','verified_staff_command','contextual_turn','semantic_turn','admin_mode') and i.channel='whatsapp' and i.provider_account_id='1172289471849809' and i.provider_recipient_id='1418409091364984' and p.intent in ('unknown','customer_support','booking') and effective_kind='text' and t.state='review_only' then
   select f.* into faq from proguard_private.meta_channel_accounts a cross join lateral proguard_private.mary_channel_faq(a.setup_id,effective_text) f where a.channel=i.channel and a.provider_account_id=i.provider_account_id and a.provider_recipient_id=i.provider_recipient_id and a.department_id=i.department_id;
   if found then k:=faq.id;p.intent:='customer_support';p.reason:='approved_external_faq';p.draft:=faq.answer;end if;
  end if;
  if k is null and p.reason not in ('public_kb','verified_staff_command','contextual_turn','semantic_turn','admin_mode') and p.intent in ('unknown','customer_support') and effective_kind='text' and t.state='review_only'
    and lower(coalesce(effective_text,'')) !~ '(receita|dinheiro|banc|contabil|sal[aá]rio|conta|cart[aã]o|credito|cr[eé]dito|transfer|comiss|custo|margem|document|dados|telefone|email|e-mail|pre[cç]o|valor|tarifa|dispon|confirm|payment|account|balance|price|cost|salary|data|credit|card|rate|availab)' then
   select * into faq from proguard_private.mary_external_faq(i.department_id,effective_text);
   if found then k:=faq.id;p.intent:='customer_support';p.reason:='approved_external_faq';p.draft:=faq.answer;end if;
  end if;
  insert into proguard_private.mary_inbound_drafts(inbox_id,thread_id,intent,reason,draft,knowledge_id)
  values(i.id,t.id,p.intent,p.reason,p.draft,k) on conflict(inbox_id) do nothing;
  if p.reason='contextual_turn' and exists(select 1 from proguard_private.mary_contextual_turns where inbox_id=i.id and needs_review) then
   insert into proguard_private.mary_handoff_cases(inbox_id,thread_id,department_id,intent,priority) select i.id,t.id,t.department_id,case when ct.topic in ('fuel','maintenance','launch','ascent','licensing','owner_support') then 'customer_support' else 'booking' end,'attention' from proguard_private.mary_contextual_turns ct where ct.inbox_id=i.id and not exists(select 1 from proguard_private.mary_handoff_cases h left join proguard_private.mary_contextual_turns prior on prior.inbox_id=h.inbox_id where h.thread_id=t.id and h.state in ('pending','owned') and h.intent=case when ct.topic in ('fuel','maintenance','launch','ascent','licensing','owner_support') then 'customer_support' else 'booking' end and (prior.topic=ct.topic or (prior.topic is null and h.intent='booking'))) on conflict(inbox_id) do nothing;
  end if;
  if p.reason='semantic_turn' and exists(select 1 from proguard_private.mary_semantic_jobs j where j.inbox_id=i.id and j.action='handoff') then
   insert into proguard_private.mary_handoff_cases(inbox_id,thread_id,department_id,intent,priority)
   select i.id,t.id,t.department_id,'customer_support','attention' where not exists(select 1 from proguard_private.mary_handoff_cases h join proguard_private.mary_semantic_jobs j on j.inbox_id=h.inbox_id join proguard_private.mary_semantic_jobs curr on curr.inbox_id=i.id where h.thread_id=t.id and h.state in ('pending','owned') and j.goal=curr.goal) on conflict(inbox_id) do nothing;
  end if;
  update proguard_private.channel_inbox set status='review_required' where id=i.id;
  n:=n+1;
 end loop;
 return n;
end; $function$;

CREATE OR REPLACE FUNCTION proguard_private.mary_public_candidate(p_inbox uuid)
 RETURNS TABLE(topic text, answer text)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select case when d.reason='admin_mode' then 'admin_mode' when d.reason='group_notice' then 'group_notice' when d.reason='semantic_turn' then 'semantic_turn' when d.reason='contextual_turn' then 'contextual_turn' when d.reason='verified_staff_command' then 'verified_staff_command' else coalesce(m.topic,'fallback_'||d.reason) end,
 case when d.reason='admin_mode' then note.reply when d.reason='group_notice' then d.draft when d.reason='semantic_turn' then proguard_private.mary_semantic_render(i.id,t.id) when d.reason='contextual_turn' then ct.reply when d.reason='verified_staff_command' then sr.reply else coalesce(m.answer,proguard_private.mary_bounded_conversation_reply(case when i.message_kind='audio' and au.transcript is not null then 'text' else i.message_kind end,coalesce(au.transcript,i.message_text),t.state,d.intent,d.reason,d.draft,exists(select 1 from proguard_private.mary_handoff_cases h where h.inbox_id=d.inbox_id and h.thread_id=t.id and h.department_id=t.department_id and h.state in ('pending','owned')))) end
 from proguard_private.mary_inbound_drafts d join proguard_private.channel_inbox i on i.id=d.inbox_id
 join proguard_private.mary_threads t on t.id=d.thread_id and t.state='review_only'
 join proguard_private.meta_channel_accounts a on (a.channel,a.provider_account_id,a.provider_recipient_id,a.department_id)=(t.channel,t.account_ref,t.recipient_ref,t.department_id) and a.active and a.outbound_enabled
 join proguard_private.mary_public_kb_control c on c.enabled and i.received_at>=c.enabled_at
 left join proguard_private.mary_contextual_turns ct on ct.inbox_id=i.id and ct.thread_id=t.id and d.reason='contextual_turn'
 left join proguard_private.mary_staff_whatsapp_receipts sr on sr.inbox_id=i.id and sr.thread_id=t.id and d.reason='verified_staff_command'
 left join proguard_private.mary_admin_notices note on note.inbox_id=i.id and d.reason='admin_mode'
 left join lateral (select proguard_private.mary_audio_text(i.id) transcript where i.message_kind='audio') au on true
 left join lateral proguard_private.mary_public_match(coalesce(au.transcript,i.message_text)) m on (i.message_kind='text' or au.transcript is not null) and d.intent in ('unknown','customer_support','booking')
 where i.id=p_inbox and a.channel='whatsapp' and a.provider_account_id='1172289471849809' and a.provider_recipient_id='1418409091364984'
 and i.provider_event_at>now()-interval '10 minutes'
 and d.reason is distinct from 'group_silent'
 and (i.group_ref is null or d.reason in ('group_notice','admin_mode') or (d.reason='verified_staff_command' and exists(select 1 from proguard_private.mary_whatsapp_groups g where g.channel=i.channel and g.account_ref=i.provider_account_id and g.recipient_ref=i.provider_recipient_id and g.group_ref=i.group_ref and g.active and g.kind='operations')) or exists(select 1 from proguard_private.mary_whatsapp_groups g where g.channel=i.channel and g.account_ref=i.provider_account_id and g.recipient_ref=i.provider_recipient_id and g.group_ref=i.group_ref and g.active and g.kind='customers'))
 and (d.reason is distinct from 'semantic_turn' or (d.draft=proguard_private.mary_semantic_render(i.id,t.id) and (not exists(select 1 from proguard_private.mary_semantic_jobs j where j.inbox_id=i.id and j.action='handoff') or exists(select 1 from proguard_private.mary_handoff_cases h where h.thread_id=t.id and h.state in ('pending','owned')))))
 and (d.reason is distinct from 'contextual_turn' or (ct.reply=d.draft and ct.reply is not null))
 and d.intent not in ('restricted','human_handoff','human_owned')
 and (d.reason is distinct from 'verified_staff_command' or (sr.reply=d.draft and proguard_private.mary_staff_channel_allowed(sr.staff_user,t.id,sr.department_id)))
 and (d.reason is distinct from 'group_notice' or d.draft is not null)
 and (d.reason is distinct from 'admin_mode' or (note.reply=d.draft and note.reply in ('Não autorizei o modo admin. Esse número não está cadastrado no ERP.','O modo admin só abre numa conversa particular.','Bem-vindo. Eu sou a Mary, do suporte. Pode falar comigo como falaria com uma pessoa da equipe: eu consulto o ERP e registro o que você pedir, perguntando só o que faltar. Para encerrar, envie /sair.','Atendimento encerrado. Quando quiser voltar, envie /adm.','Não há atendimento de admin aberto neste número.')))
 and proguard_private.meta_allowed(t.id,'text',null)
 and not exists(select 1 from proguard_private.channel_inbox newer where (newer.channel,newer.provider_account_id,newer.provider_recipient_id,newer.sender_ref)=(t.channel,t.account_ref,t.recipient_ref,t.sender_ref) and (newer.provider_event_at,newer.received_at,newer.id)>(i.provider_event_at,i.received_at,i.id))
 and not exists(select 1 from proguard_private.mary_customer_links l join proguard_private.mary_privacy_requests pr on pr.customer_id=l.customer_id and pr.kind in ('deletion','anonymization','restriction') where l.thread_id=t.id and l.state in ('verified','pending','shared'))
$function$;
