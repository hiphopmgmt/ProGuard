begin;
do $$
declare d uuid; th uuid:=gen_random_uuid(); v uuid:=gen_random_uuid(); c uuid:=gen_random_uuid();
 a uuid:=gen_random_uuid(); ib uuid; k int:=0; msg text; result jsonb;
begin
 select id into d from public.departments where name='Marina';
 insert into auth.users(id,email,email_confirmed_at) values(a,'fixture@example.invalid',now());
 insert into public.memberships(user_id,department_id,role) values(a,d,'operator');
 perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated','aal','aal1')::text,true);
 insert into public.customers(id,name,department_id) values(c,'Cliente fictício',d);
 insert into proguard_private.nautical_vessels(id,department_id,owner_id,name,registration) values(v,d,c,'Teste','TST001');
 insert into proguard_private.meta_channel_accounts(channel,provider_account_id,provider_recipient_id,department_id,active)
 values('whatsapp','fragment-test','fragment-recipient',d,true);
 insert into proguard_private.mary_threads(id,department_id,channel,account_ref,recipient_ref,sender_ref)
 values(th,d,'whatsapp','fragment-test','fragment-recipient','fixture-sender');
 insert into proguard_private.mary_customer_links(thread_id,customer_id,state,evidence_ref,proposed_by,reviewed_by,verified_at,expires_at)
 values(th,c,'verified','test-only',a,gen_random_uuid(),now()-interval '1 hour',now()+interval '1 hour');
 foreach msg in array array['Desce meu jet','Amanhã','Umas 10','Ah, coloca gasolina tbm','Na verdade, 11h','Volto às 17h','Tanque cheio','Cancelar'] loop
  k:=k+1; ib:=gen_random_uuid();
  insert into proguard_private.channel_inbox(id,channel,provider_event_id,body_sha256,provider_account_id,provider_recipient_id,department_id,sender_ref,message_kind,message_text,provider_event_at)
  values(ib,'whatsapp',ib::text,repeat('a',64),'fragment-test','fragment-recipient',d,'fixture-sender','text',msg,now()-(10-k)*interval '1 second');
  if k=1 then
   insert into proguard_private.mary_contextual_turns(inbox_id,thread_id,topic,reply,needs_review,event_at,launch_vessel,launch_fingerprint)
   values(ib,th,'launch','Teste',true,now()-interval '9 seconds',v,md5(proguard_private.mary_owned_fleet(th)::text));
  end if;
  insert into proguard_private.mary_inbound_drafts(inbox_id,thread_id,intent,reason,draft)
  values(ib,th,'customer_support','contextual_turn','Revisão');
  result:=public.mary_launch_notes(th);
  if k<8 then assert (result->>'revision')::int=k, 'missing fragment '||k; end if;
  if k=5 then
   assert result->>'departure_time'='11:00:00';
   assert result->>'fuel'='ask' and result->>'reply' like '%quantidade específica%';
   assert (result->>'service_date')::date=(now() at time zone 'America/Fortaleza')::date+1;
  elsif k=7 then
   assert result->>'return_time'='17:00:00' and result->>'fuel'='full';
  elsif k=8 then assert result is null; end if;
 end loop;
 assert not exists(select from proguard_private.nautical_cycles where vessel_id=v);
end; $$;
rollback;
