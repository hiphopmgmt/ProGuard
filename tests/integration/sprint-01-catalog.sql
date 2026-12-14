-- Synthetic fixtures for the existing staff-facing commercial entry point.
begin;
do $$
declare
 actor uuid:=gen_random_uuid();
 dept uuid;
 service uuid;
 start_at timestamptz:=now()+interval '1 day';
 end_at timestamptz:=now()+interval '25 hours';
 result jsonb;
begin
 select id into strict dept from public.departments where name='Aluguel de Embarcações';
 insert into auth.users(id,email) values(actor,'catalog-fixture@example.invalid');
 insert into public.memberships(user_id,role,department_id) values(actor,'manager',dept);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated','aal','aal2')::text,true);
 insert into proguard_private.services(department_id,code,name,kind,pricing_unit,minimum_minutes,active)
 values(dept,'S1-FIXTURE','Recurso de teste','jetski','hour',60,false) returning id into service;
 insert into proguard_private.service_prices(service_id,amount_minor,valid_from) values(service,75000,now());
 begin
  perform public.mary_sales_availability(service,start_at,end_at,1);
  raise exception 'Inactive service offered';
 exception when insufficient_privilege then null;
 end;
 update proguard_private.services set active=true where id=service;
 result:=public.mary_sales_availability(service,start_at,end_at,1);
 assert result->>'reason'='policy_missing_or_manual_pricing', 'A price alone must not permit an offer';
 assert not (result ? 'total_minor' or result ? 'resources'), 'Offer disclosed without policy';
 insert into proguard_private.mary_sales_policies(service_id,enabled,deposit_bps,max_party,duration_step,max_minutes,horizon_days,quote_minutes,terms_reference,approved_by)
 values(service,true,1000,1,60,60,10,15,'Isolated fixture only',actor);
 result:=public.mary_sales_availability(service,start_at,end_at,1);
 assert result->>'status'='unavailable' and result->'resources'='[]'::jsonb, 'Missing inventory must prevent an offer';
end $$;
rollback;
