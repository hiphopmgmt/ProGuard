
alter table proguard_private.meta_outbound add column nautical_direct_vessel_id uuid references proguard_private.nautical_vessels(id);
alter table proguard_private.meta_outbound add constraint nautical_direct_origin_check check(nautical_direct_vessel_id is null or (kind='text' and channel='whatsapp' and inbox_id is null and asset_id is null and auto_public_topic is null and auto_proactive_id is null and auto_knowledge_id is null and created_by is not null and approved_by is null));
create function proguard_private.nautical_direct_eligible(p_id uuid) returns boolean language sql stable set search_path='' as $$
 select exists(select 1 from proguard_private.meta_outbound o join proguard_private.nautical_vessels v on v.id=o.nautical_direct_vessel_id join public.customers c on c.id=v.owner_id and c.archived_at is null and c.department_id=v.department_id join proguard_private.mary_threads t on t.id=o.thread_id and t.department_id=v.department_id and t.channel='whatsapp' and t.account_ref='1172289471849809' and t.recipient_ref='1418409091364984' and (t.state='review_only' or (t.state='human_owned' and t.owner_id=o.created_by)) join proguard_private.meta_channel_accounts a on (a.channel,a.provider_account_id,a.provider_recipient_id,a.department_id)=(t.channel,t.account_ref,t.recipient_ref,t.department_id) and a.active and a.outbound_enabled
 where o.id=p_id and o.kind='text' and (o.channel,o.account_ref,o.recipient_ref,o.sender_ref,o.department_id)=(t.channel,t.account_ref,t.recipient_ref,t.sender_ref,t.department_id)
 and exists(select 1 from public.memberships m where m.user_id=o.created_by and m.active and (m.role='admin' or (m.role in ('manager','operator') and m.department_id=v.department_id)))
 and exists(select 1 from proguard_private.mary_customer_links l where l.thread_id=t.id and l.customer_id=v.owner_id and l.state='verified' and l.expires_at>now())
 and not exists(select 1 from proguard_private.mary_privacy_requests r where r.customer_id=v.owner_id and r.kind in ('deletion','anonymization','restriction'))
 and proguard_private.meta_allowed(t.id,'text',null))
$$;
create function proguard_private.nautical_send_customer(p_vessel uuid,p_body text,p_key uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare v proguard_private.nautical_vessels%rowtype; o uuid; a uuid:=auth.uid(); n integer; t uuid; prev proguard_private.meta_outbound%rowtype;
begin
 if a is null or p_key is null or char_length(trim(coalesce(p_body,''))) not between 1 and 1000 then raise exception 'Invalid message' using errcode='22023';end if;
 select * into v from proguard_private.nautical_vessels where id=p_vessel for update;
 if not found or not proguard_private.nautical_access(v.department_id) then raise exception 'Scope denied' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended(a::text||':'||p_key::text,0));
 select * into prev from proguard_private.meta_outbound where created_by=a and request_key=p_key;
 if found then if (prev.nautical_direct_vessel_id,prev.body) is distinct from (v.id,trim(p_body)) then raise exception 'Reference conflict' using errcode='23505';end if;return prev.id;end if;
 if (select count(*) from proguard_private.meta_outbound where created_by=a and nautical_direct_vessel_id is not null and created_at>now()-interval '1 minute')>=10 then raise exception 'Rate limit' using errcode='22023';end if;
 select count(distinct th.id),min(th.id::text)::uuid into n,t from proguard_private.mary_customer_links l join proguard_private.mary_threads th on th.id=l.thread_id and th.channel='whatsapp' and th.department_id=v.department_id and th.account_ref='1172289471849809' and th.recipient_ref='1418409091364984' where l.customer_id=v.owner_id and l.state='verified' and l.expires_at>now() and proguard_private.meta_allowed(th.id,'text',null);
 if n<>1 then raise exception 'Verified owner conversation unavailable' using errcode='23514';end if;
 o:=proguard_private.create_meta_outbound(t,null,'text',p_body,null,p_key);
 update proguard_private.meta_outbound set nautical_direct_vessel_id=v.id,status='queued',expires_at=clock_timestamp()+interval '5 minutes' where id=o and status='pending' and created_by=a;
 if not found or not proguard_private.nautical_direct_eligible(o) then raise exception 'Outbound eligibility failed' using errcode='23514';end if;
 insert into proguard_private.meta_send_audit(outbound_id,operation,actor_id) values(o,'nautical_customer_queued',a);
 insert into proguard_private.nautical_events(vessel_id,actor_id,source,operation,detail) values(v.id,a,'erp','message_queued',jsonb_build_object('outbound_id',o));
 return o;
end;$$;
create function public.nautical_send_customer(p_vessel uuid,p_body text,p_key uuid) returns uuid language sql security invoker set search_path='' as $$select proguard_private.nautical_send_customer(p_vessel,p_body,p_key)$$;
revoke execute on function proguard_private.nautical_direct_eligible(uuid),proguard_private.nautical_send_customer(uuid,text,uuid),public.nautical_send_customer(uuid,text,uuid) from public,anon,authenticated;
grant execute on function proguard_private.nautical_send_customer(uuid,text,uuid),public.nautical_send_customer(uuid,text,uuid) to authenticated;
CREATE OR REPLACE FUNCTION proguard_private.nautical_board()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a uuid:=auth.uid();
begin
 if a is null or not exists(select 1 from public.memberships where user_id=a and active) then raise exception 'Staff required' using errcode='42501';end if;
 return jsonb_build_object('vessels',coalesce((select jsonb_agg(to_jsonb(x) order by x.updated_at desc) from (
 select v.id,v.department_id,d.name department,v.name,v.registration,v.owner_id,o.name owner_name,v.capacity,v.fuel_liters,v.fuel_percent,v.trailer,v.last_engine_turn,v.last_launch,v.last_ascent,v.notes,v.version,v.updated_at,v.engine_interval_days,v.fuel_warning_percent,
 (v.engine_interval_days is not null and (v.last_engine_turn is null or v.last_engine_turn+make_interval(days=>v.engine_interval_days)<=now())) engine_due,
 (v.fuel_warning_percent is not null and v.fuel_percent is not null and v.fuel_percent<=v.fuel_warning_percent) fuel_low,
 c.id cycle_id,c.stage,c.requested_at,c.planned_departure,c.planned_return,c.actual_departure,c.actual_return,c.completed_at,c.occupancy,c.responsible,c.destination,
 exists(select 1 from proguard_private.nautical_photos p where p.vessel_id=v.id) has_photo,
 (select count(*) from proguard_private.nautical_finance_links l where l.vessel_id=v.id) finance_link_count,
 (select count(*) from proguard_private.nautical_finance_links l join public.finance_obligations f on f.id=l.obligation_id where l.vessel_id=v.id and f.amount_minor>coalesce((select sum(m.amount_minor) from public.finance_cash_movements m where m.obligation_id=f.id),0)) finance_pending,
 (select count(*) from proguard_private.nautical_finance_links l join public.finance_obligations f on f.id=l.obligation_id where l.vessel_id=v.id and f.due_date<(now() at time zone 'America/Fortaleza')::date and f.amount_minor>coalesce((select sum(m.amount_minor) from public.finance_cash_movements m where m.obligation_id=f.id),0)) finance_overdue,
 (select coalesce(sum(greatest(f.amount_minor-coalesce((select sum(m.amount_minor) from public.finance_cash_movements m where m.obligation_id=f.id),0),0)),0) from proguard_private.nautical_finance_links l join public.finance_obligations f on f.id=l.obligation_id where l.vessel_id=v.id) finance_remaining_minor,
 (select coalesce(jsonb_agg(to_jsonb(e) order by e.created_at desc),'[]'::jsonb) from (select operation,prior_stage,next_stage,source,evidence,created_at from proguard_private.nautical_events where vessel_id=v.id order by created_at desc limit 15)e) history
 from proguard_private.nautical_vessels v join public.departments d on d.id=v.department_id join public.customers o on o.id=v.owner_id
 left join lateral (select * from proguard_private.nautical_cycles c0 where c0.vessel_id=v.id order by c0.requested_at desc limit 1)c on true
 where proguard_private.nautical_access(v.department_id) order by v.updated_at desc limit 300)x),'[]'::jsonb),
 'departments',coalesce((select jsonb_agg(jsonb_build_object('id',d.id,'name',d.name) order by d.name) from public.departments d where proguard_private.nautical_access(d.id)),'[]'::jsonb),
 'owners',coalesce((select jsonb_agg(jsonb_build_object('id',x.id,'name',x.name,'department_id',x.department_id) order by x.name) from (select id,name,department_id from public.customers where archived_at is null and proguard_private.nautical_access(department_id) order by name limit 1000)x),'[]'::jsonb),
 'obligations',case when proguard_private.ops_is_admin() then coalesce((select jsonb_agg(to_jsonb(x)) from (select f.id,f.department_id,f.description,f.amount_minor,f.due_date from public.finance_obligations f where f.direction='receivable' and proguard_private.nautical_dept(f.department_id) and not exists(select 1 from proguard_private.nautical_finance_links l where l.obligation_id=f.id) order by f.created_at desc limit 300)x),'[]'::jsonb) else '[]'::jsonb end);
end;$function$
;
CREATE OR REPLACE FUNCTION proguard_private.claim_meta_outbound(p_channel text, p_account text, p_recipient text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ 
declare o proguard_private.meta_outbound%rowtype;t proguard_private.mary_threads%rowtype;l uuid;
begin
 if (select auth.jwt()->>'role') is distinct from 'service_role' then raise exception 'Service required' using errcode='42501';end if;
 if not exists(select 1 from proguard_private.meta_channel_accounts a where a.channel=p_channel and a.provider_account_id=p_account and a.provider_recipient_id=p_recipient and a.active and a.outbound_enabled) then return null;end if;
 update proguard_private.meta_outbound set status='uncertain',error_code='lease_expired',lease=null,lease_until=null where channel=p_channel and account_ref=p_account and recipient_ref=p_recipient and status='sending' and lease_until<=clock_timestamp();
 for o in select * from proguard_private.meta_outbound where channel=p_channel and account_ref=p_account and recipient_ref=p_recipient and status='queued' and next_at<=clock_timestamp() order by next_at,id limit 20 for update skip locked loop
 select * into t from proguard_private.mary_threads where id=o.thread_id;
 if o.expires_at<=clock_timestamp() or o.attempts>=3 or (o.auto_proactive_id is not null and not proguard_private.mary_proactive_eligible(o.id)) or (o.auto_proactive_id is null and not proguard_private.meta_allowed(o.thread_id,o.kind,o.asset_id)) or (o.auto_public_topic is not null and not proguard_private.mary_public_outbound_eligible(o.id)) or (o.nautical_direct_vessel_id is not null and not proguard_private.nautical_direct_eligible(o.id)) or (o.nautical_direct_vessel_id is null and o.auto_proactive_id is null and o.auto_public_topic is null and (not exists(select 1 from public.memberships m where m.user_id=o.approved_by and m.active and (m.role='admin' or (m.role='manager' and m.department_id=o.department_id))) or not exists(select 1 from public.memberships m where m.user_id=o.created_by and m.active and (m.role='admin' or (m.role in ('manager','operator') and m.department_id=o.department_id))) or (o.auto_knowledge_id is not null and not proguard_private.mary_auto_eligible(o.id)))) or (t.state='human_owned' and t.owner_id is distinct from o.created_by) or (o.asset_id is not null and not exists(select 1 from proguard_private.meta_send_assets s where s.id=o.asset_id and jsonb_build_object('provider_ref',s.provider_ref,'language',s.language,'kind',s.kind,'label',s.label)=o.asset_snapshot)) then
 update proguard_private.meta_outbound set status='cancelled',error_code='eligibility_changed' where id=o.id;
 insert into proguard_private.meta_send_audit(outbound_id,operation) values(o.id,'eligibility_changed');continue;end if;
 l:=gen_random_uuid();
 update proguard_private.meta_outbound set status='sending',attempts=attempts+1,lease=l,lease_until=clock_timestamp()+interval '2 minutes' where id=o.id;
 insert into proguard_private.meta_send_audit(outbound_id,operation) values(o.id,'claimed');
 return jsonb_build_object('id',o.id,'lease',l,'channel',o.channel,'account',o.account_ref,'recipient',o.recipient_ref,'to',o.sender_ref,'kind',o.kind,'text',o.body,'asset',o.asset_snapshot,'attempt',o.attempts+1);
 end loop;return null;
end; $function$
;

