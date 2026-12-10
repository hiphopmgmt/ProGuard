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
 and a.kind in ('booking_upcoming','payment_pending','quote_expiring','quote_expired','maintenance_overdue','inbox_waiting','delivery_uncertain','finance_overdue','settlement_pending')
 and not exists(select 1 from proguard_private.mary_proactive_jobs j where j.department_id=a.department_id and j.kind=a.kind and (j.state='open' or j.source_revision=a.revision))
 order by a.first_seen limit 30 loop
  v_id:=null;
  insert into proguard_private.mary_proactive_jobs(department_id,kind,source_revision) values(r.department_id,r.kind,r.revision) on conflict do nothing returning id into v_id;
  if v_id is null then continue;end if;
  -- Only reversible task creation, no changes to bookings, money, permissions or actual financial records.
  if r.kind in ('maintenance_overdue','inbox_waiting','delivery_uncertain','booking_upcoming','quote_expiring','quote_expired') then
   insert into public.operational_tasks(department_id,title,description,created_by,mary_system_source)
   values(r.department_id,case r.kind when 'maintenance_overdue' then 'Mary · Conferir manutenção atrasada' when 'inbox_waiting' then 'Mary · Revisar atendimentos pendentes' when 'delivery_uncertain' then 'Mary · Verificar entregas incertas' when 'booking_upcoming' then 'Mary · Preparar próximas reservas' when 'quote_expiring' then 'Mary · Revisar cotações a vencer' else 'Mary · Revisar cotações expiradas' end,'Tarefa automática gerada por alerta operacional do ERP. Consulte a Central de Autonomia e o módulo de origem; nenhuma cobrança, alteração de reserva ou aprovação foi executada.',null,v_id)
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
CREATE OR REPLACE FUNCTION proguard_private.mary_decide_action(p_id uuid, p_fingerprint text, p_decision text, p_note text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a uuid:=auth.uid(); r proguard_private.mary_action_approvals%rowtype; x jsonb; out jsonb; v_id uuid; s record; v_code text;
begin
 if a is null or not proguard_private.ops_is_admin() then raise exception 'Super admin MFA required' using errcode='42501';end if;
 if p_decision not in ('approve','reject') or char_length(trim(coalesce(p_note,''))) not between 3 and 500 then raise exception 'Explicit decision and reason required' using errcode='22023';end if;
 select * into r from proguard_private.mary_action_approvals where id=p_id for update;
 if not found or p_fingerprint is distinct from r.fingerprint then raise exception 'Request missing or changed' using errcode='23514';end if;
 if r.state<>'pending' then return jsonb_build_object('state',r.state,'result',r.result);end if;
 if r.expires_at<=clock_timestamp() then
  update proguard_private.mary_action_approvals set state='expired',decided_at=clock_timestamp() where id=r.id;
  insert into proguard_private.mary_action_events(request_id,actor_id,event) values(r.id,a,'expired');return jsonb_build_object('state','expired');
 end if;
 if p_decision='reject' then
  update proguard_private.mary_action_approvals set state='rejected',decided_by=a,decided_at=clock_timestamp(),decision_note=trim(p_note) where id=r.id;
  insert into proguard_private.mary_action_events(request_id,actor_id,event) values(r.id,a,'rejected');return jsonb_build_object('state','rejected');
 end if;
 x:=r.payload;
 begin
  select * into s from proguard_private.mary_action_scope(r.operation,x);
  if s.dept<>r.department_id or s.risk<>r.risk or not exists(select 1 from public.memberships m where m.user_id=r.requester and m.active and (m.role='admin' or (m.department_id=s.dept and ((r.operation in ('finance_draft','finance_close','create_checkout') and m.role='finance') or (r.operation in ('move_inventory','create_marketing_plan','retire_service') and m.role='manager') or (r.operation in ('request_purchase','create_mary_quote','cancel_booking','release_booking') and m.role in ('manager','operator')))))) or r.fingerprint<>encode(sha256(convert_to(jsonb_build_array(r.operation,x)::text,'UTF8')),'hex') then raise exception 'Scope changed' using errcode='42501';end if;
  -- No dynamic SQL. Existing domain functions re-check state, identity, permission and constraints.
  case r.operation
   when 'finance_draft' then
    insert into public.finance_drafts(department_id,direction,amount_minor,due_date,description,mary_request_key,created_by)
    values(s.dept,x->>'direction',(x->>'amount_minor')::bigint,(x->>'due_date')::date,x->>'description','mary-approval:'||r.id::text,a) returning id into v_id;out:=jsonb_build_object('id',v_id,'status','draft');
   when 'finance_close' then out:=to_jsonb(proguard_private.create_finance_close(s.dept,(x->>'p_from')::date,(x->>'p_to')::date,x->>'p_note'));
   when 'request_purchase' then out:=to_jsonb(proguard_private.request_purchase((x->>'p_supplier')::uuid,(x->>'p_item')::uuid,(x->>'p_quantity')::int,(x->>'p_unit_minor')::bigint,r.id));
   when 'move_inventory' then out:=to_jsonb(proguard_private.move_inventory((x->>'p_item')::uuid,x->>'p_kind',(x->>'p_quantity')::int,x->>'p_reference',r.id));
   when 'create_marketing_plan' then out:=to_jsonb(proguard_private.create_marketing_plan(s.dept,x->>'p_title',x->>'p_channel',x->>'p_objective',(x->>'p_start')::date,(x->>'p_end')::date,(x->>'p_budget')::bigint,r.id));
   when 'create_mary_quote' then out:=to_jsonb(proguard_private.create_mary_quote((x->>'p_customer')::uuid,(x->>'p_service')::uuid,(x->>'p_resource')::uuid,(x->>'p_start')::timestamptz,(x->>'p_end')::timestamptz,(x->>'p_party')::int,null,r.id));
   when 'cancel_booking' then out:=proguard_private.advance_booking((x->>'p_id')::uuid,(x->>'p_version')::bigint,'CANCEL',x->>'p_reason');
   when 'release_booking' then out:=proguard_private.release_booking_hold((x->>'p_id')::uuid,(x->>'p_version')::bigint);
   when 'retire_service' then out:=to_jsonb(proguard_private.manage_catalog('retire',jsonb_build_object('service_id',x->>'p_service')));
   when 'assign_staff' then out:=to_jsonb(proguard_private.admin_assign_staff((x->>'p_user')::uuid,x->>'p_role',s.dept,(x->>'p_active')::boolean,x->>'p_expected',x->>'p_evidence'));
   when 'pause_channel' then out:=to_jsonb(proguard_private.pause_ops_channel(x->>'p_channel',s.dept));
   when 'create_checkout' then out:=to_jsonb(public.request_payment_checkout_mode((x->>'p_obligation')::uuid,(x->>'p_live')::boolean));
   else raise exception 'Unknown tool' using errcode='22023';
  end case;
  if out is null or out='null'::jsonb or out='false'::jsonb then raise exception 'Operation not confirmed' using errcode='23514';end if;
 exception when others then
  get stacked diagnostics v_code=returned_sqlstate;
  update proguard_private.mary_action_approvals set state='failed',decided_by=a,decided_at=clock_timestamp(),decision_note=trim(p_note),result=jsonb_build_object('code',v_code) where id=r.id;
  insert into proguard_private.mary_action_events(request_id,actor_id,event,detail) values(r.id,a,'failed',jsonb_build_object('code',v_code));
  return jsonb_build_object('state','failed','code',v_code);
 end;
 update proguard_private.mary_action_approvals set state='executed',decided_by=a,decided_at=clock_timestamp(),decision_note=trim(p_note),result=out where id=r.id;
 insert into proguard_private.mary_action_events(request_id,actor_id,event) values(r.id,a,'approved_and_executed');
 return jsonb_build_object('state','executed','result',out);
end;$function$
;
