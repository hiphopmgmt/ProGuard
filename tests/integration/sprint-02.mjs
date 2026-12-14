import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
import {withDatabase} from './db-run.mjs';

await withDatabase(({sql,restart})=>{
 const actor=randomUUID(),reviewer=randomUUID(),customer=randomUUID(),thread=randomUUID();
 const later=randomUUID(),shared=randomUUID(),order=randomUUID(),key=randomUUID(),outbound=randomUUID();
 const claims=JSON.stringify({sub:actor,role:'authenticated',aal:'aal2'});
 const auth=`set request.jwt.claims='${claims}';`;
 const dept="(select id from public.departments where name='Marina')";
 const transition=`select public.mary_routine_action('work_order_start',jsonb_build_object('p_id','${order}','p_version',1,'p_note','Reviewed fixture'),'${key}');`;
 const pref=(id)=>sql(`select coalesce(proguard_private.mary_personalization('${id}')::text,'missing');`);
 sql(`
  insert into auth.users(id,email) values('${actor}','actor@example.invalid'),('${reviewer}','reviewer@example.invalid');
  insert into public.memberships(user_id,role,department_id) values('${actor}','manager',${dept});
  insert into public.customers(id,name,department_id) values('${customer}','Synthetic customer',${dept});
  insert into public.service_work_orders(id,department_id,title,description,priority,created_by,request_key)
  values('${order}',${dept},'Test work order','Review only','normal','${actor}',gen_random_uuid());
  insert into proguard_private.meta_channel_accounts(channel,provider_account_id,provider_recipient_id,department_id,active,outbound_enabled)
  values('whatsapp','s2-account','s2-recipient',${dept},true,false);
  insert into proguard_private.mary_threads(id,department_id,channel,account_ref,recipient_ref,sender_ref)
  select id,${dept},'whatsapp','s2-account','s2-recipient',id::text
  from unnest(array['${thread}','${later}','${shared}']::uuid[]) id;
  insert into proguard_private.mary_customer_links(thread_id,customer_id,state,evidence_ref,proposed_by,reviewed_by,verified_at,expires_at)
  select id,'${customer}',state,'synthetic record','${actor}','${reviewer}',now()-interval '1 hour',now()+interval '90 days'
  from (values ('${thread}'::uuid,'verified'),('${later}'::uuid,'verified'),('${shared}'::uuid,'shared')) x(id,state);
 `);
 const original=sql(auth+transition);
 assert.equal(JSON.parse(original).status,'in_progress');
 sql(auth+`
  select public.mary_consent_write('${customer}','whatsapp','personalization','granted','synthetic consent','1','signed_record',70);
  select public.mary_memory_write('${customer}','language','pt-BR','synthetic preference',70);
  update proguard_private.mary_customer_preferences set confirmed_at=now()-interval '31 days',
    expires_at=now()+interval '39 days' where customer_id='${customer}';
 `);
 restart();
 assert.deepEqual(JSON.parse(sql(auth+transition)),JSON.parse(original));
 assert.equal(sql(`select count(*) from proguard_private.outbox where aggregate_id='${order}' and event_type='mary.erp.work_order_start'`),'1');
 assert.equal(sql(`select version from public.service_work_orders where id='${order}'`),'2');
 sql(auth+`do $$begin begin
  perform public.mary_routine_action('work_order_complete',
   jsonb_build_object('p_id','${order}','p_version',1,'p_note','Stale request'),gen_random_uuid());
  raise exception 'Stale version accepted';
 exception when check_violation or serialization_failure then null; end; end $$;`);
 assert.equal(pref(thread),'{"language": "pt-BR"}');
 assert.equal(pref(later),pref(thread));
 assert.equal(pref(shared),'missing');
 sql(auth+`select public.mary_memory_write('${customer}','language','en','synthetic correction',35);`);
 assert.equal(pref(later),'{"language": "en"}');
 sql(auth+`select public.mary_consent_write('${customer}','whatsapp','personalization','revoked','synthetic withdrawal','1','customer_request',null);`);
 assert.equal(pref(later),'missing');
 sql(auth+`select public.mary_privacy_request('${customer}','deletion','synthetic deletion');`);
 assert.equal(sql(`select count(*) from proguard_private.mary_customer_preferences where customer_id='${customer}'`),'0');

 sql(`
  insert into proguard_private.meta_outbound(id,thread_id,department_id,channel,account_ref,recipient_ref,sender_ref,kind,body,status,request_key,created_by)
  values('${outbound}','${thread}',${dept},'whatsapp','s2-account','s2-recipient','synthetic','text','fixture','uncertain',gen_random_uuid(),'${actor}');
  insert into proguard_private.mary_delivery_policies(channel,account_ref,recipient_ref,department_id,active,timezone,open_minute,close_minute,daily_max,contact_max,gap_seconds,budget_minor,text_cost_minor,approved_by,evidence_ref,expires_at)
  values('whatsapp','s2-account','s2-recipient',${dept},true,'America/Fortaleza',0,1440,2,2,60,0,5,'${actor}','synthetic approval',now()+interval '1 day');
 `);
 const reserve=attempt=>`insert into proguard_private.mary_delivery_attempts(outbound_id,attempt,customer_id,channel,account_ref,recipient_ref,reserved_minor)
 values('${outbound}',${attempt},'${customer}','whatsapp','s2-account','s2-recipient',5);`;
 sql(`do $$begin begin ${reserve(1)} raise exception 'Zero budget allowed'; exception when check_violation then null; end; end $$;`);
 sql("update proguard_private.mary_delivery_policies set budget_minor=5 where account_ref='s2-account';"+reserve(1));
 sql(`do $$begin begin ${reserve(2)} raise exception 'Overspend allowed'; exception when check_violation then null; end; end $$;`);
 const health=JSON.parse(sql(auth+'select public.mary_delivery_health();'));
 assert.equal(health.uncertain,1);
 assert.equal(health.reserved_minor_24h,5);
 assert.equal(health.enabled_accounts,1);
 assert.doesNotMatch(JSON.stringify(health),/synthetic|s2-account/);
 const inbound=randomUUID(),automatic=randomUUID();
 sql(`
  insert into proguard_private.channel_inbox(id,channel,provider_event_id,body_sha256,provider_account_id,provider_recipient_id,sender_ref,department_id,message_kind,message_text)
  values('${inbound}','whatsapp','s2-fixture',repeat('a',64),'s2-account','s2-recipient','synthetic',${dept},'text','fixture');
  insert into proguard_private.meta_outbound(id,inbox_id,thread_id,department_id,channel,account_ref,recipient_ref,sender_ref,kind,body,status,request_key,auto_public_topic)
  values('${automatic}','${inbound}','${thread}',${dept},'whatsapp','s2-account','s2-recipient','synthetic','text','fixture','queued',gen_random_uuid(),'greeting');
  update proguard_private.mary_center_control set paused=true;
 `);
 assert.equal(sql(`select status from proguard_private.meta_outbound where id='${automatic}'`),'cancelled');
 assert.equal(sql(`select status from proguard_private.meta_outbound where id='${outbound}'`),'uncertain');
 console.log('Sprint 02 command replay, 31-day memory, erasure, quotas and redacted health passed');
},{through:process.env.DB_THROUGH});
