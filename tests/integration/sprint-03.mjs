import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
import {withDatabase} from './db-run.mjs';

await withDatabase(async ({sql,sqlAsync,restart})=>{
 const department="(select id from public.departments where name='Marina')";
 const staff=randomUUID(), reviewer=randomUUID();
 const role=`set request.jwt.claims='{"role":"service_role"}';`;
 const account='11101', recipient='22201';
 sql(`insert into auth.users(id) values('${staff}'),('${reviewer}');
 insert into public.memberships(user_id,role) values('${staff}','admin');
 insert into proguard_private.meta_channel_accounts(channel,provider_account_id,provider_recipient_id,department_id,active,outbound_enabled) values
 ('whatsapp','${account}','${recipient}',${department},true,true),('whatsapp','11102','22202',${department},true,true);
 insert into proguard_private.mary_delivery_policies(channel,account_ref,recipient_ref,department_id,active,timezone,
  open_minute,close_minute,daily_max,contact_max,gap_seconds,budget_minor,text_cost_minor,approved_by,evidence_ref,expires_at)
 values('whatsapp','${account}','${recipient}',${department},true,'America/Fortaleza',0,1440,10,5,1,50,5,'${staff}','fixture only',now()+interval '1 day');`);
 function fixture(n){
  const thread=randomUUID(), customer=randomUUID(),link=randomUUID(), sender=String(551100000000+n);
  sql(`insert into public.customers(id,name,department_id) values('${customer}','Synthetic ${n}',${department});
  insert into proguard_private.mary_threads(id,department_id,channel,account_ref,recipient_ref,sender_ref)
  values('${thread}',${department},'whatsapp','${account}','${recipient}','${sender}');
  insert into proguard_private.mary_customer_links(id,thread_id,customer_id,state,evidence_ref,proposed_by,reviewed_by,verified_at,expires_at)
  values('${link}','${thread}','${customer}','verified','fixture only','${staff}','${reviewer}',now()-interval '2 hours',now()+interval '1 day');
  insert into proguard_private.mary_customer_consents(customer_id,channel,purpose,status,evidence_ref,notice_version,source,recorded_by,expires_at)
  values('${customer}','whatsapp','service_updates','granted','fixture only','1','signed_record','${staff}',now()+interval '1 day');
  insert into proguard_private.mary_delivery_subscriptions(thread_id,link_id,categories,open_minute,close_minute,evidence_ref,actor_id,expires_at)
  values('${thread}','${link}',array['reminders'],0,1440,'fixture only','${staff}',now()+interval '1 day');`);
  return {thread,customer,sender};
 }
 function ingress(sender,id,kind='text',review=null,scope=[account,recipient]){
  const event={event_id:id,sender_ref:sender,kind,text:kind==='text'?'Oi':null,provider_at:new Date(Date.now()-1000).toISOString(),...(review?{review}:{})};
  const rpc=review?'receive_mary_review_media':'receive_meta_communication';
  const query=hash=>role+`select public.${rpc}('whatsapp','${scope[0]}','${scope[1]}',repeat('${hash}',64),'${JSON.stringify([event])}'::jsonb,'[]');`;
  assert.equal(sql(query('a')),'1');
  assert.equal(sql(query('b')),'0');
 }
 function prompt(f,minutes,topic='jetski'){
  const inbox=randomUUID(), id=randomUUID(), text='Qual horário você prefere?';
  sql(`insert into proguard_private.channel_inbox(id,channel,provider_event_id,body_sha256,provider_account_id,provider_recipient_id,
    sender_ref,department_id,message_kind,message_text,received_at,provider_event_at)
   values('${inbox}','whatsapp','${inbox}',repeat('a',64),'${account}','${recipient}','${f.sender}',${department},'text','Passeio',
    now()-interval '${minutes+2} minutes',now()-interval '${minutes+2} minutes');
   insert into proguard_private.mary_contextual_turns(inbox_id,thread_id,topic,reply,event_at,launch_page)
   values('${inbox}','${f.thread}','${topic}','${text}',now()-interval '${minutes+2} minutes',${topic==='launch'?0:'null'});
   insert into proguard_private.meta_outbound(id,thread_id,inbox_id,department_id,channel,account_ref,recipient_ref,sender_ref,
    kind,body,status,provider_id,request_key,created_by,created_at)
   values('${id}','${f.thread}','${inbox}',${department},'whatsapp','${account}','${recipient}','${f.sender}',
    'text','${text}','accepted','${id}',gen_random_uuid(),'${staff}',now()-interval '${minutes+1} minutes');
   ${role}
   select public.receive_meta_communication('whatsapp','${account}','${recipient}',repeat('a',64),'[]',
    jsonb_build_array(jsonb_build_object('provider_id','${id}','sender_ref','${f.sender}','status','delivered','provider_at',now()-interval '${minutes} minutes')));
   `);
  return id;
 }
 const first=fixture(1);
 ingress('551100000099','duplicate-id');
 ingress('551100000099','duplicate-id','text',null,['11102','22202']);
 const p=prompt(first,6);
 assert.equal(sql(`select string_agg(step::text,',' order by step) from proguard_private.mary_delivery_jobs where prompt_id='${p}'`),'5,20,60');
 restart();
 const claim=role+`select coalesce(public.claim_mary_reminder('${account}','${recipient}')::text,'empty');`;
 const attempts=await Promise.all([sqlAsync(claim),sqlAsync(claim)]);
 assert.equal(attempts.filter(x=>x!=='empty').length,1);
 const leased=JSON.parse(attempts.find(x=>x!=='empty'));
 assert.match(leased.text,/jet ski/);
 assert.equal(sql(role+`select public.finish_meta_outbound('${leased.id}','${leased.lease}','uncertain',null,'fixture_timeout')`),'t');
 assert.equal(sql(`select state from proguard_private.mary_delivery_jobs where prompt_id='${p}' and step=5`),'uncertain');
 ingress(first.sender,'answered');
 assert.equal(sql(`select count(*) from proguard_private.mary_delivery_jobs where prompt_id='${p}' and state='cancelled'`),'2');

 const overdue=fixture(2);
 const oldPrompt=prompt(overdue,62);
 const last=JSON.parse(sql(claim));
 assert.match(last.text,/pausar os lembretes/);
 assert.equal(sql(`select string_agg(state,',' order by step) from proguard_private.mary_delivery_jobs where prompt_id='${oldPrompt}'`),'cancelled,cancelled,sending');
 assert.equal(sql(claim),'empty');
 const launch=fixture(4);
 const expiring=prompt(launch,6,'launch');
 assert.equal(sql(`select string_agg(step::text,',' order by step) from proguard_private.mary_delivery_jobs where prompt_id='${expiring}'`),'5');
 sql(`update proguard_private.mary_threads set state='human_owned',owner_id='${staff}' where id='${launch.thread}';`);
 assert.equal(sql(`select state from proguard_private.mary_delivery_jobs where prompt_id='${expiring}'`),'cancelled');
 assert.equal(sql(claim),'empty');

 const f=fixture(3);
 ingress(f.sender,'no-consent','other',{kind:'location',latitude:-3.72,longitude:-38.51});
 assert.equal(sql('select count(*) from proguard_private.mary_media_reviews'),'0');
 sql(`insert into proguard_private.mary_customer_consents(customer_id,channel,purpose,status,evidence_ref,notice_version,source,recorded_by,expires_at)
 values('${f.customer}','whatsapp','personalization','granted','synthetic consent','mary-media-review-v1','signed_record','${staff}',now()+interval '1 day');
 update proguard_private.mary_customer_consents set recorded_at=now()-interval '1 minute'
 where customer_id='${f.customer}' and purpose='personalization';`);
 ingress(f.sender,'media-approved','other',{kind:'location',latitude:-3.72,longitude:-38.51});
 const media=JSON.parse(sql(role+`select public.mary_media_claim('${account}','${recipient}');`));
 assert.equal(media.kind,'location');
 const report=JSON.stringify({reviewOnly:true,reason:'location',summary:'Localização aproximada',clarification:'Pode confirmar?'});
 assert.equal(sql(role+`select public.mary_media_finish('${media.inbox_id}','${media.lease}','${report}',null)`),'t');
 const admin=`set request.jwt.claims='{"sub":"${staff}","role":"authenticated","aal":"aal2"}';`;
 assert.match(sql(admin+`select public.mary_media_read('${f.thread}')`),/Localização aproximada/);
 sql(`update proguard_private.mary_customer_consents set status='revoked' where customer_id='${f.customer}' and purpose='personalization';`);
 assert.equal(sql(admin+`select public.mary_media_read('${f.thread}')`),'[]');
 console.log('Sprint 03 scope, replay, restart, reminder race, reply, receipts and consent passed');
},{through:process.env.DB_THROUGH});
