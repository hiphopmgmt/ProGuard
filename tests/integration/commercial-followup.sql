begin;
do $$
declare d uuid; th uuid:=gen_random_uuid(); ig uuid:=gen_random_uuid(); c uuid:=gen_random_uuid(); link uuid;
 a uuid:=gen_random_uuid(); o uuid; k uuid:=gen_random_uuid(); request_id uuid; claimed jsonb;
 kind text:='mary.commercial.followup'; version_at timestamptz; contact_key uuid:=gen_random_uuid();
begin
 select id into d from public.departments where name='Marina';
 insert into auth.users(id,email,email_confirmed_at) values(a,'sales@example.invalid',now());
 insert into public.memberships(user_id,role) values(a,'admin');
 perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated','aal','aal2')::text,true);
 insert into public.customers(id,name,department_id) values(c,'Cliente fictício',d);
 select updated_at into version_at from public.customers where id=c;
 assert public.mary_update_customer_contact(c,version_at,'Cliente de teste','test@example.invalid',null,contact_key)=c;
 assert public.mary_update_customer_contact(c,version_at,'Cliente de teste','test@example.invalid',null,contact_key)=c;
 assert (select count(*) from proguard_private.mary_operation_receipts where request_key=contact_key)=1;
 insert into proguard_private.meta_channel_accounts(channel,provider_account_id,provider_recipient_id,department_id,active,outbound_enabled)
 values('whatsapp','sales-test','sales-recipient',d,true,true);
 insert into proguard_private.mary_threads(id,department_id,channel,account_ref,recipient_ref,sender_ref)
 values(th,d,'whatsapp','sales-test','sales-recipient','fixture-sender');
 insert into proguard_private.meta_channel_accounts(channel,provider_account_id,provider_recipient_id,department_id,active)
 values('instagram','fixture-ig','fixture-ig',d,true);
 insert into proguard_private.mary_threads(id,department_id,channel,account_ref,recipient_ref,sender_ref)
 values(ig,d,'instagram','fixture-ig','fixture-ig','fixture-sender');
 insert into proguard_private.channel_inbox(channel,provider_account_id,provider_recipient_id,department_id,sender_ref,provider_event_id,body_sha256,message_kind,provider_event_at)
 values('whatsapp','sales-test','sales-recipient',d,'fixture-sender','s5-session',repeat('a',64),'text',now()-interval '2 minutes');
 insert into proguard_private.mary_customer_links(thread_id,customer_id,state,evidence_ref,proposed_by,reviewed_by,verified_at,expires_at)
 values(th,c,'verified','test-only',a,gen_random_uuid(),now()-interval '1 hour',now()+interval '1 hour') returning id into link;
 insert into public.sales_opportunities(department_id,customer_id,title,stage,next_followup,created_by,request_key)
 values(d,c,'Passeio fictício','proposal',(now() at time zone 'America/Fortaleza')::date,a,gen_random_uuid()) returning id into o;
 insert into proguard_private.mary_delivery_policies(channel,account_ref,recipient_ref,department_id,active,timezone,open_minute,close_minute,daily_max,contact_max,gap_seconds,approved_by,evidence_ref,expires_at)
 values('whatsapp','sales-test','sales-recipient',d,true,'America/Fortaleza',0,1440,10,2,60,a,'test-only',now()+interval '1 day');
 insert into proguard_private.mary_delivery_subscriptions(thread_id,link_id,categories,open_minute,close_minute,evidence_ref,actor_id,expires_at)
 values(th,link,array['commercial'],0,1440,'test-only',a,now()+interval '1 day');
 begin
  perform public.request_mary_followup(o,1,th,kind,k);
  raise exception 'Missing consent accepted';
 exception when check_violation then null; end;
 insert into proguard_private.mary_customer_consents(customer_id,channel,purpose,status,evidence_ref,notice_version,source,recorded_by,expires_at)
 select c,'whatsapp',p,'granted','evidence','1','staff_record',a,now()+interval '1 day' from unnest(array['marketing','service_updates']) p;
 request_id:=public.request_mary_followup(o,1,th,kind,k);
 assert public.request_mary_followup(o,1,th,kind,k)=request_id;
 assert (select count(*)=1 from proguard_private.outbox where aggregate_id=o and event_type=kind);
 assert proguard_private.mary_commercial_eligible(o,th,1,kind);
 assert proguard_private.mary_verified_customer(ig) is null;
 assert not proguard_private.mary_commercial_eligible(o,ig,1,kind);
 assert (select count(*) from proguard_private.mary_delivery_jobs where thread_id=th and topic=kind)=1;
 update proguard_private.mary_delivery_policies set budget_minor=5,text_cost_minor=5 where account_ref='sales-test';
 perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 assert public.claim_mary_reminder('sales-test','sales-recipient') is null;
 claimed:=public.claim_mary_update('sales-test','sales-recipient');
 assert claimed->>'text' like '%solicitação%';
 assert public.finish_meta_outbound((claimed->>'id')::uuid,(claimed->>'lease')::uuid,'accepted','s5-provider',null);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated','aal','aal2')::text,true);
 update public.sales_opportunities set stage='lost',version=2,next_followup=null where id=o;
 assert not proguard_private.mary_commercial_eligible(o,th,1,kind);
 assert (select proguard_private.mary_update_text(event_id,th) is null from proguard_private.mary_delivery_jobs where thread_id=th and topic=kind);
 kind:='mary.commercial.reactivation';
 perform public.request_mary_followup(o,2,th,kind,gen_random_uuid());
 update proguard_private.mary_customer_consents set status='revoked' where customer_id=c and purpose='marketing';
 assert not proguard_private.mary_commercial_eligible(o,th,2,kind);
 assert (select count(*) from proguard_private.mary_delivery_jobs where thread_id=th and state='cancelled')=1;
end; $$;
rollback;
