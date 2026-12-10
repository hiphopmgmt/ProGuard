
CREATE OR REPLACE FUNCTION proguard_private.mary_action_scope(p_operation text, p_args jsonb)
 RETURNS TABLE(dept uuid, risk text)
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare d uuid; r text; keys text[]; actual text[];
begin
 if jsonb_typeof(p_args) is distinct from 'object' or octet_length(p_args::text)>12000 then raise exception 'Invalid request' using errcode='22023';end if;
 case p_operation
 when 'finance_draft' then
  r:='financial';keys:=array['department_id','direction','amount_minor','due_date','description','mary_request_key'];d:=(p_args->>'department_id')::uuid;
  if p_args->>'direction' not in ('payable','receivable') or coalesce((p_args->>'amount_minor')::bigint,0) not between 1 and 1000000000000 or char_length(trim(coalesce(p_args->>'description',''))) not between 1 and 500 or char_length(trim(coalesce(p_args->>'mary_request_key',''))) not between 1 and 100 or (p_args->>'due_date')::date is null then raise exception 'Invalid draft' using errcode='22023';end if;
 when 'finance_close' then r:='financial';keys:=array['p_dept','p_from','p_to','p_note'];d:=(p_args->>'p_dept')::uuid;
 when 'request_purchase' then r:='financial';keys:=array['p_supplier','p_item','p_quantity','p_unit_minor','p_key'];select department_id into d from public.inventory_items where id=(p_args->>'p_item')::uuid;
  if not exists(select 1 from public.suppliers where id=(p_args->>'p_supplier')::uuid and department_id=d) then raise exception 'Scope invalid' using errcode='42501';end if;
 when 'move_inventory' then r:='destructive';keys:=array['p_item','p_kind','p_quantity','p_reference','p_key'];select department_id into d from public.inventory_items where id=(p_args->>'p_item')::uuid;
 when 'create_marketing_plan' then r:='financial';keys:=array['p_dept','p_title','p_channel','p_objective','p_start','p_end','p_budget','p_key'];d:=(p_args->>'p_dept')::uuid;
 when 'create_mary_quote' then r:='financial';keys:=array['p_customer','p_service','p_resource','p_start','p_end','p_party','p_thread','p_key'];select department_id into d from proguard_private.services where id=(p_args->>'p_service')::uuid;
  if not exists(select 1 from public.customers where id=(p_args->>'p_customer')::uuid and department_id=d and archived_at is null) or not exists(select 1 from proguard_private.booking_resources where id=(p_args->>'p_resource')::uuid and department_id=d) or p_args->>'p_thread' is not null then raise exception 'Scope invalid' using errcode='42501';end if;
 when 'cancel_booking' then r:='destructive';keys:=array['p_id','p_version','p_reason'];select department_id into d from proguard_private.bookings where id=(p_args->>'p_id')::uuid;
 when 'release_booking' then r:='destructive';keys:=array['p_id','p_version'];select department_id into d from proguard_private.bookings where id=(p_args->>'p_id')::uuid;
 when 'retire_service' then r:='destructive';keys:=array['p_service'];select department_id into d from proguard_private.services where id=(p_args->>'p_service')::uuid;
 when 'assign_staff' then r:='security';keys:=array['p_user','p_role','p_dept','p_active','p_expected','p_evidence'];d:=(p_args->>'p_dept')::uuid;
 when 'pause_channel' then r:='security';keys:=array['p_channel','p_dept'];d:=(p_args->>'p_dept')::uuid;
 when 'create_checkout' then r:='financial';keys:=array['p_obligation','p_live'];select department_id into d from public.finance_obligations where id=(p_args->>'p_obligation')::uuid;
 when 'cancel_work_order' then r:='destructive';keys:=array['p_id','p_version','p_note'];select department_id into d from public.service_work_orders where id=(p_args->>'p_id')::uuid;
 when 'cancel_maintenance' then r:='destructive';keys:=array['p_id','p_note'];select department_id into d from public.maintenance_orders where id=(p_args->>'p_id')::uuid;
 when 'lose_opportunity' then r:='destructive';keys:=array['p_id','p_version','p_note'];select department_id into d from public.sales_opportunities where id=(p_args->>'p_id')::uuid;
 when 'archive_document' then r:='destructive';keys:=array['p_id','p_note'];select department_id into d from public.business_documents where id=(p_args->>'p_id')::uuid;
 when 'review_purchase' then r:='financial';keys:=array['p_id','p_decision','p_reason'];select department_id into d from public.purchase_orders where id=(p_args->>'p_id')::uuid;
 when 'review_finance_draft' then r:='financial';keys:=array['p_id','p_decision','p_reason'];select department_id into d from public.finance_drafts where id=(p_args->>'p_id')::uuid;
 when 'review_settlement' then r:='financial';keys:=array['p_id','p_decision','p_reason'];select department_id into d from public.finance_settlement_requests where id=(p_args->>'p_id')::uuid;
 when 'set_booking_terms' then r:='financial';keys:=array['p_id','p_version','p_total','p_required','p_reference'];select department_id into d from proguard_private.bookings where id=(p_args->>'p_id')::uuid;
 when 'submit_settlement' then r:='financial';keys:=array['p_obligation','p_amount','p_date','p_method','p_evidence'];select department_id into d from public.finance_obligations where id=(p_args->>'p_obligation')::uuid;
 when 'disable_partner' then r:='destructive';keys:=array['p_id'];select department_id into d from public.business_partners where id=(p_args->>'p_id')::uuid;
 else raise exception 'Unknown tool' using errcode='22023';
 end case;
 select array_agg(k order by k) into actual from jsonb_object_keys(p_args) k;
 if actual is distinct from (select array_agg(k order by k) from unnest(keys) k) then raise exception 'Invalid tool parameters' using errcode='22023';end if;
 if d is null or not exists(select 1 from public.departments where id=d) then raise exception 'Scope invalid' using errcode='42501';end if;
 return query select d,r;
end;$function$
;
CREATE OR REPLACE FUNCTION proguard_private.mary_request_action(p_operation text, p_args jsonb, p_key uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a uuid:=auth.uid(); m public.memberships%rowtype; s record; existing proguard_private.mary_action_approvals%rowtype; f text; v_id uuid;
begin
 if a is null or p_key is null then raise exception 'Staff access required' using errcode='42501';end if;
 select * into m from public.memberships where user_id=a and active;
 if not found or m.role not in ('admin','manager','operator','finance') or (m.role<>'operator' and auth.jwt()->>'aal' is distinct from 'aal2') then raise exception 'Staff access required' using errcode='42501';end if;
 select * into s from proguard_private.mary_action_scope(p_operation,p_args);
 if (m.role<>'admin' and m.department_id is distinct from s.dept) or (s.risk='security' and m.role<>'admin') or (p_operation in ('finance_draft','finance_close','create_checkout','review_finance_draft','review_settlement','submit_settlement') and not public.can_access_finance(s.dept)) or (p_operation in ('move_inventory','create_marketing_plan','retire_service','cancel_work_order','cancel_maintenance','archive_document','review_purchase','set_booking_terms','disable_partner') and not public.can_manage_catalog(s.dept)) or (p_operation in ('request_purchase','create_mary_quote','cancel_booking','release_booking','lose_opportunity') and not public.can_access_crm(s.dept)) then raise exception 'Tool access denied' using errcode='42501';end if;
 f:=encode(sha256(convert_to(jsonb_build_array(p_operation,p_args)::text,'UTF8')),'hex');
 perform pg_advisory_xact_lock(hashtextextended('mary-action:'||a::text||':'||p_key::text,0));
 select * into existing from proguard_private.mary_action_approvals where requester=a and request_key=p_key;
 if found then
  if existing.fingerprint<>f then raise exception 'Request changed' using errcode='23505';end if;
  return existing.id;
 end if;
 if (select count(*) from proguard_private.mary_action_approvals where requester=a and created_at>now()-interval '1 hour')>=30 then raise exception 'Request limit' using errcode='22023';end if;
 insert into proguard_private.mary_action_approvals(requester,department_id,operation,risk,payload,fingerprint,request_key) values(a,s.dept,p_operation,s.risk,p_args,f,p_key) returning id into v_id;
 insert into proguard_private.mary_action_events(request_id,actor_id,event) values(v_id,a,'requested');
 return v_id;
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
  if s.dept<>r.department_id or s.risk<>r.risk or not exists(select 1 from public.memberships m where m.user_id=r.requester and m.active and (m.role='admin' or (m.department_id=s.dept and ((r.operation in ('finance_draft','finance_close','create_checkout','review_finance_draft','review_settlement','submit_settlement') and m.role='finance') or (r.operation in ('move_inventory','create_marketing_plan','retire_service','cancel_work_order','cancel_maintenance','archive_document','review_purchase','set_booking_terms','disable_partner') and m.role='manager') or (r.operation in ('request_purchase','create_mary_quote','cancel_booking','release_booking','lose_opportunity') and m.role in ('manager','operator')))))) or r.fingerprint<>encode(sha256(convert_to(jsonb_build_array(r.operation,x)::text,'UTF8')),'hex') then raise exception 'Scope changed' using errcode='42501';end if;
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
   when 'cancel_work_order' then out:=to_jsonb(proguard_private.advance_work_order((x->>'p_id')::uuid,(x->>'p_version')::int,'cancelled',x->>'p_note'));
   when 'cancel_maintenance' then out:=to_jsonb(proguard_private.advance_maintenance((x->>'p_id')::uuid,'cancel',x->>'p_note'));
   when 'lose_opportunity' then out:=to_jsonb(proguard_private.advance_opportunity((x->>'p_id')::uuid,(x->>'p_version')::int,'lost',x->>'p_note',null));
   when 'archive_document' then out:=to_jsonb(proguard_private.review_business_document((x->>'p_id')::uuid,'archived',x->>'p_note'));
   when 'review_purchase' then out:=to_jsonb(proguard_private.review_purchase((x->>'p_id')::uuid,x->>'p_decision',x->>'p_reason'));
   when 'review_finance_draft' then out:=proguard_private.review_finance_draft((x->>'p_id')::uuid,x->>'p_decision',x->>'p_reason');
   when 'review_settlement' then out:=proguard_private.review_settlement((x->>'p_id')::uuid,x->>'p_decision',x->>'p_reason');
   when 'set_booking_terms' then out:=proguard_private.set_booking_terms((x->>'p_id')::uuid,(x->>'p_version')::bigint,(x->>'p_total')::bigint,(x->>'p_required')::bigint,x->>'p_reference');
   when 'submit_settlement' then out:=to_jsonb(proguard_private.submit_settlement((x->>'p_obligation')::uuid,(x->>'p_amount')::bigint,(x->>'p_date')::date,x->>'p_method',x->>'p_evidence',r.id));
   when 'disable_partner' then out:=to_jsonb(proguard_private.manage_partner('active',jsonb_build_object('id',x->>'p_id','active',false)));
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
create table proguard_private.mary_routine_receipts(
 actor_id uuid not null, request_key uuid not null, operation text not null, fingerprint text not null,
 result jsonb not null, created_at timestamptz not null default clock_timestamp(),
 primary key(actor_id,request_key)
);
alter table proguard_private.mary_routine_receipts enable row level security;
revoke all on proguard_private.mary_routine_receipts from public,anon,authenticated;
create or replace function proguard_private.mary_routine_action(p_operation text,p_args jsonb,p_key uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare a uuid:=auth.uid(); d uuid; m public.memberships%rowtype; f text; old proguard_private.mary_routine_receipts%rowtype; result jsonb; keys text[]; actual text[]; v_event text; v_version bigint;
begin
 if a is null or p_key is null or jsonb_typeof(p_args) is distinct from 'object' or octet_length(p_args::text)>12000 then raise exception 'Invalid request' using errcode='42501';end if;
 select * into m from public.memberships where user_id=a and active and role in ('admin','manager','operator');
 if not found or (m.role<>'operator' and auth.jwt()->>'aal' is distinct from 'aal2') then raise exception 'Staff access required' using errcode='42501';end if;
 case p_operation
 when 'work_order_start','work_order_complete' then keys:=array['p_id','p_version','p_note'];select department_id into d from public.service_work_orders where id=(p_args->>'p_id')::uuid;
 when 'opportunity_qualify','opportunity_proposal','opportunity_negotiate' then keys:=array['p_id','p_version','p_note','p_followup'];select department_id into d from public.sales_opportunities where id=(p_args->>'p_id')::uuid;
 when 'booking_checkin','booking_start','booking_complete' then keys:=array['p_id','p_version','p_reason'];select department_id into d from proguard_private.bookings where id=(p_args->>'p_id')::uuid;
 when 'asset_register' then keys:=array['p_dept','p_code','p_name','p_category','p_resource'];d:=(p_args->>'p_dept')::uuid;
 else raise exception 'Routine tool not allowed' using errcode='22023';
 end case;
 select array_agg(k order by k) into actual from jsonb_object_keys(p_args) k;
 if actual is distinct from (select array_agg(k order by k) from unnest(keys) k) then raise exception 'Invalid tool parameters' using errcode='22023';end if;
 if d is null or not public.can_access_crm(d) or (p_operation='asset_register' and not public.can_manage_catalog(d)) then raise exception 'Scope denied' using errcode='42501';end if;
 f:=encode(sha256(convert_to(jsonb_build_array(p_operation,p_args)::text,'UTF8')),'hex');
 perform pg_advisory_xact_lock(hashtextextended('mary-routine:'||a::text||':'||p_key::text,0));
 select * into old from proguard_private.mary_routine_receipts where actor_id=a and request_key=p_key;
 if found then if old.fingerprint<>f then raise exception 'Reference conflict' using errcode='23505';end if;return old.result;end if;
 if (select count(*) from proguard_private.mary_routine_receipts where actor_id=a and created_at>now()-interval '1 minute')>=20 then raise exception 'Rate limit' using errcode='22023';end if;
 case p_operation
 when 'work_order_start','work_order_complete' then
  v_event:=case when p_operation='work_order_start' then 'started' else 'completed' end;
  result:=jsonb_build_object('id',p_args->>'p_id','status',proguard_private.advance_work_order((p_args->>'p_id')::uuid,(p_args->>'p_version')::int,v_event,p_args->>'p_note'));
 when 'opportunity_qualify','opportunity_proposal','opportunity_negotiate' then
  v_event:=case p_operation when 'opportunity_qualify' then 'qualified' when 'opportunity_proposal' then 'proposal' else 'negotiation' end;
  result:=jsonb_build_object('id',p_args->>'p_id','status',proguard_private.advance_opportunity((p_args->>'p_id')::uuid,(p_args->>'p_version')::int,v_event,p_args->>'p_note',(p_args->>'p_followup')::date));
 when 'booking_checkin','booking_start','booking_complete' then
  v_event:=case p_operation when 'booking_checkin' then 'CHECK_IN' when 'booking_start' then 'START' else 'COMPLETE' end;
  result:=proguard_private.advance_booking((p_args->>'p_id')::uuid,(p_args->>'p_version')::bigint,v_event,p_args->>'p_reason');
 when 'asset_register' then
  result:=jsonb_build_object('id',proguard_private.register_asset(d,p_args->>'p_code',p_args->>'p_name',p_args->>'p_category',(p_args->>'p_resource')::uuid),'status','registered');
 end case;
 if result is null or result->>'id' is null or result->>'status' is null then raise exception 'Result not confirmed' using errcode='23514';end if;
 insert into proguard_private.mary_routine_receipts(actor_id,request_key,operation,fingerprint,result) values(a,p_key,p_operation,f,result);
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(a,(result->>'id')::uuid,'mary_routine',p_operation);
 return result;
end;$$;
create or replace function public.mary_routine_action(p_operation text,p_args jsonb,p_key uuid) returns jsonb language sql security invoker set search_path='' as $$select proguard_private.mary_routine_action(p_operation,p_args,p_key)$$;
revoke execute on function proguard_private.mary_routine_action(text,jsonb,uuid),public.mary_routine_action(text,jsonb,uuid) from public,anon,authenticated;
grant execute on function proguard_private.mary_routine_action(text,jsonb,uuid),public.mary_routine_action(text,jsonb,uuid) to authenticated;

