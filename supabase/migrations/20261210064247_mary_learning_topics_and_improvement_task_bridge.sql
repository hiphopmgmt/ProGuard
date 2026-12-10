create or replace function proguard_private.mary_learning_topic(p_text text,p_kind text) returns text language sql immutable set search_path to '' as $topic$
select case
 when p_kind<>'text' then case when p_kind in ('audio','image','video','document') then p_kind else 'other_media' end
 when coalesce(p_text,'') ~* '(jet[ -]?ski|moto aqu[aá]tica)' then 'jetski'
 when coalesce(p_text,'') ~* '(catamar|lancha|embarca|passeio de barco)' then 'boat'
 when coalesce(p_text,'') ~* '(pousada|hospedagem|quarto|di[aá]ria)' then 'lodging'
 when coalesce(p_text,'') ~* '(restaurante|lat[eé] 28|card[aá]pio|mesa)' then 'restaurant'
 when coalesce(p_text,'') ~* '(evento|casamento|anivers[aá]rio|confraterniza)' then 'event'
 when coalesce(p_text,'') ~* '(habilita|arrais|marinheiro)' then 'license'
 when coalesce(p_text,'') ~* '(garagem|guarderia|zeladoria)' then 'storage'
 when coalesce(p_text,'') ~* '(hor[aá]rio|abre|fecha)' then 'hours'
 when coalesce(p_text,'') ~* '(localiza|endere[cç]o|como chegar|onde fica)' then 'location'
 else 'other' end
$topic$;
revoke all on function proguard_private.mary_learning_topic(text,text) from public,anon,authenticated;
create or replace function proguard_private.mary_learning_report(p_days integer default 7) returns jsonb language plpgsql stable security definer set search_path to '' as $report$
begin
 if auth.uid() is null or not exists(select 1 from public.memberships m where m.user_id=auth.uid() and m.active) then raise exception 'Access denied' using errcode='42501';end if;
 if p_days is null or p_days not between 1 and 30 then raise exception 'Invalid range' using errcode='22023';end if;
 return jsonb_build_object('days',p_days,'as_of',now(),'topics',coalesce((select jsonb_agg(to_jsonb(x) order by x.cases desc,x.topic) from (
 select dp.name department, proguard_private.mary_learning_topic(i.message_text,i.message_kind) topic,count(*) cases,
 count(*) filter(where h.state in ('pending','owned')) pending
 from proguard_private.mary_handoff_cases h join proguard_private.channel_inbox i on i.id=h.inbox_id and i.department_id=h.department_id
 join public.departments dp on dp.id=h.department_id
 where h.created_at>=now()-make_interval(days=>p_days) and public.can_access_crm(h.department_id) and h.intent in ('booking','unknown','media','customer_support')
 group by dp.name,proguard_private.mary_learning_topic(i.message_text,i.message_kind) order by count(*) desc limit 60
 )x),'[]'::jsonb));
end;$report$;
revoke all on function proguard_private.mary_learning_report(integer) from public,anon,service_role;
grant execute on function proguard_private.mary_learning_report(integer) to authenticated;
create or replace function public.mary_learning_report(p_days integer default 7) returns jsonb language sql stable set search_path to '' as $report$ select proguard_private.mary_learning_report(p_days); $report$;
revoke all on function public.mary_learning_report(integer) from public,anon,service_role;
grant execute on function public.mary_learning_report(integer) to authenticated;
create or replace function proguard_private.mary_improvement_create_task(p_department text,p_kind text,p_revision bigint) returns uuid language plpgsql security definer set search_path to '' as $task$
declare d uuid; q proguard_private.mary_improvement_queue%rowtype; label text; k uuid;
begin
 if auth.uid() is null or p_department is null or p_kind is null or p_revision is null then raise exception 'Invalid request' using errcode='22023';end if;
 select id into d from public.departments where name=p_department;
 if d is null or not public.can_access_crm(d) or (p_kind in ('document_expiry','price_missing','sales_policy_missing','faq_authorization_missing') and not public.can_manage_catalog(d)) then raise exception 'Access denied' using errcode='42501';end if;
 select * into q from proguard_private.mary_improvement_queue where department_id=d and kind=p_kind for share;
 if not found or q.state<>'open' or q.revision<>p_revision then raise exception 'Stale improvement' using errcode='23514';end if;
 label:=case p_kind when 'catalog_empty' then 'Cadastrar catálogo de serviços' when 'resource_empty' then 'Cadastrar recursos reserváveis' when 'price_missing' then 'Revisar preços vigentes' when 'sales_policy_missing' then 'Configurar políticas comerciais' when 'faq_authorization_missing' then 'Revisar autorização de FAQs públicas' when 'knowledge_gap' then 'Revisar lacunas de conhecimento' when 'booking_demand' then 'Acompanhar solicitações de reserva' when 'media_demand' then 'Revisar mídias pendentes' when 'handoff_sla' then 'Resolver atendimentos atrasados' when 'delivery_uncertain' then 'Verificar entregas incertas' when 'stock_minimum' then 'Revisar estoque mínimo' when 'followup_overdue' then 'Revisar follow-ups comerciais' when 'document_expiry' then 'Conferir documentos vencidos ou a vencer' when 'maintenance_overdue' then 'Revisar manutenção atrasada' when 'work_overdue' then 'Revisar ordens de serviço atrasadas' when 'task_overdue' then 'Revisar tarefas atrasadas' end;
 if label is null then raise exception 'Unknown improvement' using errcode='22023';end if;
 k:=md5('mary-improvement:'||d::text||':'||p_kind||':'||p_revision::text)::uuid;
 return proguard_private.create_mary_staff_task(d,label,'Sugestão da Mary a partir de dados do ERP. Ocorrências: '||q.occurrence_count::text||'. Revise os registros antes de executar qualquer ação.',null,k);
end;$task$;
revoke all on function proguard_private.mary_improvement_create_task(text,text,bigint) from public,anon,service_role;
grant execute on function proguard_private.mary_improvement_create_task(text,text,bigint) to authenticated;
create or replace function public.mary_improvement_create_task(p_department text,p_kind text,p_revision bigint) returns uuid language sql set search_path to '' as $task$ select proguard_private.mary_improvement_create_task(p_department,p_kind,p_revision); $task$;
revoke all on function public.mary_improvement_create_task(text,text,bigint) from public,anon,service_role;
grant execute on function public.mary_improvement_create_task(text,text,bigint) to authenticated;
