
-- Execute inside a rollback transaction only. No outbound worker is invoked.
do $integration$
declare v_staff uuid:=gen_random_uuid(); v_owner uuid:=gen_random_uuid(); v_id uuid:=gen_random_uuid(); v_thread uuid:=gen_random_uuid(); v_marina uuid; v_channel uuid; v_inbox uuid; v_unknown uuid:=gen_random_uuid(); v_result text; v_initial bigint; rec record; v_target text:='NAUTICAL-TEST-'||gen_random_uuid()::text; v_sender text:='test-'||gen_random_uuid()::text; v_departure text:=to_char(now()+interval '2 days','YYYY-MM-DD"T"HH24:MI:SS')||'Z'; v_return text:=to_char(now()+interval '3 days','YYYY-MM-DD"T"HH24:MI:SS')||'Z';
begin
 perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 select id into v_marina from public.departments where name='Marina' limit 1;
 if v_marina is null then raise exception 'Marina department not provisioned';end if;
 select department_id into v_channel from proguard_private.meta_channel_accounts where channel='whatsapp' and provider_account_id='1172289471849809' and provider_recipient_id='1418409091364984';
 v_channel:=coalesce(v_channel,v_marina);
 insert into proguard_private.meta_channel_accounts(channel,provider_account_id,provider_recipient_id,department_id,active,outbound_enabled)
 values('whatsapp','1172289471849809','1418409091364984',v_channel,true,true)
 on conflict(channel,provider_account_id,provider_recipient_id) do update set active=true,outbound_enabled=true;
 insert into auth.users(id,aud,role) values(v_staff,'authenticated','authenticated');
 insert into public.memberships(user_id,role,active) values(v_staff,'admin',true) on conflict(user_id) do update set role='admin',active=true;
 insert into public.customers(id,name,department_id) values(v_owner,'Synthetic integration owner',v_marina);
 insert into proguard_private.nautical_vessels(id,department_id,owner_id,name,registration,technical_profile)
 values(v_id,v_marina,v_owner,v_target,v_target,'{"fuel_tank_l":200,"motor_1_hours":100}');
 insert into proguard_private.mary_threads(id,department_id,channel,account_ref,recipient_ref,sender_ref) values(v_thread,v_channel,'whatsapp','1172289471849809','1418409091364984',v_sender);
 insert into proguard_private.mary_proactive_contacts(staff_user,thread_id,consent_evidence,active,verified_by,expires_at,ops_access) values(v_staff,v_thread,'Synthetic rollback test',true,v_staff,now()+interval '1 day',true);
 select version into v_initial from proguard_private.nautical_vessels where id=v_id;
 for rec in select * from (values
  (1,'Mary, atualize o combustível da '||v_target||' para 75%'),
  (2,'Mary, registre o horímetro da '||v_target||' para 327 horas'),
  (3,'Mary, registre o horímetro da '||v_target||' para 99 horas'),
  (4,'Mary, agende a descida da '||v_target||' para '||v_departure),
  (5,'Mary, agende a subida da '||v_target||' para '||v_return),
  (6,'/mary atualizar embarcação | '||v_target||' | gasolina litros | 250'),
  (7,'/mary iniciar descida | '||v_target)
 ) as x(n,msg) loop
  v_inbox:=gen_random_uuid();
  insert into proguard_private.channel_inbox(id,channel,provider_event_id,body_sha256,provider_account_id,provider_recipient_id,department_id,sender_ref,message_kind,message_text,provider_event_at)
  values(v_inbox,'whatsapp',v_inbox::text,repeat('a',64),'1172289471849809','1418409091364984',v_channel,v_sender,'text',rec.msg,clock_timestamp()-interval '1 second');
  v_result:=proguard_private.mary_staff_whatsapp_action(v_inbox,v_thread);
  if v_result is null then raise exception 'No staff reply for step %',rec.n;end if;
  if rec.n=1 then
   if v_result not like 'Operação náutica registrada:%' or not exists(select 1 from proguard_private.nautical_vessels v where v.id=v_id and v.fuel_percent=75 and v.fuel_liters=150 and v.version=v_initial+1) then raise exception 'Fuel route failed: %',v_result;end if;
   if proguard_private.mary_staff_whatsapp_action(v_inbox,v_thread)<>v_result then raise exception 'Receipt replay differs';end if;
   if not exists(select 1 from proguard_private.nautical_vessels v where v.id=v_id and v.version=v_initial+1) then raise exception 'Duplicate changed version';end if;
  elsif rec.n=2 then
   if v_result not like 'Operação náutica registrada:%' or not exists(select 1 from proguard_private.nautical_vessels v where v.id=v_id and (v.technical_profile->>'motor_1_hours')::numeric=327) then raise exception 'Hours route failed: %',v_result;end if;
  elsif rec.n=3 then
   if v_result not like 'Operação não confirmada:%' or not exists(select 1 from proguard_private.nautical_vessels v where v.id=v_id and (v.technical_profile->>'motor_1_hours')::numeric=327) then raise exception 'Regression hours route failed: %',v_result;end if;
  elsif rec.n=4 then
   if v_result not like 'Horário solicitado registrado%' or not exists(select 1 from proguard_private.nautical_cycles c where c.vessel_id=v_id and c.stage='requested' and c.planned_departure=v_departure::timestamptz) then raise exception 'Launch scheduling failed: %',v_result;end if;
  elsif rec.n=5 then
   if v_result not like 'Horário solicitado registrado%' or not exists(select 1 from proguard_private.nautical_cycles c where c.vessel_id=v_id and c.planned_return=v_return::timestamptz) then raise exception 'Ascent scheduling failed: %',v_result;end if;
  elsif rec.n=6 then
   if v_result not like 'Operação não confirmada:%' or not exists(select 1 from proguard_private.nautical_vessels v where v.id=v_id and v.fuel_liters=150) then raise exception 'Tank overflow route failed: %',v_result;end if;
  elsif rec.n=7 then
   if v_result not like 'Confirme o evento real:%' or not exists(select 1 from proguard_private.nautical_cycles c where c.vessel_id=v_id and c.stage='requested') then raise exception 'Physical confirmation route failed: %',v_result;end if;
  end if;
 end loop;
 insert into proguard_private.mary_threads(id,department_id,channel,account_ref,recipient_ref,sender_ref)
 values(v_unknown,v_channel,'whatsapp','1172289471849809','1418409091364984',v_sender||'-unknown');
 v_inbox:=gen_random_uuid();
 insert into proguard_private.channel_inbox(id,channel,provider_event_id,body_sha256,provider_account_id,provider_recipient_id,department_id,sender_ref,message_kind,message_text,provider_event_at)
 values(v_inbox,'whatsapp',v_inbox::text,repeat('b',64),'1172289471849809','1418409091364984',v_channel,v_sender||'-unknown','text','/mary atualizar embarcação | '||v_target||' | gasolina percentual | 10',clock_timestamp()-interval '1 second');
 if proguard_private.mary_staff_whatsapp_action(v_inbox,v_unknown) is not null then raise exception 'Unverified contact accepted';end if;
 if not exists(select 1 from proguard_private.nautical_vessels v where v.id=v_id and v.fuel_percent=75) then raise exception 'Unauthorised request changed fuel';end if;
end;$integration$;
