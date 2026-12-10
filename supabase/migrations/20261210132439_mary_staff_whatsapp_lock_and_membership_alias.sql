CREATE OR REPLACE FUNCTION proguard_private.mary_staff_whatsapp_action(p_inbox uuid, p_thread uuid)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare i proguard_private.channel_inbox%rowtype; t proguard_private.mary_threads%rowtype; m record; existing proguard_private.mary_staff_whatsapp_receipts%rowtype; s text; parts text[]; d uuid; default_dept uuid; op text:='guidance'; title text; v_task uuid; v_reply text; task_count bigint; handoff_count bigint;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Service required' using errcode='42501';end if;
 select * into i from proguard_private.channel_inbox where id=p_inbox and status='queued' and message_kind='text' and provider_event_at>clock_timestamp()-interval '5 minutes' and provider_event_at<=clock_timestamp()+interval '5 seconds';
 if not found then return null;end if;
 select * into t from proguard_private.mary_threads where id=p_thread and (channel,account_ref,recipient_ref,sender_ref,department_id)=(i.channel,i.provider_account_id,i.provider_recipient_id,i.sender_ref,i.department_id);
 if not found then return null;end if;
 s:=trim(coalesce(i.message_text,''));
 if s !~* '^/mary[[:space:]]+' and s !~* '^mary[,!:][[:space:]]+(crie|criar|abra|abrir|status|pend[eê]ncias|consulte|cancel|pague|aprov|altere|desativ)' then return null;end if;
 select c.staff_user,mem.role,mem.department_id into m from proguard_private.mary_proactive_contacts c join public.memberships mem on mem.user_id=c.staff_user and mem.active where c.thread_id=p_thread and c.active and c.ops_access and c.expires_at>now() and mem.role in ('admin','manager');
 if not found then return null;end if;
 default_dept:=coalesce(m.department_id,t.department_id);
 if not proguard_private.mary_staff_channel_allowed(m.staff_user,p_thread,default_dept) then return null;end if;
 select * into existing from proguard_private.mary_staff_whatsapp_receipts where inbox_id=p_inbox;
 if found then return existing.reply;end if;
 perform pg_advisory_xact_lock(hashtextextended('mary-staff-channel:'||m.staff_user::text,0));
 select * into existing from proguard_private.mary_staff_whatsapp_receipts where inbox_id=p_inbox;
 if found then return existing.reply;end if;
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
end;$function$

