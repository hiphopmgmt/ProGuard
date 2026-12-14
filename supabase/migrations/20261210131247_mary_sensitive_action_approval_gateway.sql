
-- Mary: sensitive actions are immutable proposals, executed transactionally by a real MFA administrator.
create table proguard_private.mary_action_approvals(
 id uuid primary key default gen_random_uuid(),
 requester uuid not null,
 department_id uuid not null references public.departments(id),
 operation text not null,
 risk text not null check(risk in ('financial','destructive','security')),
 payload jsonb not null check(jsonb_typeof(payload)='object' and octet_length(payload::text)<=12000),
 fingerprint text not null check(fingerprint ~ '^[a-f0-9]{64}$'),
 request_key uuid not null,
 state text not null default 'pending' check(state in ('pending','executed','rejected','failed','expired')),
 created_at timestamptz not null default clock_timestamp(),
 expires_at timestamptz not null default clock_timestamp()+interval '24 hours',
 decided_by uuid,
 decided_at timestamptz,
 decision_note text,
 result jsonb,
 unique(requester,request_key)
);
alter table proguard_private.mary_action_approvals enable row level security;
revoke all on proguard_private.mary_action_approvals from public,anon,authenticated;
create index mary_action_approval_state_idx on proguard_private.mary_action_approvals(state,created_at desc);
create table proguard_private.mary_action_events(
 id uuid primary key default gen_random_uuid(), request_id uuid not null references proguard_private.mary_action_approvals(id),
 actor_id uuid, event text not null, created_at timestamptz not null default clock_timestamp(), detail jsonb not null default '{}'::jsonb
);
alter table proguard_private.mary_action_events enable row level security;
revoke all on proguard_private.mary_action_events from public,anon,authenticated;
create or replace function proguard_private.mary_action_scope(p_operation text,p_args jsonb)
returns table(dept uuid,risk text) language plpgsql stable set search_path='' as $$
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
 else raise exception 'Unknown tool' using errcode='22023';
 end case;
 select array_agg(k order by k) into actual from jsonb_object_keys(p_args) k;
 if actual is distinct from (select array_agg(k order by k) from unnest(keys) k) then raise exception 'Invalid tool parameters' using errcode='22023';end if;
 if d is null or not exists(select 1 from public.departments where id=d) then raise exception 'Scope invalid' using errcode='42501';end if;
 return query select d,r;
end;$$;
create or replace function proguard_private.mary_request_action(p_operation text,p_args jsonb,p_key uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare a uuid:=auth.uid(); m public.memberships%rowtype; s record; existing proguard_private.mary_action_approvals%rowtype; f text; v_id uuid;
begin
 if a is null or p_key is null then raise exception 'Staff access required' using errcode='42501';end if;
 select * into m from public.memberships where user_id=a and active;
 if not found or m.role not in ('admin','manager','operator','finance') or (m.role<>'operator' and auth.jwt()->>'aal' is distinct from 'aal2') then raise exception 'Staff access required' using errcode='42501';end if;
 select * into s from proguard_private.mary_action_scope(p_operation,p_args);
 if (m.role<>'admin' and m.department_id is distinct from s.dept) or (s.risk='security' and m.role<>'admin') or (p_operation in ('finance_draft','finance_close','create_checkout') and not public.can_access_finance(s.dept)) or (p_operation in ('move_inventory','create_marketing_plan','retire_service') and not public.can_manage_catalog(s.dept)) or (p_operation in ('request_purchase','create_mary_quote','cancel_booking','release_booking') and not public.can_access_crm(s.dept)) then raise exception 'Tool access denied' using errcode='42501';end if;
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
end;$$;
create or replace function proguard_private.mary_decide_action(p_id uuid,p_fingerprint text,p_decision text,p_note text)
returns jsonb language plpgsql security definer set search_path='' as $$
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
  if s.dept<>r.department_id or s.risk<>r.risk or not exists(select 1 from public.memberships m where m.user_id=r.requester and m.active and (m.role='admin' or m.department_id=s.dept)) or r.fingerprint<>encode(sha256(convert_to(jsonb_build_array(r.operation,x)::text,'UTF8')),'hex') then raise exception 'Scope changed' using errcode='42501';end if;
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
end;$$;
create or replace function proguard_private.mary_action_inbox()
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare a uuid:=auth.uid(); isadmin boolean:=proguard_private.ops_is_admin();
begin
 if a is null or not exists(select 1 from public.memberships where user_id=a and active) then raise exception 'Staff access required' using errcode='42501';end if;
 return coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select r.id,r.operation,r.risk,d.name department,r.fingerprint,r.payload,case when r.state='pending' and r.expires_at<=now() then 'expired' else r.state end state,r.created_at,r.expires_at,r.decided_at,r.result from proguard_private.mary_action_approvals r join public.departments d on d.id=r.department_id where isadmin or (r.requester=a and exists(select 1 from public.memberships m where m.user_id=a and m.active and (m.role='admin' or m.department_id=r.department_id))) order by r.created_at desc limit 100)x),'[]'::jsonb);
end;$$;
create or replace function public.mary_request_action(p_operation text,p_args jsonb,p_key uuid) returns uuid language sql security invoker set search_path='' as $$select proguard_private.mary_request_action(p_operation,p_args,p_key)$$;
create or replace function public.mary_decide_action(p_id uuid,p_fingerprint text,p_decision text,p_note text) returns jsonb language sql security invoker set search_path='' as $$select proguard_private.mary_decide_action(p_id,p_fingerprint,p_decision,p_note)$$;
create or replace function public.mary_action_inbox() returns jsonb language sql stable security invoker set search_path='' as $$select proguard_private.mary_action_inbox()$$;
revoke execute on function proguard_private.mary_action_scope(text,jsonb),proguard_private.mary_request_action(text,jsonb,uuid),proguard_private.mary_decide_action(uuid,text,text,text),proguard_private.mary_action_inbox() from public,anon,authenticated;
revoke execute on function public.mary_request_action(text,jsonb,uuid),public.mary_decide_action(uuid,text,text,text),public.mary_action_inbox() from public,anon,authenticated;
grant execute on function proguard_private.mary_request_action(text,jsonb,uuid),proguard_private.mary_decide_action(uuid,text,text,text),proguard_private.mary_action_inbox() to authenticated;
grant execute on function public.mary_request_action(text,jsonb,uuid),public.mary_decide_action(uuid,text,text,text),public.mary_action_inbox() to authenticated;

