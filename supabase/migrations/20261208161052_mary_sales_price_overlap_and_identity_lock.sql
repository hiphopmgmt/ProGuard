CREATE OR REPLACE FUNCTION proguard_private.mary_sales_calculate(p_service uuid, p_start timestamp with time zone, p_end timestamp with time zone, p_party integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare s proguard_private.services%rowtype;p proguard_private.mary_sales_policies%rowtype;pr proguard_private.service_prices%rowtype;n integer;mins numeric;units numeric;total numeric;required numeric;
begin
 select * into s from proguard_private.services where id=p_service and active;
 if auth.uid() is null or not found or not public.can_access_crm(s.department_id) then raise exception 'Service access denied' using errcode='42501';end if;
 select * into p from proguard_private.mary_sales_policies where service_id=s.id and enabled;
 if not found or s.pricing_unit not in ('hour','person','session','fixed') then return jsonb_build_object('status','manual_review','reason','policy_missing_or_manual_pricing');end if;
 if p_start is null or p_end is null or p_party is null or p_party not between 1 and p.max_party or p_start<=now() or p_end<=p_start or p_end>now()+make_interval(days=>p.horizon_days) then return jsonb_build_object('status','manual_review','reason','interval_or_capacity');end if;
 mins:=extract(epoch from (p_end-p_start))/60;
 if mins<>trunc(mins) or mins<coalesce(s.minimum_minutes,1) or mins>p.max_minutes or mod(mins,p.duration_step)<>0 then return jsonb_build_object('status','manual_review','reason','duration');end if;
 select count(*) into n from proguard_private.service_prices x where x.service_id=s.id and x.valid_from<=now() and (x.valid_until is null or x.valid_until>=p_end);
 if n<>1 then return jsonb_build_object('status','manual_review','reason','price_missing_or_ambiguous');end if;
 select * into pr from proguard_private.service_prices x where x.service_id=s.id and x.valid_from<=now() and (x.valid_until is null or x.valid_until>=p_end);
 if exists(select 1 from proguard_private.service_prices x where x.service_id=s.id and x.id<>pr.id and x.valid_from<p_end and (x.valid_until is null or x.valid_until>p_start)) then return jsonb_build_object('status','manual_review','reason','price_missing_or_ambiguous');end if;
 units:=case s.pricing_unit when 'hour' then mins/60 when 'person' then p_party else 1 end;
 total:=pr.amount_minor*units;
 if total<>trunc(total) or total not between 1 and 1000000000000 then return jsonb_build_object('status','manual_review','reason','amount_requires_review');end if;
 required:=ceil(total*p.deposit_bps/10000);
 return jsonb_build_object('status','priced','service_id',s.id,'department_id',s.department_id,'service_name',s.name,'price_id',pr.id,'policy_version',p.version,'total_minor',total::bigint,'required_minor',required::bigint,'currency','BRL','terms_reference',p.terms_reference,'quote_minutes',p.quote_minutes,'pricing_unit',s.pricing_unit);
end; $function$;
CREATE OR REPLACE FUNCTION proguard_private.create_mary_quote(p_customer uuid, p_service uuid, p_resource uuid, p_start timestamp with time zone, p_end timestamp with time zone, p_party integer, p_thread uuid, p_key uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare s proguard_private.services%rowtype;q proguard_private.mary_sales_quotes%rowtype;v jsonb;v_id uuid;
begin
 if auth.uid() is null or p_key is null then raise exception 'Invalid quote' using errcode='22023';end if;
 select * into s from proguard_private.services where id=p_service for share;
 if not found or not public.can_access_crm(s.department_id) then raise exception 'Access denied' using errcode='42501';end if;
 if p_thread is not null then perform 1 from proguard_private.mary_threads where id=p_thread for update;end if;
 perform 1 from public.customers where id=p_customer and department_id=s.department_id and archived_at is null for share;
 if not exists(select 1 from public.customers c where c.id=p_customer and c.department_id=s.department_id and c.archived_at is null) or not proguard_private.mary_sales_identity(p_thread,p_customer,s.department_id) then raise exception 'Customer identity or scope invalid' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text||':'||p_key::text,0));
 select * into q from proguard_private.mary_sales_quotes where created_by=auth.uid() and request_key=p_key;
 if found then
 if (q.customer_id,q.service_id,q.resource_id,q.service_start,q.service_end,q.party_size,q.thread_id) is distinct from (p_customer,p_service,p_resource,p_start,p_end,p_party,p_thread) then raise exception 'Idempotency conflict' using errcode='23505';end if;
 return q.id;end if;
 v:=proguard_private.mary_sales_availability(p_service,p_start,p_end,p_party);
 if v->>'status'<>'candidate' or not exists(select 1 from jsonb_array_elements(v->'resources')x where x->>'id'=p_resource::text) then raise exception 'Offer needs review or resource unavailable' using errcode='23514';end if;
 insert into proguard_private.mary_sales_quotes(department_id,customer_id,service_id,resource_id,thread_id,price_id,policy_version,service_start,service_end,party_size,total_minor,required_minor,terms_reference,created_by,request_key,expires_at)
 values(s.department_id,p_customer,s.id,p_resource,p_thread,(v->>'price_id')::uuid,(v->>'policy_version')::bigint,p_start,p_end,p_party,(v->>'total_minor')::bigint,(v->>'required_minor')::bigint,v->>'terms_reference',auth.uid(),p_key,least(clock_timestamp()+make_interval(mins=>(v->>'quote_minutes')::int),p_start)) returning id into v_id;
 insert into proguard_private.mary_sales_events(quote_id,actor_id,operation) values(v_id,auth.uid(),'offer_created');
 return v_id;
end; $function$;
CREATE OR REPLACE FUNCTION proguard_private.convert_mary_quote(p_id uuid, p_evidence text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare q proguard_private.mary_sales_quotes%rowtype;v jsonb;b jsonb;s uuid;
begin
 select * into q from proguard_private.mary_sales_quotes where id=p_id for update;
 if auth.uid() is null or not found or not public.can_access_crm(q.department_id) then raise exception 'Access denied' using errcode='42501';end if;
 if p_evidence is null or char_length(trim(p_evidence)) not between 3 and 160 then raise exception 'Acceptance evidence required' using errcode='22023';end if;
 if q.status='converted' then
 if q.acceptance_ref<>trim(p_evidence) then raise exception 'Acceptance conflict' using errcode='23505';end if;
 select jsonb_build_object('id',b0.id,'status',b0.status,'version',b0.version,'hold_expires_at',b0.hold_expires_at) into b from proguard_private.bookings b0 where b0.id=q.booking_id;return b;end if;
 if q.status<>'offered' or q.expires_at<=clock_timestamp() then raise exception 'Offer expired or withdrawn' using errcode='23514';end if;
 if q.thread_id is not null then perform 1 from proguard_private.mary_threads where id=q.thread_id for update;end if;
 perform 1 from public.customers where id=q.customer_id and department_id=q.department_id and archived_at is null for share;
 if not exists(select 1 from public.customers c where c.id=q.customer_id and c.department_id=q.department_id and c.archived_at is null) or not proguard_private.mary_sales_identity(q.thread_id,q.customer_id,q.department_id) then raise exception 'Identity invalid' using errcode='42501';end if;
 select id into s from proguard_private.services where id=q.service_id for share;
 v:=proguard_private.mary_sales_availability(q.service_id,q.service_start,q.service_end,q.party_size);
 if v->>'status'<>'candidate' or (v->>'policy_version')::bigint is distinct from q.policy_version or (v->>'price_id')::uuid is distinct from q.price_id or (v->>'total_minor')::bigint is distinct from q.total_minor or (v->>'required_minor')::bigint is distinct from q.required_minor or not exists(select 1 from jsonb_array_elements(v->'resources')x where x->>'id'=q.resource_id::text) then raise exception 'Offer changed or unavailable; requote' using errcode='23514';end if;
 b:=proguard_private.create_booking_hold(q.customer_id,q.service_id,q.resource_id,q.service_start,q.service_end,'maryquote-'||q.id::text);
 if b->>'status'<>'HELD' or (b->>'hold_expires_at')::timestamptz<=clock_timestamp() then raise exception 'Hold not active' using errcode='23514';end if;
 update proguard_private.mary_sales_quotes set status='converted',booking_id=(b->>'id')::uuid,acceptance_ref=trim(p_evidence),accepted_by=auth.uid(),accepted_at=clock_timestamp() where id=q.id;
 insert into proguard_private.mary_sales_events(quote_id,actor_id,operation) values(q.id,auth.uid(),'accepted_hold');
 return b;
end; $function$;