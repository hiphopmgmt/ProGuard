create index memberships_department_idx on public.memberships(department_id);
create index bookings_customer_idx on proguard_private.bookings(customer_id);
create index booking_resources_department_idx on proguard_private.booking_resources(department_id);
create index booking_idempotency_booking_idx on proguard_private.booking_idempotency(booking_id);
set local search_path=pg_catalog,extensions,public;
alter table proguard_private.service_prices add constraint service_prices_no_overlap exclude using gist(service_id with =,tstzrange(valid_from,valid_until,'[)') with &&);
-- Verify resource-service compatibility at the database boundary.
create function proguard_private.validate_service_resource() returns trigger language plpgsql security invoker set search_path='' as $$
begin
 if not exists(select 1 from proguard_private.services s join proguard_private.booking_resources r on r.id=new.resource_id where s.id=new.service_id and s.department_id=r.department_id and s.kind=r.kind) then
  raise exception 'Incompatible service and resource' using errcode='23514';
 end if;
 return new;
end; $$;
revoke all on function proguard_private.validate_service_resource() from public,anon,authenticated;
create trigger service_resource_compatibility before insert or update on proguard_private.service_resources for each row execute function proguard_private.validate_service_resource();

