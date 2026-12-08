
-- Explicit, staff-approved actions: never copy finance alert content into the CRM-visible task table.
create table proguard_private.ops_alert_tasks(
 department_id uuid not null,kind text not null,revision bigint not null,
 task_id uuid not null unique references public.operational_tasks(id),
 actor_id uuid not null,created_at timestamptz not null default clock_timestamp(),
 primary key(department_id,kind,revision),
 foreign key(department_id,kind) references proguard_private.ops_alerts(department_id,kind)
);
alter table proguard_private.ops_alert_tasks enable row level security;
revoke all on proguard_private.ops_alert_tasks from public,anon,authenticated,service_role;
create table proguard_private.ops_delivery_reviews(
 outbound_id uuid primary key references proguard_private.meta_outbound(id),
 conclusion text not null check(conclusion in ('observed_sent','observed_not_sent','inconclusive')),
 evidence text not null check(char_length(trim(evidence)) between 3 and 500),
 actor_id uuid not null,created_at timestamptz not null default clock_timestamp()
);
alter table proguard_private.ops_delivery_reviews enable row level security;
revoke all on proguard_private.ops_delivery_reviews from public,anon,authenticated,service_role;
create function proguard_private.create_ops_alert_task(p_dept uuid,p_kind text,p_revision bigint) returns uuid language plpgsql security definer set search_path='' as $$ declare a proguard_private.ops_alerts%rowtype;i uuid;label text;
begin
 if auth.uid() is null or p_kind in ('finance_overdue','settlement_pending') or not public.can_access_crm(p_dept) then raise exception 'Access denied' using errcode='42501';end if;
 select * into a from proguard_private.ops_alerts where department_id=p_dept and kind=p_kind for update;
 if not found or a.revision<>p_revision or a.state='resolved' then raise exception 'Stale alert' using errcode='23514';end if;
 select task_id into i from proguard_private.ops_alert_tasks where department_id=p_dept and kind=p_kind and revision=p_revision;
 if found then return i;end if;
 label:=case p_kind when 'booking_upcoming' then 'Conferir reservas próximas' when 'payment_pending' then 'Conferir reservas aguardando pagamento' when 'quote_expiring' then 'Revisar propostas próximas do vencimento' when 'quote_expired' then 'Revisar propostas expiradas' when 'task_overdue' then 'Revisar tarefas atrasadas' when 'maintenance_overdue' then 'Revisar manutenção atrasada' when 'inbox_waiting' then 'Revisar atendimento pendente' when 'delivery_uncertain' then 'Reconciliar mensagens de resultado incerto' end;
 if label is null then raise exception 'Unknown alert' using errcode='22023';end if;
 insert into public.operational_tasks(department_id,title,description,created_by) values(p_dept,label,'Criada a partir do alerta operacional da Mary. Confira os registros atuais antes de agir.',auth.uid()) returning id into i;
 insert into proguard_private.ops_alert_tasks(department_id,kind,revision,task_id,actor_id) values(p_dept,p_kind,p_revision,i,auth.uid());
 insert into proguard_private.ops_alert_events(department_id,kind,revision,operation,actor_id) values(p_dept,p_kind,p_revision,'task_created',auth.uid());
 return i;
end; $$;
revoke all on function proguard_private.create_ops_alert_task(uuid,text,bigint) from public,anon,authenticated,service_role;
grant execute on function proguard_private.create_ops_alert_task(uuid,text,bigint) to authenticated;
create function public.create_ops_alert_task(p_dept uuid,p_kind text,p_revision bigint) returns uuid language sql security invoker set search_path='' as $$ select proguard_private.create_ops_alert_task(p_dept,p_kind,p_revision); $$;
revoke all on function public.create_ops_alert_task(uuid,text,bigint) from public,anon,authenticated,service_role;
grant execute on function public.create_ops_alert_task(uuid,text,bigint) to authenticated;
create function proguard_private.staff_ops_history(p_dept uuid,p_kind text) returns jsonb language plpgsql stable security definer set search_path='' as $$ begin
 if auth.uid() is null or not proguard_private.ops_alert_scope(p_dept,p_kind) then raise exception 'Access denied' using errcode='42501';end if;
 return (select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc),'[]'::jsonb) from (select id,revision,operation,created_at from proguard_private.ops_alert_events where department_id=p_dept and kind=p_kind order by created_at desc,id limit 50)x);
end; $$;
revoke all on function proguard_private.staff_ops_history(uuid,text) from public,anon,authenticated,service_role;
grant execute on function proguard_private.staff_ops_history(uuid,text) to authenticated;
create function public.staff_ops_history(p_dept uuid,p_kind text) returns jsonb language sql stable security invoker set search_path='' as $$ select proguard_private.staff_ops_history(p_dept,p_kind); $$;
revoke all on function public.staff_ops_history(uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.staff_ops_history(uuid,text) to authenticated;
create function proguard_private.review_ops_delivery(p_id uuid,p_conclusion text,p_evidence text) returns boolean language plpgsql security definer set search_path='' as $$ declare o proguard_private.meta_outbound%rowtype;
begin
 select * into o from proguard_private.meta_outbound where id=p_id for update;
 if auth.uid() is null or not found or not public.can_review_mary(o.department_id,'answer_review') or o.created_by=auth.uid() then raise exception 'Independent review required' using errcode='42501';end if;
 if o.status<>'uncertain' or p_conclusion is null or p_conclusion not in ('observed_sent','observed_not_sent','inconclusive') or p_evidence is null or char_length(trim(p_evidence)) not between 3 and 500 then raise exception 'Invalid reconciliation' using errcode='22023';end if;
 insert into proguard_private.ops_delivery_reviews(outbound_id,conclusion,evidence,actor_id) values(p_id,p_conclusion,trim(p_evidence),auth.uid()) on conflict do nothing;
 if not found then return false;end if;
 insert into proguard_private.meta_send_audit(outbound_id,operation,actor_id) values(p_id,'manual_review_'||p_conclusion,auth.uid());
 return true;
end; $$;
revoke all on function proguard_private.review_ops_delivery(uuid,text,text) from public,anon,authenticated,service_role;
grant execute on function proguard_private.review_ops_delivery(uuid,text,text) to authenticated;
create function public.review_ops_delivery(p_id uuid,p_conclusion text,p_evidence text) returns boolean language sql security invoker set search_path='' as $$ select proguard_private.review_ops_delivery(p_id,p_conclusion,p_evidence); $$;
revoke all on function public.review_ops_delivery(uuid,text,text) from public,anon,authenticated,service_role;
grant execute on function public.review_ops_delivery(uuid,text,text) to authenticated;
create function proguard_private.staff_ops_delivery_reviews(p_thread uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$ declare t proguard_private.mary_threads%rowtype;
begin
 select * into t from proguard_private.mary_threads where id=p_thread;
 if auth.uid() is null or not found or not public.can_access_crm(t.department_id) then raise exception 'Access denied' using errcode='42501';end if;
 return (select coalesce(jsonb_agg(jsonb_build_object('outbound_id',r.outbound_id,'conclusion',r.conclusion,'created_at',r.created_at) order by r.created_at desc),'[]'::jsonb) from proguard_private.ops_delivery_reviews r join proguard_private.meta_outbound o on o.id=r.outbound_id where o.thread_id=t.id);
end; $$;
revoke all on function proguard_private.staff_ops_delivery_reviews(uuid) from public,anon,authenticated,service_role;
grant execute on function proguard_private.staff_ops_delivery_reviews(uuid) to authenticated;
create function public.staff_ops_delivery_reviews(p_thread uuid) returns jsonb language sql stable security invoker set search_path='' as $$ select proguard_private.staff_ops_delivery_reviews(p_thread); $$;
revoke all on function public.staff_ops_delivery_reviews(uuid) from public,anon,authenticated,service_role;
grant execute on function public.staff_ops_delivery_reviews(uuid) to authenticated;
