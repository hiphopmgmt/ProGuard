
-- Staff-scoped media reference. No URL, token or content is persisted.
create function proguard_private.authorize_wa_media(p_inbox uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare i proguard_private.channel_inbox%rowtype;
begin
 select q.* into i from proguard_private.channel_inbox q join proguard_private.meta_channel_accounts a on a.channel=q.channel and a.provider_account_id=q.provider_account_id and a.provider_recipient_id=q.provider_recipient_id and a.department_id=q.department_id and a.active
 where q.id=p_inbox and q.channel='whatsapp' and q.message_kind in ('audio','image','document') and q.media_ref ~ '^[0-9]{1,32}$';
 if auth.uid() is null or not found or not public.can_access_crm(i.department_id) then raise exception 'Media unavailable' using errcode='42501';end if;
 if not proguard_private.consume_mary_request() then return null;end if;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(auth.uid(),i.id,'channel_media','download_requested');
 return jsonb_build_object('account',i.provider_account_id,'recipient',i.provider_recipient_id,'media',i.media_ref,'kind',i.message_kind);
end; $$;
revoke all on function proguard_private.authorize_wa_media(uuid) from public,anon,authenticated,service_role;
grant execute on function proguard_private.authorize_wa_media(uuid) to authenticated;
create function public.authorize_wa_media(p_inbox uuid) returns jsonb language sql security invoker set search_path='' as $$ select proguard_private.authorize_wa_media(p_inbox); $$;
revoke all on function public.authorize_wa_media(uuid) from public,anon,authenticated,service_role;
grant execute on function public.authorize_wa_media(uuid) to authenticated;
-- Department workspaces use canonical departments and operational records, never demo data.
create function proguard_private.department_workspace(p_department text) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare d public.departments%rowtype;
begin
 select * into d from public.departments where name=p_department;
 if auth.uid() is null or not found or not public.can_access_crm(d.id) then raise exception 'Department access denied' using errcode='42501';end if;
 return jsonb_build_object('department',jsonb_build_object('id',d.id,'name',d.name),'counts',jsonb_build_object(
 'customers',(select count(*) from public.customers where department_id=d.id and archived_at is null),
 'resources',(select count(*) from proguard_private.booking_resources where department_id=d.id and active),
 'services',(select count(*) from proguard_private.services where department_id=d.id and active),
 'confirmed_upcoming',(select count(*) from proguard_private.bookings where department_id=d.id and status='CONFIRMED' and service_start>=now() and service_start<now()+interval '7 days'),
 'tasks_open',(select count(*) from public.operational_tasks where department_id=d.id and status in ('open','in_progress')),
 'maintenance_open',(select count(*) from public.maintenance_orders where department_id=d.id and status in ('planned','in_progress')),
 'inbox_pending',(select count(*) from proguard_private.channel_inbox q where q.department_id=d.id and q.status in ('queued','review_required') and not exists(select 1 from proguard_private.meta_outbound o where o.inbox_id=q.id and o.status='accepted' and o.provider_status is distinct from 'failed'))),
 'services',(select coalesce(jsonb_agg(to_jsonb(x) order by x.name),'[]'::jsonb) from (select id,name,kind,pricing_unit,minimum_minutes from proguard_private.services where department_id=d.id and active order by name,id limit 50)x),
 'bookings',(select coalesce(jsonb_agg(to_jsonb(x) order by x.service_start),'[]'::jsonb) from (select b.id,b.status,b.service_start,b.service_end,s.name service_name from proguard_private.bookings b left join proguard_private.services s on s.id=b.service_id and s.department_id=d.id where b.department_id=d.id and b.service_start>=now() and b.service_start<now()+interval '7 days' and b.status in ('CONFIRMED','HELD','PENDING_PAYMENT') order by b.service_start,b.id limit 50)x),
 'tasks',(select coalesce(jsonb_agg(to_jsonb(x) order by x.due_at nulls last),'[]'::jsonb) from (select id,title,status,due_at from public.operational_tasks where department_id=d.id and status in ('open','in_progress') order by due_at nulls last,id limit 50)x));
end; $$;
revoke all on function proguard_private.department_workspace(text) from public,anon,authenticated,service_role;
grant execute on function proguard_private.department_workspace(text) to authenticated;
create function public.department_workspace(p_department text) returns jsonb language sql stable security invoker set search_path='' as $$ select proguard_private.department_workspace(p_department); $$;
revoke all on function public.department_workspace(text) from public,anon,authenticated,service_role;
grant execute on function public.department_workspace(text) to authenticated;
