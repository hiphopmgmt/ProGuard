
-- Admin-managed catalog; no seeded commercial data, no invented prices.
create function public.can_manage_catalog(dept uuid) returns boolean language sql stable security invoker set search_path='' as $$
 select exists(select 1 from public.memberships m where m.user_id=(select auth.uid()) and m.active and (select auth.jwt()->>'aal')='aal2' and (m.role='admin' or (m.role='manager' and m.department_id=dept)));
$$;
revoke all on function public.can_manage_catalog(uuid) from public,anon,authenticated;
grant execute on function public.can_manage_catalog(uuid) to authenticated;
create function proguard_private.manage_catalog(p_operation text,p_data jsonb) returns uuid language plpgsql security definer set search_path='' as $$
declare d uuid; s proguard_private.services%rowtype; r proguard_private.booking_resources%rowtype; v_id uuid; a uuid:=auth.uid();
begin
 if a is null or jsonb_typeof(p_data) is distinct from 'object' then raise exception 'Invalid catalog operation' using errcode='22023';end if;
 if p_operation in ('service','resource') then
  d:=(p_data->>'department_id')::uuid;
  if not public.can_manage_catalog(d) then raise exception 'Catalog access denied' using errcode='42501';end if;
  if p_operation='service' then
   insert into proguard_private.services(department_id,code,name,kind,pricing_unit,minimum_minutes,buffer_before_minutes,buffer_after_minutes,active)
   values(d,p_data->>'code',p_data->>'name',p_data->>'kind',p_data->>'pricing_unit',(p_data->>'minimum_minutes')::integer,coalesce((p_data->>'buffer_before_minutes')::integer,0),coalesce((p_data->>'buffer_after_minutes')::integer,0),false) returning id into v_id;
  else
   insert into proguard_private.booking_resources(department_id,name,kind,active) values(d,p_data->>'name',p_data->>'kind',true) returning id into v_id;
  end if;
 elsif p_operation in ('link','price','publish','retire') then
  select * into s from proguard_private.services where id=(p_data->>'service_id')::uuid for update;
  if not found or not public.can_manage_catalog(s.department_id) then raise exception 'Catalog access denied' using errcode='42501';end if;
  d:=s.department_id;
  if p_operation='link' then
   select * into r from proguard_private.booking_resources where id=(p_data->>'resource_id')::uuid;
   if not found or not r.active or r.department_id<>d or r.kind<>s.kind then raise exception 'Incompatible resource' using errcode='23514';end if;
   insert into proguard_private.service_resources(service_id,resource_id) values(s.id,r.id) on conflict do nothing;v_id:=s.id;
  elsif p_operation='price' then
   insert into proguard_private.service_prices(service_id,amount_minor,valid_from,valid_until)
   values(s.id,(p_data->>'amount_minor')::bigint,(p_data->>'valid_from')::timestamptz,(p_data->>'valid_until')::timestamptz) returning id into v_id;
  elsif p_operation='publish' then
   if not exists(select 1 from proguard_private.service_resources sr join proguard_private.booking_resources br on br.id=sr.resource_id where sr.service_id=s.id and br.active) then raise exception 'Resource required' using errcode='23514';end if;
   if s.pricing_unit<>'quote' and not exists(select 1 from proguard_private.service_prices sp where sp.service_id=s.id and sp.valid_from<=now() and (sp.valid_until is null or sp.valid_until>now())) then raise exception 'Active price required' using errcode='23514';end if;
   update proguard_private.services set active=true where id=s.id;v_id:=s.id;
  else
   update proguard_private.services set active=false where id=s.id;v_id:=s.id;
  end if;
 else raise exception 'Invalid catalog operation' using errcode='22023';end if;
 insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) values(a,v_id,'catalog',p_operation);
 return v_id;
end; $$;
revoke all on function proguard_private.manage_catalog(text,jsonb) from public,anon,authenticated;
grant execute on function proguard_private.manage_catalog(text,jsonb) to authenticated;
create function public.manage_catalog(p_operation text,p_data jsonb) returns uuid language sql security invoker set search_path='' as $$ select proguard_private.manage_catalog(p_operation,p_data); $$;
revoke all on function public.manage_catalog(text,jsonb) from public,anon,authenticated;
grant execute on function public.manage_catalog(text,jsonb) to authenticated;
create function proguard_private.catalog_management_snapshot() returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null then raise exception 'Access denied' using errcode='42501';end if;
 return jsonb_build_object(
 'services',coalesce((select jsonb_agg(to_jsonb(x)) from (select id,department_id,code,name,kind,pricing_unit,minimum_minutes,active from proguard_private.services where public.can_manage_catalog(department_id) order by name,id limit 500)x),'[]'::jsonb),
 'resources',coalesce((select jsonb_agg(to_jsonb(x)) from (select id,department_id,name,kind,active from proguard_private.booking_resources where public.can_manage_catalog(department_id) order by name,id limit 500)x),'[]'::jsonb),
 'links',coalesce((select jsonb_agg(to_jsonb(x)) from (select sr.service_id,sr.resource_id from proguard_private.service_resources sr join proguard_private.services s on s.id=sr.service_id where public.can_manage_catalog(s.department_id) order by sr.service_id,sr.resource_id limit 1000)x),'[]'::jsonb),
 'prices',coalesce((select jsonb_agg(to_jsonb(x)) from (select sp.id,sp.service_id,sp.amount_minor,sp.currency,sp.valid_from,sp.valid_until from proguard_private.service_prices sp join proguard_private.services s on s.id=sp.service_id where public.can_manage_catalog(s.department_id) order by sp.valid_from desc,sp.id limit 1000)x),'[]'::jsonb));
end; $$;
revoke all on function proguard_private.catalog_management_snapshot() from public,anon,authenticated;
grant execute on function proguard_private.catalog_management_snapshot() to authenticated;
create function public.catalog_management_snapshot() returns jsonb language sql stable security invoker set search_path='' as $$ select proguard_private.catalog_management_snapshot(); $$;
revoke all on function public.catalog_management_snapshot() from public,anon,authenticated;
grant execute on function public.catalog_management_snapshot() to authenticated;
