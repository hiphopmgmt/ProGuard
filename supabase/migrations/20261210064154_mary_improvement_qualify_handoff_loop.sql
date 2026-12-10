CREATE OR REPLACE FUNCTION proguard_private.mary_improvement_tick()
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare r record; old proguard_private.mary_improvement_queue%rowtype; n integer:=0; e integer:=0; v_case record;
begin
 if auth.jwt()->>'role' is distinct from 'service_role' then raise exception 'Worker required' using errcode='42501'; end if;
 perform pg_advisory_xact_lock(hashtextextended('mary-improvement-tick',0));
 if exists(select 1 from proguard_private.mary_improvement_runs where recorded_at>clock_timestamp()-interval '5 minutes') then return jsonb_build_object('status','throttled');end if;
 for v_case in
  select h.id from proguard_private.mary_handoff_cases h
  join proguard_private.mary_threads t on t.id=h.thread_id and t.state='review_only'
  join proguard_private.meta_channel_accounts a on a.channel=t.channel and a.provider_account_id=t.account_ref and a.provider_recipient_id=t.recipient_ref and a.department_id=t.department_id and a.active
  where h.state='pending' and h.priority='attention' and h.created_at<now()-interval '30 minutes'
  order by h.created_at,h.id limit 100 for update of h skip locked
 loop
  update proguard_private.mary_handoff_cases set priority='priority',updated_at=clock_timestamp() where id=v_case.id and state='pending' and priority='attention';
  if found then insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(null,v_case.id,'mary_handoff_case','mary_auto_sla_escalated');e:=e+1;end if;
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
end;$function$
;
