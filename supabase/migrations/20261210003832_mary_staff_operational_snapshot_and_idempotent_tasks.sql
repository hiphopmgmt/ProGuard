create or replace function proguard_private.mary_staff_snapshot(p_department uuid default null) returns jsonb
language plpgsql stable security definer set search_path to '' as $snapshot$
declare d record; local_day date:=(now() at time zone 'America/Fortaleza')::date; result jsonb:='[]'::jsonb; metrics jsonb; can_crm boolean; can_finance boolean; can_catalog boolean; is_admin boolean;
begin
 if auth.uid() is null or not exists(select 1 from public.memberships m where m.user_id=auth.uid() and m.active and m.role in ('admin','manager','finance','operator')) then raise exception 'Access denied' using errcode='42501'; end if;
 is_admin:=proguard_private.ops_is_admin();
 for d in select id,name from public.departments where p_department is null or id=p_department order by name loop
  can_crm:=public.can_access_crm(d.id);can_finance:=public.can_access_finance(d.id);can_catalog:=public.can_manage_catalog(d.id);
  if not (can_crm or can_finance or can_catalog) then continue; end if;
  metrics:=case when can_crm then jsonb_build_object('clientes_ativos',(select count(*) from public.customers x where x.department_id=d.id and x.archived_at is null),
'oportunidades_abertas',(select count(*) from public.sales_opportunities x where x.department_id=d.id and x.stage not in ('won','lost')),
'followups_vencidos',(select count(*) from public.sales_opportunities x where x.department_id=d.id and x.stage not in ('won','lost') and x.next_followup<local_day),
'servicos_ativos',(select count(*) from proguard_private.services x where x.department_id=d.id and x.active),
'recursos_ativos',(select count(*) from proguard_private.booking_resources x where x.department_id=d.id and x.active),
'politicas_comerciais_ativas',(select count(*) from proguard_private.mary_sales_policies x join proguard_private.services s on s.id=x.service_id where s.department_id=d.id and s.active and x.enabled),
'servicos_sem_politica',(select count(*) from proguard_private.services s where s.department_id=d.id and s.active and not exists(select 1 from proguard_private.mary_sales_policies x where x.service_id=s.id and x.enabled)),
'servicos_sem_preco_vigente',(select count(*) from proguard_private.services s where s.department_id=d.id and s.active and not exists(select 1 from proguard_private.service_prices x where x.service_id=s.id and x.valid_from<=now() and (x.valid_until is null or x.valid_until>now()))),
'reservas_confirmadas_7d',(select count(*) from proguard_private.bookings x where x.department_id=d.id and x.status='CONFIRMED' and x.service_start>=now() and x.service_start<now()+interval '7 days'),
'reservas_pendentes',(select count(*) from proguard_private.bookings x where x.department_id=d.id and x.status in ('HELD','PENDING_PAYMENT')),
'lista_espera_registros',(select count(*) from proguard_private.booking_waitlist x where x.department_id=d.id),
'cotacoes_registros',(select count(*) from proguard_private.mary_sales_quotes x where x.department_id=d.id),
'parceiros_ativos',(select count(*) from public.business_partners x where x.department_id=d.id and x.active),
'patrimonio_registros',(select count(*) from public.company_assets x where x.department_id=d.id and x.status<>'retired'),
'manutencoes_abertas',(select count(*) from public.maintenance_orders x where x.department_id=d.id and x.status in ('planned','in_progress')),
'manutencoes_atrasadas',(select count(*) from public.maintenance_orders x where x.department_id=d.id and x.status in ('planned','in_progress') and x.planned_end<now()),
'ordens_servico_abertas',(select count(*) from public.service_work_orders x where x.department_id=d.id and x.status in ('open','in_progress')),
'ordens_servico_atrasadas',(select count(*) from public.service_work_orders x where x.department_id=d.id and x.status in ('open','in_progress') and x.due_at<now()),
'tarefas_abertas',(select count(*) from public.operational_tasks x where x.department_id=d.id and x.status in ('open','in_progress')),
'tarefas_atrasadas',(select count(*) from public.operational_tasks x where x.department_id=d.id and x.status in ('open','in_progress') and x.due_at<now()),
'atendimentos_pendentes',(select count(*) from proguard_private.mary_handoff_cases x where x.department_id=d.id and x.state in ('pending','owned')),
'conhecimento_publicado',(select count(*) from public.mary_knowledge x where x.department_id=d.id and x.status='published'),
'whatsapp_entradas_24h',(select count(*) from proguard_private.channel_inbox x where x.department_id=d.id and x.channel='whatsapp' and x.received_at>=now()-interval '24 hours'),
'whatsapp_entregas_24h',(select count(*) from proguard_private.meta_outbound x where x.department_id=d.id and x.channel='whatsapp' and x.provider_status in ('delivered','read') and x.created_at>=now()-interval '24 hours'),
'canais_ativos',(select count(*) from proguard_private.meta_channel_accounts x where x.department_id=d.id and x.active),
'alertas_registros',(select count(*) from proguard_private.ops_alerts x where x.department_id=d.id)) else '{}'::jsonb end
 || case when can_crm or can_finance then jsonb_build_object('fornecedores_ativos',(select count(*) from public.suppliers x where x.department_id=d.id and x.active),
'estoque_itens_ativos',(select count(*) from public.inventory_items x where x.department_id=d.id and x.active),
'estoque_minimo',(select count(*) from public.inventory_items x where x.department_id=d.id and x.active and x.stock<=x.minimum_stock),
'compras_pendentes',(select count(*) from public.purchase_orders x where x.department_id=d.id and x.status='pending'),
'compras_a_receber',(select count(*) from public.purchase_orders x where x.department_id=d.id and x.status in ('approved','partially_received'))) else '{}'::jsonb end
 || case when can_finance then jsonb_build_object('financeiro_rascunhos',(select count(*) from public.finance_drafts x where x.department_id=d.id and x.status='draft'),
'obrigacoes_registros',(select count(*) from public.finance_obligations x where x.department_id=d.id),
'liquidacoes_verificadas_30d',(select count(*) from public.finance_cash_movements x where x.department_id=d.id and x.settlement_date>=local_day-29 and x.settlement_date<=local_day),
'fechamentos_registros',(select count(*) from proguard_private.finance_closes x where x.department_id=d.id),
'classificacoes_registros',(select count(*) from proguard_private.finance_classifications x where x.department_id=d.id),
'extrato_linhas_registros',(select count(*) from proguard_private.bank_statement_lines x where x.department_id=d.id)) else '{}'::jsonb end
 || case when can_catalog then jsonb_build_object('documentos_rascunhos',(select count(*) from public.business_documents x where x.department_id=d.id and x.status='draft'),
'documentos_expiram_30d',(select count(*) from public.business_documents x where x.department_id=d.id and x.status='approved' and x.expires_on between local_day and local_day+30),
'documentos_vencidos',(select count(*) from public.business_documents x where x.department_id=d.id and x.status='approved' and x.expires_on<local_day),
'marketing_planos_registros',(select count(*) from proguard_private.marketing_plans x where x.department_id=d.id),
'marketing_rascunhos',(select count(*) from proguard_private.marketing_plans x where x.department_id=d.id and x.status='draft')) else '{}'::jsonb end
 || case when is_admin then jsonb_build_object('colaboradores_com_acesso',(select count(*) from public.memberships x where x.department_id=d.id and x.active)) else '{}'::jsonb end;
  result:=result||jsonb_build_array(jsonb_build_object('id',d.id,'department',d.name,'metrics',metrics));
 end loop;
 if p_department is not null and jsonb_array_length(result)=0 then raise exception 'Department access denied' using errcode='42501'; end if;
 return jsonb_build_object('source','ERP','as_of',now(),'departments',result);
end;$snapshot$;
revoke all on function proguard_private.mary_staff_snapshot(uuid) from public,anon,authenticated;
grant execute on function proguard_private.mary_staff_snapshot(uuid) to authenticated;
create or replace function public.mary_staff_snapshot(p_department uuid default null) returns jsonb language sql stable set search_path to '' as $snapshot$ select proguard_private.mary_staff_snapshot(p_department); $snapshot$;
revoke all on function public.mary_staff_snapshot(uuid) from public,anon,service_role;
grant execute on function public.mary_staff_snapshot(uuid) to authenticated;
create table if not exists proguard_private.mary_staff_task_requests (
 actor_id uuid not null references auth.users(id),
 request_key uuid not null,
 task_id uuid not null references public.operational_tasks(id),
 fingerprint text not null check(fingerprint ~ '^[a-f0-9]{64}$'),
 created_at timestamptz not null default clock_timestamp(),
 primary key(actor_id,request_key)
);
alter table proguard_private.mary_staff_task_requests enable row level security;
revoke all on proguard_private.mary_staff_task_requests from public,anon,authenticated;
create or replace function proguard_private.create_mary_staff_task(p_dept uuid,p_title text,p_description text,p_due timestamptz,p_key uuid) returns uuid
language plpgsql security definer set search_path to '' as $task$
declare a uuid:=auth.uid(); v uuid; h text; old proguard_private.mary_staff_task_requests%rowtype;
begin
 if a is null or not public.can_access_crm(p_dept) then raise exception 'Access denied' using errcode='42501';end if;
 if p_key is null or p_title is null or char_length(trim(p_title)) not between 1 and 200 or p_description is null or char_length(trim(p_description)) not between 1 and 4000 then raise exception 'Invalid task' using errcode='22023';end if;
 h:=encode(sha256(convert_to(jsonb_build_array(p_dept,trim(p_title),trim(p_description),p_due)::text,'UTF8')),'hex');
 perform pg_advisory_xact_lock(hashtextextended(a::text||':'||p_key::text,0));
 select * into old from proguard_private.mary_staff_task_requests where actor_id=a and request_key=p_key;
 if found then if old.fingerprint<>h then raise exception 'Idempotency conflict' using errcode='23505';end if;return old.task_id;end if;
 insert into public.operational_tasks(department_id,title,description,due_at,status,created_by) values(p_dept,trim(p_title),trim(p_description),p_due,'open',a) returning id into v;
 insert into proguard_private.mary_staff_task_requests(actor_id,request_key,task_id,fingerprint) values(a,p_key,v,h);
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(a,v,'operational_task','mary_staff_created');
 return v;
end;$task$;
revoke all on function proguard_private.create_mary_staff_task(uuid,text,text,timestamptz,uuid) from public,anon;
grant execute on function proguard_private.create_mary_staff_task(uuid,text,text,timestamptz,uuid) to authenticated;
create or replace function public.create_mary_staff_task(p_dept uuid,p_title text,p_description text,p_due timestamptz,p_key uuid) returns uuid language sql set search_path to '' as $task$ select proguard_private.create_mary_staff_task(p_dept,p_title,p_description,p_due,p_key); $task$;
revoke all on function public.create_mary_staff_task(uuid,text,text,timestamptz,uuid) from public,anon,service_role;
grant execute on function public.create_mary_staff_task(uuid,text,text,timestamptz,uuid) to authenticated;
