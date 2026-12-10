
create table proguard_private.nautical_pilots(
 id uuid primary key default gen_random_uuid(),department_id uuid not null references public.departments(id),
 name text not null check(char_length(trim(name)) between 2 and 160),
 role_label text not null check(role_label in ('owner','employee','contractor','guest','other')),
 created_by uuid not null,request_key uuid not null, created_at timestamptz not null default clock_timestamp(),
 unique(created_by,request_key)
);
create table proguard_private.nautical_credentials(
 id uuid primary key default gen_random_uuid(),pilot_id uuid not null references proguard_private.nautical_pilots(id),
 kind text not null check(kind in ('CHA','CIR','CERTIFICATE','OTHER')),
 category text not null check(char_length(trim(category)) between 2 and 100),
 document_number text check(char_length(document_number)<=100),
 issuer text check(char_length(issuer)<=160),issued_on date,expires_on date,
 expiry_status text not null check(expiry_status in ('dated','unknown','no_expiry_recorded')),
 evidence text not null check(char_length(trim(evidence)) between 3 and 500),
 version bigint not null default 1,updated_by uuid not null,updated_at timestamptz not null default clock_timestamp(),
 check((expiry_status='dated')=(expires_on is not null)),check(issued_on is null or expires_on is null or issued_on<=expires_on),
 unique(pilot_id,kind,category)
);
create table proguard_private.nautical_pilot_events(id uuid primary key default gen_random_uuid(),pilot_id uuid not null references proguard_private.nautical_pilots(id),actor_id uuid not null,operation text not null,created_at timestamptz not null default clock_timestamp(),detail jsonb not null default '{}'::jsonb);
alter table proguard_private.nautical_pilots enable row level security;
alter table proguard_private.nautical_credentials enable row level security;
alter table proguard_private.nautical_pilot_events enable row level security;
revoke all on proguard_private.nautical_pilots,proguard_private.nautical_credentials,proguard_private.nautical_pilot_events from public,anon,authenticated;
create index nautical_pilots_scope on proguard_private.nautical_pilots(department_id);
create index nautical_credentials_expiry on proguard_private.nautical_credentials(expires_on);
alter table proguard_private.nautical_cycles add column pilot_id uuid references proguard_private.nautical_pilots(id);
create function proguard_private.nautical_pilot_create(p_department uuid,p_name text,p_role text,p_key uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare a uuid:=auth.uid(); v_id uuid; existing proguard_private.nautical_pilots%rowtype;
begin
 if a is null or p_key is null or not proguard_private.nautical_access(p_department) or not public.can_manage_catalog(p_department) then raise exception 'Manager access required' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended('pilot:'||a::text||':'||p_key::text,0));
 select * into existing from proguard_private.nautical_pilots where created_by=a and request_key=p_key;
 if found then if (existing.department_id,existing.name,existing.role_label) is distinct from (p_department,trim(p_name),p_role) then raise exception 'Reference conflict' using errcode='23505';end if;return existing.id;end if;
 insert into proguard_private.nautical_pilots(department_id,name,role_label,created_by,request_key) values(p_department,trim(p_name),p_role,a,p_key) returning id into v_id;
 insert into proguard_private.nautical_pilot_events(pilot_id,actor_id,operation) values(v_id,a,'pilot_registered');return v_id;
end;$$;
create function proguard_private.nautical_credential_save(p_pilot uuid,p_kind text,p_category text,p_number text,p_issuer text,p_issue date,p_expiry date,p_status text,p_evidence text,p_version bigint) returns uuid language plpgsql security definer set search_path='' as $$
declare a uuid:=auth.uid(); d uuid; c proguard_private.nautical_credentials%rowtype; v_id uuid;
begin
 select department_id into d from proguard_private.nautical_pilots where id=p_pilot for update;
 if a is null or not found or not proguard_private.nautical_access(d) or not public.can_manage_catalog(d) then raise exception 'Manager access required' using errcode='42501';end if;
 if p_kind='CHA' and p_category not in ('Arrais-Amador','Mestre-Amador','Capitão-Amador','Motonauta','Veleiro') then raise exception 'Invalid amateur category' using errcode='22023';end if;
 select * into c from proguard_private.nautical_credentials where pilot_id=p_pilot and kind=p_kind and category=trim(p_category) for update;
 if found then
  if c.version is distinct from p_version then raise exception 'Version conflict' using errcode='23514';end if;
  update proguard_private.nautical_credentials set document_number=nullif(trim(p_number),''),issuer=nullif(trim(p_issuer),''),issued_on=p_issue,expires_on=p_expiry,expiry_status=p_status,evidence=trim(p_evidence),version=version+1,updated_by=a,updated_at=clock_timestamp() where id=c.id returning id into v_id;
 else
  if p_version is distinct from 0 then raise exception 'Version conflict' using errcode='23514';end if;
  insert into proguard_private.nautical_credentials(pilot_id,kind,category,document_number,issuer,issued_on,expires_on,expiry_status,evidence,updated_by) values(p_pilot,p_kind,trim(p_category),nullif(trim(p_number),''),nullif(trim(p_issuer),''),p_issue,p_expiry,p_status,trim(p_evidence),a) returning id into v_id;
 end if;
 insert into proguard_private.nautical_pilot_events(pilot_id,actor_id,operation,detail) values(p_pilot,a,'credential_saved',jsonb_build_object('credential_id',v_id,'kind',p_kind,'category',p_category,'expires_on',p_expiry,'expiry_status',p_status));return v_id;
end;$$;
create function proguard_private.nautical_assign_pilot(p_vessel uuid,p_pilot uuid,p_version bigint) returns boolean language plpgsql security definer set search_path='' as $$
declare v proguard_private.nautical_vessels%rowtype; c uuid;
begin
 select * into v from proguard_private.nautical_vessels where id=p_vessel for update;
 if auth.uid() is null or not found or not proguard_private.nautical_access(v.department_id) then raise exception 'Access denied' using errcode='42501';end if;
 if v.version<>p_version or not exists(select 1 from proguard_private.nautical_pilots where id=p_pilot and department_id=v.department_id) then raise exception 'Invalid pilot or version' using errcode='23514';end if;
 update proguard_private.nautical_cycles set pilot_id=p_pilot,version=version+1 where vessel_id=v.id and stage<>'returned' returning id into c;
 if c is null then raise exception 'Open cycle required' using errcode='23514';end if;
 update proguard_private.nautical_vessels set version=version+1,updated_at=clock_timestamp() where id=v.id;
 insert into proguard_private.nautical_events(vessel_id,cycle_id,actor_id,source,operation,detail) values(v.id,c,auth.uid(),'erp','pilot_assigned',jsonb_build_object('pilot_id',p_pilot));return true;
end;$$;
create function proguard_private.nautical_alert_rows(p_days int)
returns table(department_id uuid,entity_type text,entity_id uuid,entity_name text,category text,code text,label text,severity text,due_date date,days_left integer,detail text) language sql stable set search_path='' as $$
with today as(select (now() at time zone 'America/Fortaleza')::date d), vessels as (
 select v.*,c.stage,c.planned_departure,c.planned_return,c.pilot_id,c.occupancy,c.responsible,c.destination from proguard_private.nautical_vessels v left join lateral (select * from proguard_private.nautical_cycles q where q.vessel_id=v.id order by requested_at desc limit 1)c on true
), dates as (
 select v.department_id,'vessel'::text entity_type,v.id entity_id,v.name entity_name,x.category,x.code,x.label,(v.technical_profile->>x.field)::date due_date
 from vessels v cross join (values
 ('document','title_expiry','title_expiry','Título de inscrição / registro'),('document','csn_expiry','csn_expiry','Certificado de Segurança da Navegação'),('document','crew_certificate_expiry','crew_certificate_expiry','Cartão de Tripulação de Segurança'),('document','radio_expiry','radio_expiry','Licença de rádio'),('document','insurance_expiry','insurance_expiry','Apólice de seguro'),('document','dpem_expiry','dpem_expiry','DPEM (quando aplicável)'),('document','next_survey','next_survey','Vistoria programada'),
 ('maintenance','extinguishers_expiry','extinguishers_expiry','Revisão dos extintores'),('maintenance','signals_expiry','signals_expiry','Validade dos sinalizadores'),('maintenance','next_maintenance','next_maintenance','Revisão geral'),('maintenance','motor_1_next_service','motor_1_next_service','Revisão do motor 1'),('maintenance','motor_2_next_service','motor_2_next_service','Revisão do motor 2'),('maintenance','motor_3_next_service','motor_3_next_service','Revisão do motor 3'),('maintenance','motor_4_next_service','motor_4_next_service','Revisão do motor 4'),('maintenance','warranty_expiry','warranty_expiry','Garantia')
 ) x(category,code,field,label) where v.technical_profile ? x.field
 union all select p.department_id,'pilot',p.id,p.name,'pilot','credential_expiry',c.kind||' · '||c.category,c.expires_on from proguard_private.nautical_pilots p join proguard_private.nautical_credentials c on c.pilot_id=p.id where c.expiry_status='dated'
), dated as (
 select d.department_id,d.entity_type,d.entity_id,d.entity_name,d.category,d.code,d.label,case when d.due_date<t.d then 'critical' else 'warning' end severity,d.due_date,d.due_date-t.d days_left,'Data registrada no ERP; conferir documento original.'::text detail from dates d cross join today t where d.due_date<=t.d+greatest(1,least(p_days,90))
), other as (
 select v.department_id,'vessel'::text entity_type,v.id entity_id,v.name entity_name,x.category,x.code,x.label,x.severity,null::date due_date,null::int days_left,x.detail from vessels v cross join lateral (values
 ('document','document_unknown','Documentação sem validade registrada','info','Conferir aplicabilidade e data do documento; ausência não significa irregularidade.',not (v.technical_profile ?| array['title_expiry','csn_expiry','crew_certificate_expiry','radio_expiry','insurance_expiry','dpem_expiry','next_survey'])),
 ('maintenance','engine_due','Giro Motor pendente','warning','Periodicidade cadastrada atingida ou sem teste registrado.',v.engine_interval_days is not null and (v.last_engine_turn is null or v.last_engine_turn+make_interval(days=>v.engine_interval_days)<=now())),
 ('maintenance','engine_unknown','Periodicidade do Giro Motor não definida','info','Definir periodicidade conforme orientação técnica.',v.engine_interval_days is null),
 ('operation','fuel_low','Combustível abaixo do limite','warning','Nível registrado atingiu o limite configurado.',v.fuel_warning_percent is not null and v.fuel_percent is not null and v.fuel_percent<=v.fuel_warning_percent),
 ('operation','fuel_unknown','Combustível não informado','info','Registrar nível ou volume disponível.',v.fuel_percent is null and v.fuel_liters is null),
 ('operation','return_late','Retorno previsto ultrapassado','critical','Embarcação continua marcada como navegando; verificar com responsável.',v.stage='navigating' and v.planned_return<now()),
 ('operation','departure_late','Saída prevista ultrapassada','warning','Solicitação, preparação ou prontidão ainda não evoluiu para saída.',v.stage in ('requested','preparing','ready') and v.planned_departure<now()),
 ('operation','pilot_unassigned','Piloto não vinculado à saída','warning','Vincular um piloto cadastrado e conferir habilitação.',v.stage in ('ready','navigating') and v.pilot_id is null),
 ('operation','trip_incomplete','Dados de saída incompletos','info','Conferir ocupação, destino e responsável.',v.stage in ('requested','preparing','ready','navigating') and (v.occupancy is null or v.destination is null or v.responsible is null)),
 ('operation','capacity_unknown','Capacidade máxima não informada','info','Registrar lotação autorizada conforme documento.',v.capacity is null)
 ) x(category,code,label,severity,detail,active) where x.active
 union all select p.department_id,'pilot',p.id,p.name,'pilot','credential_unknown','Habilitação sem validade confirmada','info',null,null,'Nenhuma habilitação cadastrada ou documento sem data de validade confirmada.' from proguard_private.nautical_pilots p where not exists(select 1 from proguard_private.nautical_credentials c where c.pilot_id=p.id) or exists(select 1 from proguard_private.nautical_credentials c where c.pilot_id=p.id and c.expiry_status='unknown')
 union all select v.department_id,'vessel',v.id,v.name,'operation','assigned_pilot_review','Piloto vinculado requer conferência','critical',null,null,'Há habilitação vencida registrada para o piloto vinculado; conferir qual documento é aplicável à operação.' from vessels v where v.stage in ('ready','navigating') and exists(select 1 from proguard_private.nautical_credentials c cross join today t where c.pilot_id=v.pilot_id and c.expires_on<t.d)
 union all select v.department_id,'vessel',v.id,v.name,'operation','finance_pending','Pendências financeiras vinculadas','warning',null,null,'Há saldo a receber em aberto. Consulte o Financeiro.' from vessels v where exists(select 1 from proguard_private.nautical_finance_links l join public.finance_obligations f on f.id=l.obligation_id where l.vessel_id=v.id and f.amount_minor>coalesce((select sum(m.amount_minor) from public.finance_cash_movements m where m.obligation_id=f.id),0))
)
select * from dated union all select * from other
$$;
create function proguard_private.nautical_insights(p_days int) returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not exists(select 1 from public.memberships where user_id=auth.uid() and active) or p_days is null or p_days not between 1 and 90 then raise exception 'Access or horizon invalid' using errcode='42501';end if;
 return jsonb_build_object('days',p_days,'as_of',(now() at time zone 'America/Fortaleza')::date,
 'alerts',coalesce((select jsonb_agg(to_jsonb(x)) from (select a.*,d.name department from proguard_private.nautical_alert_rows(p_days) a join public.departments d on d.id=a.department_id where proguard_private.nautical_access(a.department_id) order by case a.severity when 'critical' then 0 when 'warning' then 1 else 2 end,a.due_date nulls last,a.entity_name limit 1000)x),'[]'::jsonb),
 'counts', (select jsonb_build_object('total',count(*),'critical',count(*) filter(where severity='critical'),'warning',count(*) filter(where severity='warning'),'info',count(*) filter(where severity='info'),'vessels_expired',count(distinct entity_id) filter(where category='document' and severity='critical'),'vessels_soon',count(distinct entity_id) filter(where category='document' and severity='warning'),'pilots_expired',count(distinct entity_id) filter(where category='pilot' and severity='critical'),'pilots_soon',count(distinct entity_id) filter(where category='pilot' and severity='warning')) from proguard_private.nautical_alert_rows(p_days) where proguard_private.nautical_access(department_id)),
 'pilots',coalesce((select jsonb_agg(to_jsonb(x)) from (select p.id,p.name,p.department_id,d.name department,p.role_label,coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'kind',c.kind,'category',c.category,'issued_on',c.issued_on,'expires_on',c.expires_on,'expiry_status',c.expiry_status,'version',c.version,'document_number',case when public.can_manage_catalog(p.department_id) then c.document_number else null end,'issuer',c.issuer,'evidence',case when public.can_manage_catalog(p.department_id) then c.evidence else null end) order by c.kind,c.category) from proguard_private.nautical_credentials c where c.pilot_id=p.id),'[]'::jsonb) credentials,public.can_manage_catalog(p.department_id) can_manage from proguard_private.nautical_pilots p join public.departments d on d.id=p.department_id where proguard_private.nautical_access(p.department_id) order by p.name limit 500)x),'[]'::jsonb),
 'departments',coalesce((select jsonb_agg(jsonb_build_object('id',id,'name',name,'can_manage',public.can_manage_catalog(id))) from public.departments where proguard_private.nautical_access(id)),'[]'::jsonb));
end;$$;
create function public.nautical_insights(p_days int) returns jsonb language sql stable security invoker set search_path='' as $$select proguard_private.nautical_insights(p_days)$$;
create function public.nautical_pilot_create(p_department uuid,p_name text,p_role text,p_key uuid) returns uuid language sql security invoker set search_path='' as $$select proguard_private.nautical_pilot_create(p_department,p_name,p_role,p_key)$$;
create function public.nautical_credential_save(p_pilot uuid,p_kind text,p_category text,p_number text,p_issuer text,p_issue date,p_expiry date,p_status text,p_evidence text,p_version bigint) returns uuid language sql security invoker set search_path='' as $$select proguard_private.nautical_credential_save(p_pilot,p_kind,p_category,p_number,p_issuer,p_issue,p_expiry,p_status,p_evidence,p_version)$$;
create function public.nautical_assign_pilot(p_vessel uuid,p_pilot uuid,p_version bigint) returns boolean language sql security invoker set search_path='' as $$select proguard_private.nautical_assign_pilot(p_vessel,p_pilot,p_version)$$;
revoke execute on function proguard_private.nautical_alert_rows(int),proguard_private.nautical_insights(int),proguard_private.nautical_pilot_create(uuid,text,text,uuid),proguard_private.nautical_credential_save(uuid,text,text,text,text,date,date,text,text,bigint),proguard_private.nautical_assign_pilot(uuid,uuid,bigint),public.nautical_insights(int),public.nautical_pilot_create(uuid,text,text,uuid),public.nautical_credential_save(uuid,text,text,text,text,date,date,text,text,bigint),public.nautical_assign_pilot(uuid,uuid,bigint) from public,anon,authenticated;
grant execute on function proguard_private.nautical_insights(int),proguard_private.nautical_pilot_create(uuid,text,text,uuid),proguard_private.nautical_credential_save(uuid,text,text,text,text,date,date,text,text,bigint),proguard_private.nautical_assign_pilot(uuid,uuid,bigint),public.nautical_insights(int),public.nautical_pilot_create(uuid,text,text,uuid),public.nautical_credential_save(uuid,text,text,text,text,date,date,text,text,bigint),public.nautical_assign_pilot(uuid,uuid,bigint) to authenticated;
alter table proguard_private.ops_alerts drop constraint ops_alerts_kind_check;
alter table proguard_private.ops_alerts add constraint ops_alerts_kind_check check(kind in ('booking_upcoming','payment_pending','quote_expiring','quote_expired','task_overdue','maintenance_overdue','inbox_waiting','delivery_uncertain','finance_overdue','settlement_pending','nautical_documents','nautical_pilots','nautical_operations'));
CREATE OR REPLACE FUNCTION proguard_private.ops_scan()
 RETURNS integer
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare r record;old proguard_private.ops_alerts%rowtype;n integer:=0;
begin
 for r in
 with candidates as (
 select department_id,'booking_upcoming' kind,count(*) n from proguard_private.bookings where status='CONFIRMED' and service_start>now() and service_start<=now()+interval '24 hours' group by department_id
 union all select department_id,'payment_pending',count(*) from proguard_private.bookings where status='PENDING_PAYMENT' and hold_expires_at>now() group by department_id
 union all select department_id,'quote_expiring',count(*) from proguard_private.mary_sales_quotes where status='offered' and expires_at>now() and expires_at<=now()+interval '10 minutes' group by department_id
 union all select department_id,'quote_expired',count(*) from proguard_private.mary_sales_quotes where status='offered' and expires_at<=now() and expires_at>now()-interval '24 hours' group by department_id
 union all select department_id,'task_overdue',count(*) from public.operational_tasks where status in ('open','in_progress') and due_at<now() group by department_id
 union all select department_id,'maintenance_overdue',count(*) from public.maintenance_orders where status in ('planned','in_progress') and planned_end<now() group by department_id
 union all select department_id,'inbox_waiting',count(*) from proguard_private.channel_inbox where department_id is not null and status in ('queued','review_required') and received_at<now()-interval '15 minutes' and not exists(select 1 from proguard_private.meta_outbound o where o.inbox_id=channel_inbox.id and o.status='accepted' and o.provider_status is distinct from 'failed') group by department_id
 union all select department_id,'delivery_uncertain',count(*) from proguard_private.meta_outbound where status='uncertain' group by department_id
 union all select department_id,'finance_overdue',count(*) from public.finance_obligations o where due_date<(now() at time zone 'America/Fortaleza')::date and amount_minor>coalesce((select sum(c.amount_minor) from public.finance_cash_movements c where c.obligation_id=o.id and c.department_id=o.department_id and c.direction=o.direction),0) group by department_id
 union all select department_id,'settlement_pending',count(*) from public.finance_settlement_requests where status='pending' group by department_id
 union all select department_id,case when category='document' then 'nautical_documents' when category='pilot' then 'nautical_pilots' else 'nautical_operations' end,count(*) from proguard_private.nautical_alert_rows(30) where severity in ('critical','warning') and code not in ('finance_pending','finance_overdue') group by 1,2
 )
 select coalesce(c.department_id,a.department_id) department_id,coalesce(c.kind,a.kind) kind,coalesce(c.n,0) n from candidates c full join proguard_private.ops_alerts a on a.department_id=c.department_id and a.kind=c.kind
 loop
 select * into old from proguard_private.ops_alerts where department_id=r.department_id and kind=r.kind for update;
 if not found then
 insert into proguard_private.ops_alerts(department_id,kind,occurrence_count,state) values(r.department_id,r.kind,r.n,'open');
 insert into proguard_private.ops_alert_events(department_id,kind,revision,operation) values(r.department_id,r.kind,1,'opened');n:=n+1;
 elsif old.occurrence_count<>r.n then
 update proguard_private.ops_alerts set occurrence_count=r.n,revision=revision+1,state=case when r.n=0 then 'resolved' else 'open' end,updated_at=clock_timestamp(),actor_id=null,reviewed_at=null where department_id=r.department_id and kind=r.kind;
 insert into proguard_private.ops_alert_events(department_id,kind,revision,operation) values(r.department_id,r.kind,old.revision+1,case when r.n=0 then 'resolved' else 'changed' end);n:=n+1;
 end if;
 end loop;
 return n;
end; $function$
;
CREATE OR REPLACE FUNCTION proguard_private.mary_proactive_tick()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r record; v_job record; t record; v_id uuid; v_task uuid; tasks integer:=0; sent integer:=0;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Service required' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended('mary-proactive',0));
 update proguard_private.mary_proactive_jobs j set state='resolved',resolved_at=clock_timestamp() where j.state='open' and not exists(select 1 from proguard_private.ops_alerts a where a.department_id=j.department_id and a.kind=j.kind and a.state in ('open','escalated') and a.occurrence_count>0);
 for r in select a.* from proguard_private.ops_alerts a where a.state in ('open','escalated') and a.occurrence_count>0
 and a.kind in ('booking_upcoming','payment_pending','quote_expiring','quote_expired','maintenance_overdue','inbox_waiting','delivery_uncertain','finance_overdue','settlement_pending','nautical_documents','nautical_pilots','nautical_operations')
 and not exists(select 1 from proguard_private.mary_proactive_jobs j where j.department_id=a.department_id and j.kind=a.kind and (j.state='open' or j.source_revision=a.revision))
 order by a.first_seen limit 30 loop
  v_id:=null;
  insert into proguard_private.mary_proactive_jobs(department_id,kind,source_revision) values(r.department_id,r.kind,r.revision) on conflict do nothing returning id into v_id;
  if v_id is null then continue;end if;
  -- Only reversible task creation, no changes to bookings, money, permissions or actual financial records.
  if r.kind in ('maintenance_overdue','inbox_waiting','delivery_uncertain','booking_upcoming','quote_expiring','quote_expired','nautical_documents','nautical_pilots','nautical_operations') then
   insert into public.operational_tasks(department_id,title,description,created_by,mary_system_source)
   values(r.department_id,case r.kind when 'maintenance_overdue' then 'Mary · Conferir manutenção atrasada' when 'inbox_waiting' then 'Mary · Revisar atendimentos pendentes' when 'delivery_uncertain' then 'Mary · Verificar entregas incertas' when 'booking_upcoming' then 'Mary · Preparar próximas reservas' when 'quote_expiring' then 'Mary · Revisar cotações a vencer' when 'nautical_documents' then 'Mary · Revisar documentos náuticos' when 'nautical_pilots' then 'Mary · Conferir habilitações dos pilotos' when 'nautical_operations' then 'Mary · Revisar alertas da operação náutica' else 'Mary · Revisar cotações expiradas' end,'Tarefa automática gerada por alerta operacional do ERP. Consulte a Central de Autonomia e o módulo de origem; nenhuma cobrança, alteração de reserva ou aprovação foi executada.',null,v_id)
   returning id into v_task;
   update proguard_private.mary_proactive_jobs set task_id=v_task where id=v_id;
   insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(null,v_task,'operational_task','mary_system_created');tasks:=tasks+1;
  end if;
 end loop;
 for v_job in select x.* from proguard_private.mary_proactive_jobs x where x.state='open' and not exists(select 1 from proguard_private.meta_outbound o where o.auto_proactive_id=x.id) order by x.created_at limit 30 loop
  select * into t from proguard_private.mary_proactive_target(v_job.id,null);
  if not found then continue;end if;
  -- At most 3 proactive notices per recipient per rolling day and at least 30 minutes apart.
  if (select count(*) from proguard_private.meta_outbound o where o.thread_id=t.thread_id and o.auto_proactive_id is not null and o.created_at>now()-interval '24 hours')>=3 or exists(select 1 from proguard_private.meta_outbound o where o.thread_id=t.thread_id and o.auto_proactive_id is not null and o.created_at>now()-interval '30 minutes') then continue;end if;
  v_id:=null;
  insert into proguard_private.meta_outbound(thread_id,department_id,channel,account_ref,recipient_ref,sender_ref,kind,body,asset_id,asset_snapshot,status,request_key,created_by,approved_by,approved_at,auto_proactive_id,expires_at)
  values(t.thread_id,t.department_id,t.channel,t.account_ref,t.recipient_ref,t.sender_ref,t.kind,t.body,t.asset_id,t.asset_snapshot,'queued',gen_random_uuid(),null,null,clock_timestamp(),v_job.id,clock_timestamp()+interval '5 minutes') on conflict do nothing returning id into v_id;
  if v_id is null then continue;end if;
  if not proguard_private.mary_proactive_eligible(v_id) then update proguard_private.meta_outbound set status='cancelled',error_code='proactive_ineligible' where id=v_id;else sent:=sent+1;end if;
  insert into proguard_private.meta_send_audit(outbound_id,operation) values(v_id,'mary_proactive_evaluated');
 end loop;
 return jsonb_build_object('tasks_created',tasks,'notifications_queued',sent);
end;$function$
;

