-- Sprint 05 close. Synthetic rows only. Notices, offers and totals roll back.
begin;
do $$
declare
 marina uuid; eventos uuid;
 mgr uuid:=gen_random_uuid(); reviewer uuid:=gen_random_uuid();
 fin uuid:=gen_random_uuid(); audit uuid:=gen_random_uuid(); evfin uuid:=gen_random_uuid();
 admin uuid:=gen_random_uuid(); op uuid:=gen_random_uuid();
 customer uuid:=gen_random_uuid(); thread uuid:=gen_random_uuid(); extra uuid:=gen_random_uuid();
 link uuid; inbox uuid; vessel uuid; cycle uuid; asset uuid; maint uuid; doc uuid; binding uuid;
 parent uuid; addon uuid; item uuid; price uuid; parent_price uuid; resource uuid; quote uuid; quote2 uuid;
 obligation uuid; delay_key uuid; notice uuid; addon_id uuid; exposure jsonb; report jsonb; audits int;
 today date:=(clock_timestamp() at time zone 'America/Fortaleza')::date;
begin
 select id into marina from public.departments where name='Marina';
 select id into eventos from public.departments where name='Eventos';
 insert into auth.users(id) values(mgr),(reviewer),(fin),(audit),(evfin),(admin),(op);
 insert into public.memberships(user_id,role,department_id) values
  (mgr,'manager',marina),(reviewer,'manager',marina),(fin,'finance',marina),(audit,'finance',marina),
  (evfin,'finance',eventos),(op,'operator',marina),(admin,'admin',null);
 insert into public.customers(id,name,department_id) values(customer,'Cliente sintético',marina);
 insert into proguard_private.meta_channel_accounts(channel,provider_account_id,provider_recipient_id,department_id,active,outbound_enabled)
  values('whatsapp','s5-close','s5-close',marina,true,true);
 insert into proguard_private.mary_threads(id,department_id,channel,account_ref,recipient_ref,sender_ref)
  values(thread,marina,'whatsapp','s5-close','s5-close','sender-a'),
        (extra,marina,'whatsapp','s5-close','s5-close','sender-b');
 insert into proguard_private.channel_inbox(channel,provider_account_id,provider_recipient_id,department_id,sender_ref,provider_event_id,body_sha256,message_kind,provider_event_at)
  values('whatsapp','s5-close','s5-close',marina,'sender-a','s5-close-in',repeat('b',64),'text',now()-interval '1 minute')
  returning id into inbox;
 insert into proguard_private.mary_customer_links(thread_id,customer_id,state,evidence_ref,proposed_by,reviewed_by,verified_at,expires_at)
  values(thread,customer,'verified','synthetic',mgr,reviewer,now()-interval '1 hour',now()+interval '1 day') returning id into link;
 insert into proguard_private.mary_customer_links(thread_id,customer_id,state,evidence_ref,proposed_by,reviewed_by,verified_at,expires_at)
  values(extra,customer,'verified','synthetic-b',mgr,reviewer,now()-interval '1 hour',now()+interval '1 day');
 insert into proguard_private.mary_customer_consents(customer_id,channel,purpose,status,evidence_ref,notice_version,source,recorded_by,expires_at)
  values(customer,'whatsapp','service_updates','granted','evidence','1','signed_record',reviewer,now()+interval '1 day'),
        (customer,'whatsapp','marketing','granted','evidence','1','signed_record',reviewer,now()+interval '1 day');
 insert into proguard_private.mary_delivery_policies(channel,account_ref,recipient_ref,department_id,active,timezone,open_minute,close_minute,daily_max,contact_max,gap_seconds,budget_minor,text_cost_minor,approved_by,evidence_ref,expires_at)
  values('whatsapp','s5-close','s5-close',marina,true,'America/Fortaleza',0,1440,20,20,1,100,1,admin,'synthetic',now()+interval '1 day');
 insert into proguard_private.mary_delivery_subscriptions(thread_id,link_id,categories,open_minute,close_minute,evidence_ref,actor_id,expires_at)
  values(thread,link,array['operations','documents','maintenance','finance'],0,1440,'synthetic',admin,now()+interval '1 day');
 insert into proguard_private.mary_delivery_subscriptions(thread_id,link_id,categories,open_minute,close_minute,evidence_ref,actor_id,expires_at)
  select extra,id,array['documents'],0,1440,'synthetic',admin,now()+interval '1 day'
  from proguard_private.mary_customer_links where thread_id=extra;
 insert into proguard_private.nautical_vessels(department_id,owner_id,name,registration)
  values(marina,customer,'Barco sintético','S5-001') returning id into vessel;
 insert into proguard_private.nautical_cycles(vessel_id,stage,planned_departure,planned_return)
  values(vessel,'requested',clock_timestamp()+interval '3 hours',clock_timestamp()+interval '6 hours') returning id into cycle;
 insert into public.business_documents(department_id,title,category,document_reference,issued_on,expires_on,created_by,request_key)
  values(marina,'Documento sintético','certificate','ref-sintetica',today-30,today,mgr,gen_random_uuid()) returning id into doc;

 perform set_config('request.jwt.claims',jsonb_build_object('sub',reviewer,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 assert public.review_business_document(doc,'approved','Revisão independente')='approved';
 execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',mgr,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 begin
  perform public.request_mary_notice('operations.delay',cycle,'1',gen_random_uuid());
  raise exception 'On-time departure was accepted';
 exception when insufficient_privilege then null; end;
 begin
  perform public.request_mary_notice('documents.notice',doc,today::text,gen_random_uuid());
  raise exception 'Unbound document was accepted';
 exception when insufficient_privilege then null; end;
 binding:=public.mary_bind_subject('document',doc,customer,'evidencia sintetica',gen_random_uuid());
 begin
  perform public.mary_review_subject_binding(binding,true);
  raise exception 'Self review accepted';
 exception when insufficient_privilege then null; end;
 execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',reviewer,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 assert public.mary_review_subject_binding(binding,true)='active';
 begin
  perform public.request_mary_notice('documents.notice',doc,today::text,gen_random_uuid());
  raise exception 'Two document recipients were accepted';
 exception when check_violation then null; end;
 execute 'reset role';
 assert (select count(*) from proguard_private.outbox where event_type='documents.notice')=0;
 delete from proguard_private.mary_delivery_subscriptions where thread_id=extra;
 update proguard_private.nautical_cycles set planned_departure=clock_timestamp()-interval '2 hours' where id=cycle;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',op,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 begin
  perform public.request_mary_notice('operations.delay',cycle,'1',gen_random_uuid());
  raise exception 'Operator notice was accepted';
 exception when insufficient_privilege then null; end;
 execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',mgr,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 delay_key:=gen_random_uuid();
 notice:=public.request_mary_notice('operations.delay',cycle,'1',delay_key);
 assert public.request_mary_notice('operations.delay',cycle,'1',delay_key)=notice;
 execute 'reset role';
 assert (select count(*) from proguard_private.mary_delivery_jobs where event_id=notice and state='scheduled')=1;
 assert proguard_private.mary_update_text(notice,thread) like '%descida%';
 update proguard_private.nautical_cycles set version=2 where id=cycle;
 perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 assert public.claim_mary_update('s5-close','s5-close') is null;
 assert (select reason from proguard_private.mary_delivery_jobs where event_id=notice)='stale_event';

 perform set_config('request.jwt.claims',jsonb_build_object('sub',mgr,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 notice:=public.request_mary_notice('documents.notice',doc,today::text,gen_random_uuid());
 execute 'reset role';
 assert proguard_private.mary_update_text(notice,thread) like '%documento%';
 assert position('ref-sintetica' in proguard_private.mary_update_text(notice,thread))=0;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',mgr,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 asset:=public.register_asset(marina,'S5ASSET','Bem sintético','equipment',null);
 maint:=public.schedule_maintenance(asset,'Revisão sintética','inspection','normal',clock_timestamp()+interval '1 hour',clock_timestamp()+interval '3 hours',gen_random_uuid());
 binding:=public.mary_bind_subject('maintenance',maint,customer,'evidencia sintetica',gen_random_uuid());
 execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',reviewer,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 assert public.mary_review_subject_binding(binding,true)='active';
 execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',mgr,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 notice:=public.request_mary_notice('maintenance.notice',maint,(select planned_start::text from public.maintenance_orders where id=maint),gen_random_uuid());
 execute 'reset role';
 assert (select topic from proguard_private.mary_delivery_jobs where event_id=notice)='maintenance.notice';

 perform set_config('request.jwt.claims',jsonb_build_object('sub',fin,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 insert into public.finance_drafts(department_id,direction,amount_minor,description,due_date)
  values(marina,'receivable',5000,'Vencimento sintético',today);
 execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',audit,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 perform public.review_finance_draft(id,'approved','revisão sintética') from public.finance_drafts where description='Vencimento sintético';
 execute 'reset role';
 select id into obligation from public.finance_obligations where description='Vencimento sintético';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',fin,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 perform public.mary_receivable_link(customer,obligation,'vinculo sintetico');
 begin
  perform public.request_mary_notice('finance.due',obligation,today::text,gen_random_uuid());
  raise exception 'Unapproved due date was accepted';
 exception when insufficient_privilege then null; end;
 execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',audit,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 perform public.mary_receivable_review((assignment->>'id')::uuid,true)
  from jsonb_array_elements(public.mary_pix_workspace(customer)->'assignments') assignment;
 execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',fin,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 begin
  perform public.request_mary_notice('finance.due',obligation,today::text,gen_random_uuid());
  raise exception 'Undisclosed due date was accepted';
 exception when check_violation then null; end;
 execute 'reset role';
 insert into proguard_private.mary_pix_accounts(customer_id,department_id,mode,provider_customer,policy_ref,approved_by,valid_until,disclosure_enabled,live_enabled)
  values(customer,marina,'live','cus_s5close','synthetic',audit,now()+interval '1 day',true,true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',fin,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 notice:=public.request_mary_notice('finance.due',obligation,today::text,gen_random_uuid());
 execute 'reset role';
 assert proguard_private.mary_update_text(notice,thread) like '%vencimento%';
 assert position('5000' in proguard_private.mary_update_text(notice,thread))=0;

 update proguard_private.nautical_cycles set version=3 where id=cycle;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',mgr,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 notice:=public.request_mary_notice('operations.delay',cycle,'3',gen_random_uuid());
 execute 'reset role';
 update proguard_private.mary_customer_consents set status='revoked' where customer_id=customer and purpose='service_updates';
 perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 assert (select state from proguard_private.mary_delivery_jobs where event_id=notice)='cancelled';
 assert (select reason from proguard_private.mary_delivery_jobs where event_id=notice)='consent';
 update proguard_private.mary_customer_consents set status='granted' where customer_id=customer and purpose='service_updates';
 update proguard_private.nautical_cycles set version=4 where id=cycle;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',mgr,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 notice:=public.request_mary_notice('operations.delay',cycle,'4',gen_random_uuid());
 execute 'reset role';
 update proguard_private.mary_customer_links set expires_at=clock_timestamp()-interval '1 minute' where id=link;
 perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 assert (select state from proguard_private.mary_delivery_jobs where event_id=notice)='cancelled';
 assert (select reason from proguard_private.mary_delivery_jobs where event_id=notice)='identity';
 update proguard_private.mary_customer_links set expires_at=clock_timestamp()+interval '1 day' where id=link;
 update proguard_private.nautical_cycles set version=5 where id=cycle;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',mgr,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 notice:=public.request_mary_notice('operations.delay',cycle,'5',gen_random_uuid());
 execute 'reset role';
 insert into proguard_private.mary_handoff_cases(inbox_id,thread_id,department_id,intent,priority)
  values(inbox,thread,marina,'human_handoff','priority');
 assert (select state from proguard_private.mary_delivery_jobs where event_id=notice)='cancelled';
 assert (select reason from proguard_private.mary_delivery_jobs where event_id=notice)='handoff';

 insert into proguard_private.booking_resources(department_id,name,kind) values(marina,'Recurso sintético','evento') returning id into resource;
 insert into proguard_private.services(department_id,code,name,kind,pricing_unit,active)
  values(marina,'S5-PARENT','Passeio sintético','evento','fixed',true) returning id into parent;
 insert into proguard_private.services(department_id,code,name,kind,pricing_unit,active)
  values(marina,'S5-ADDON','Extra sintético','evento','fixed',true) returning id into addon;
 insert into proguard_private.service_prices(service_id,amount_minor,valid_from)
  values(parent,10000,clock_timestamp()-interval '1 day') returning id into parent_price;
 insert into proguard_private.service_prices(service_id,amount_minor,valid_from)
  values(addon,2500,clock_timestamp()-interval '1 day') returning id into price;
 insert into public.inventory_items(department_id,sku,name,unit,stock,created_by)
  values(marina,'S5ADDON','Item sintético','unit',2,mgr) returning id into item;
 insert into proguard_private.mary_sales_quotes(department_id,customer_id,service_id,resource_id,thread_id,price_id,policy_version,service_start,service_end,party_size,total_minor,required_minor,terms_reference,created_by,request_key,expires_at)
  values(marina,customer,parent,resource,thread,parent_price,1,clock_timestamp(),clock_timestamp()+interval '2 hours',1,10000,10000,'termos sinteticos',mgr,gen_random_uuid(),clock_timestamp()+interval '1 day')
  returning id into quote;
 insert into proguard_private.mary_sales_quotes(department_id,customer_id,service_id,resource_id,thread_id,price_id,policy_version,service_start,service_end,party_size,total_minor,required_minor,terms_reference,created_by,request_key,expires_at)
  values(marina,customer,parent,resource,thread,parent_price,1,clock_timestamp(),clock_timestamp()+interval '2 hours',1,10000,10000,'termos sinteticos',mgr,gen_random_uuid(),clock_timestamp()+interval '1 day')
  returning id into quote2;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',mgr,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 addon_id:=public.mary_propose_addon(parent,addon,item,price,gen_random_uuid());
 begin
  perform public.mary_approve_addon(addon_id);
  raise exception 'Self approval accepted';
 exception when insufficient_privilege then null; end;
 execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',reviewer,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 assert public.mary_approve_addon(addon_id)='approved';
 execute 'reset role';
 update public.inventory_items set stock=0 where id=item;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',reviewer,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 begin
  perform public.mary_expose_addon(quote,addon_id,gen_random_uuid());
  raise exception 'Empty stock was exposed';
 exception when check_violation then null; end;
 execute 'reset role';
 update public.inventory_items set stock=1 where id=item;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',reviewer,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 delay_key:=gen_random_uuid();
 exposure:=public.mary_expose_addon(quote,addon_id,delay_key);
 assert (exposure->>'amount_minor')::bigint=2500 and exposure->>'currency'='BRL' and not (exposure ? 'discount');
 assert public.mary_expose_addon(quote,addon_id,delay_key)->>'id'=exposure->>'id';
 begin
  perform public.mary_expose_addon(quote,addon_id,gen_random_uuid());
  raise exception 'Duplicate exposure accepted';
 exception when unique_violation then null; end;
 execute 'reset role';
 update proguard_private.service_prices set amount_minor=1800 where id=price;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',reviewer,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 begin
  perform public.mary_expose_addon(quote2,addon_id,gen_random_uuid());
  raise exception 'Changed rate was exposed';
 exception when check_violation then null; end;
 execute 'reset role';
 update proguard_private.service_prices set amount_minor=2500 where id=price;
 update proguard_private.mary_customer_consents set status='revoked' where customer_id=customer and purpose='marketing';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',reviewer,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 begin
  perform public.mary_expose_addon(quote2,addon_id,gen_random_uuid());
  raise exception 'Revoked consent was exposed';
 exception when insufficient_privilege then null; end;
 execute 'reset role';

 perform set_config('request.jwt.claims',jsonb_build_object('sub',fin,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 insert into public.finance_drafts(department_id,direction,amount_minor,description,due_date)
  values(marina,'receivable',10000,'Receita marina',today),(marina,'payable',4000,'Custo marina',today);
 execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',evfin,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 insert into public.finance_drafts(department_id,direction,amount_minor,description,due_date)
  values(eventos,'receivable',2000,'Receita eventos',today);
 execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',audit,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 perform public.review_finance_draft(id,'approved','classe sintética') from public.finance_drafts where description in ('Receita marina','Custo marina');
 execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',admin,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 perform public.review_finance_draft(id,'approved','classe eventos') from public.finance_drafts where description='Receita eventos';
 execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',fin,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 perform public.request_finance_classification(id,today,'revenue','evidencia receita') from public.finance_obligations where description='Receita marina';
 perform public.request_finance_classification(id,today,'direct_cost','evidencia custo') from public.finance_obligations where description='Custo marina';
 execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',evfin,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 perform public.request_finance_classification(id,today,'revenue','evidencia eventos') from public.finance_obligations where description='Receita eventos';
 execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',audit,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 perform public.review_finance_classification((pending_row->>'id')::uuid,true,'aprovado')
  from jsonb_array_elements(public.staff_finance_classifications(marina,today,today+1)->'pending') pending_row;
 execute 'reset role';
 select c.id into binding from proguard_private.finance_classifications c
  join public.finance_obligations o on o.id=c.obligation_id
  where o.description='Receita eventos' and c.status='pending';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',audit,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 begin
  perform public.review_finance_classification(binding,true,'fora do departamento');
  raise exception 'Cross-department classification review accepted';
 exception when insufficient_privilege then null; end;
 execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',admin,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 perform public.review_finance_classification(binding,true,'aprovado eventos');
 report:=public.mary_reconcile_management(null,today,today+1);
 assert report->>'match'='true' and report->>'management_result'='8000' and report->>'count'='3';
 assert (public.staff_finance_classifications(null,today,today+1)->>'management_result')='8000';
 execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',fin,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 report:=public.mary_reconcile_management(marina,today,today+1);
 assert report->>'management_result'='6000' and report->>'count'='2';
 assert (public.staff_finance_classifications(marina,today,today+1)->>'management_result')='6000';
 begin
  perform public.mary_reconcile_management(eventos,today,today+1);
  raise exception 'Marina finance saw Eventos';
 exception when insufficient_privilege then null; end;
 report:=public.mary_request_management_export(today,today+1);
 assert report->>'allowed'='false' and report->>'reason'='bulk_export_not_authorized' and not (report ? 'obligations') and not (report ? 'management_result');
 execute 'reset role';
 assert (select count(*) from proguard_private.audit_events where actor_id=fin and entity_type='management_export' and operation='denied')=1;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',evfin,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 report:=public.mary_reconcile_management(eventos,today,today+1);
 assert report->>'management_result'='2000' and report->>'count'='1';
 execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',op,'role','authenticated','aal','aal2')::text,true);
 execute 'set local role authenticated';
 begin
  perform public.mary_reconcile_management(marina,today,today+1);
  raise exception 'Operator read management totals';
 exception when insufficient_privilege then null; end;
 report:=public.mary_request_management_export(today,today+1);
 assert report->>'allowed'='false' and not (report ? 'obligations');
 execute 'reset role';
 assert (select count(*) from proguard_private.audit_events where actor_id=op and entity_type='management_export' and operation='denied')=1;
end; $$;
rollback;
