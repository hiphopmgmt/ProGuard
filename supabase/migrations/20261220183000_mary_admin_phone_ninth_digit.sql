-- WhatsApp often delivers a Brazilian mobile number without the ninth digit.
-- /adm compared the raw digits, so a registered +55 84 98632-0000 did not match
-- the sender 558486320000 and the admin mode was refused.
create or replace function proguard_private.mary_phone_key(p_phone text) returns text
language sql immutable set search_path='' as $$
  select case
    when d ~ '^55[1-9][0-9]9[0-9]{8}$' then substr(d,1,4)||substr(d,6)
    else d
  end
  from (select regexp_replace(coalesce(p_phone,''),'[^0-9]','','g') as d) s
$$;
revoke all on function proguard_private.mary_phone_key(text) from public,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION proguard_private.mary_admin_command(p_inbox uuid, p_thread uuid)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
  if exists(select 1 from proguard_private.mary_admin_sessions sess join proguard_private.mary_admin_whatsapp w on w.user_id=sess.staff_user and w.active and proguard_private.mary_phone_key(w.phone_digits)=proguard_private.mary_phone_key(digits) join public.memberships m on m.user_id=sess.staff_user and m.active and m.role='admin' where sess.thread_id=t.id and sess.active) then
   update proguard_private.mary_admin_sessions set active=false,updated_at=clock_timestamp() where thread_id=t.id;
   return proguard_private.mary_admin_notice(i.id,'Atendimento encerrado. Quando quiser voltar, envie /adm.');
  end if;
  return proguard_private.mary_admin_notice(i.id,'Não há atendimento de admin aberto neste número.');
 end if;
 select count(*),min(w.user_id::text)::uuid,min(w.registered_by::text)::uuid into n,admin_id,registrar
 from proguard_private.mary_admin_whatsapp w join public.memberships m on m.user_id=w.user_id and m.active and m.role='admin'
 where w.active and proguard_private.mary_phone_key(w.phone_digits)=proguard_private.mary_phone_key(digits);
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
end; $function$;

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
 if m.role='admin' and not exists(select 1 from proguard_private.mary_admin_sessions sess join proguard_private.mary_admin_whatsapp w on w.user_id=sess.staff_user and w.active and proguard_private.mary_phone_key(w.phone_digits)=proguard_private.mary_phone_key(t.sender_ref) join public.memberships am on am.user_id=sess.staff_user and am.active and am.role='admin' where sess.thread_id=t.id and sess.staff_user=m.staff_user and sess.active and sess.updated_at>clock_timestamp()-interval '12 hours') then return null;end if;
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
