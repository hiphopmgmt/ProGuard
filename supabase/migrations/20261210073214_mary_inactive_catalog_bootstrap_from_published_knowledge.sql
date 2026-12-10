-- Catalog preparation based on existing published institutional knowledge.
-- Inactive, no prices or sales policies inferred; no authority attributed to a staff member.
with seeds(code,name,department,kind,minimum_minutes,knowledge_title) as (values
 ('DRAFT-PEROLA','Lancha Pérola do Bonfim','Aluguel de Embarcações','lancha',60,'Como é a lancha Pérola do Bonfim?'),
 ('DRAFT-VALENTINA','Lancha Valentina','Aluguel de Embarcações','lancha',60,'Como é a lancha Valentina?'),
 ('DRAFT-VIVA-VIDA','Lancha Viva a Vida','Aluguel de Embarcações','lancha',60,'Como é a lancha Viva a Vida?'),
 ('DRAFT-JEAN-MERMOZ','Catamarã Jean Mermoz','Aluguel de Embarcações','catamaran',60,'Como é o catamarã Jean Mermoz?'),
 ('DRAFT-REFUGIO','Catamarã Refúgio','Aluguel de Embarcações','catamaran',60,'Quais são as opções de passeio de barco?'),
 ('DRAFT-JETSKI','Locação de jet ski','Aluguel de Embarcações','jetski',60,'O que tem na Marina ProGuard?'),
 ('DRAFT-POUSADA','Hospedagem','Pousada','pousada',null::integer,'Como é a hospedagem da Marina ProGuard?'),
 ('DRAFT-LATE28','Restaurante Laté 28','Restaurante Laté 28','restaurante',null::integer,'Como entro em contato com o restaurante Laté 28?'),
 ('DRAFT-EVENTOS','Eventos e confraternizações','Eventos','evento',null::integer,'A Marina ProGuard recebe eventos e confraternizações?'),
 ('DRAFT-GUARDERIA','Guarderia náutica','Garagem Náutica','garagem',null::integer,'A Marina oferece guarderia náutica?')
), inserted as (
 insert into proguard_private.services(department_id,code,name,kind,pricing_unit,minimum_minutes,active)
 select d.id,s.code,s.name,s.kind,'quote',s.minimum_minutes,false from seeds s join public.departments d on d.name=s.department where exists(select 1 from public.mary_knowledge k where k.title=s.knowledge_title and k.status='published' and k.audience='external_review') and not exists(select 1 from proguard_private.services x where x.department_id=d.id and lower(x.name)=lower(s.name))
 on conflict(code) do nothing returning id
)
insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) select null,id,'catalog','mary_knowledge_draft_seed' from inserted;
with seeds(name,kind,code) as (values ('Lancha Pérola do Bonfim','lancha','DRAFT-PEROLA'),('Lancha Valentina','lancha','DRAFT-VALENTINA'),('Lancha Viva a Vida','lancha','DRAFT-VIVA-VIDA'),('Catamarã Jean Mermoz','catamaran','DRAFT-JEAN-MERMOZ'),('Catamarã Refúgio','catamaran','DRAFT-REFUGIO')), inserted as (
 insert into proguard_private.booking_resources(department_id,name,kind,active)
 select s.department_id,v.name,v.kind,false from seeds v join proguard_private.services s on s.code=v.code and not s.active where not exists(select 1 from proguard_private.booking_resources r where r.department_id=s.department_id and lower(r.name)=lower(v.name))
 returning id
)
insert into proguard_private.audit_events(actor_id,entity_id,entity_type,operation) select null,id,'catalog','mary_knowledge_draft_resource' from inserted;
CREATE OR REPLACE FUNCTION proguard_private.manage_catalog(p_operation text, p_data jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
 elsif p_operation='activate_resource' then
  select * into r from proguard_private.booking_resources where id=(p_data->>'resource_id')::uuid for update;
  if not found or not public.can_manage_catalog(r.department_id) then raise exception 'Catalog access denied' using errcode='42501';end if;
  if p_data->>'confirmed' is distinct from 'true' then raise exception 'Resource verification required' using errcode='23514';end if;
  d:=r.department_id;
  update proguard_private.booking_resources set active=true where id=r.id;
  v_id:=r.id;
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
end; $function$
;
