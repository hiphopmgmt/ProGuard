import test from 'node:test';
import assert from 'node:assert/strict';
import {asaasSandboxConfig} from '../apps/api/src/asaas-pix-sandbox.mjs';
import {acceptSandboxWebhook,sandboxChargeTick,sandboxEventTick,sandboxStore} from '../apps/api/src/asaas-sandbox-coordinator.mjs';
const c=asaasSandboxConfig({ASAAS_SANDBOX_ENABLED:'true',ASAAS_SANDBOX_APPROVED:'true',ASAAS_MODE:'sandbox',ASAAS_SANDBOX_API_KEY:'fixture-key-'.repeat(4),ASAAS_SANDBOX_WEBHOOK_TOKEN:'fixture-token-'.repeat(4)});
const now=Date.parse('2026-12-11T12:00:00Z');
const job={id:'7d4d4272-a44d-48b3-a465-ef66080bf71b',lease:'d16c1a38-cf0d-4b30-9fb5-1d5a6b3a6c7d',mode:'sandbox',customer_id:'cus_fixture',amount_minor:75000,due_date:'2026-12-12',approved:true};
const charge={object:'payment',id:'pay_fixture',customer:job.customer_id,externalReference:job.id,billingType:'PIX',value:750,dueDate:job.due_date,deleted:false,status:'PENDING'};
const event={event_id:'evt_fixture',provider_payment_id:'pay_fixture',kind:'PAYMENT_RECEIVED',mode:'sandbox'};
const body=Buffer.from(JSON.stringify({id:event.event_id,event:event.kind,payment:{id:event.provider_payment_id,value:1}}));
const lease={lease:job.lease,event,job:{...job,provider_payment_id:'pay_fixture'}};
test('disabled coordinator never calls a database or provider',async()=>{
 assert.deepEqual(await sandboxChargeTick(null,null),{status:'disabled'});
 assert.deepEqual(await sandboxEventTick(null,null),{status:'disabled'});
 assert.deepEqual(await acceptSandboxWebhook(body,'bad',null,null),{statusCode:503});
});
test('webhook acknowledges only successful durable enqueue',async()=>{
 let called=0;
 const ok={enqueueEvent:async e=>{assert.deepEqual(e,event);called++;return true;}};
 assert.deepEqual(await acceptSandboxWebhook(body,'bad',c,ok),{statusCode:400});assert.equal(called,0);
 assert.deepEqual(await acceptSandboxWebhook(body,c.webhookToken,c,ok),{statusCode:200});assert.equal(called,1);
 for(const enqueueEvent of [async()=>false,async()=>{throw Error('db down');}])assert.deepEqual(await acceptSandboxWebhook(body,c.webhookToken,c,{enqueueEvent}),{statusCode:503});
});
test('charge success requires durable lease completion',async()=>{
 const calls=[];
 const store={claimCharge:async()=>job,finishCharge:async(...v)=>{calls.push(v);return true;}};
 const result=await sandboxChargeTick(store,c,async()=>Response.json(charge),now);
 assert.deepEqual(result,{status:'pending'});assert.deepEqual(calls,[[job.id,job.lease,'pay_fixture']]);
 await assert.rejects(sandboxChargeTick({...store,finishCharge:async()=>false},c,async()=>Response.json(charge),now),/persistence/);
});
test('uncertain provider creation is never retried',async()=>{
 let requests=0;const calls=[];
 const result=await sandboxChargeTick({claimCharge:async()=>job,finishCharge:async(...v)=>{calls.push(v);return true;}},c,async()=>{requests++;throw Error('timeout');},now);
 assert.equal(requests,1);assert.deepEqual(calls,[[job.id,job.lease,null]]);assert.deepEqual(result,{status:'uncertain'});
});
test('receipt evidence recorded only after provider verification',async()=>{
 const args=[];const store={claimEvent:async()=>lease,finishEvent:async(...v)=>{args.push(v);return true;}};
 const result=await sandboxEventTick(store,c,async()=>Response.json({...charge,status:'RECEIVED',paymentDate:'2026-12-11'}),now);
 assert.deepEqual(result,{status:'recorded',outcome:'receipt_evidence'});
 assert.deepEqual(args,[[event.event_id,job.lease,'receipt_evidence',75000,'2026-12-11']]);
});
test('network or verification errors request bounded retry, not receipt',async()=>{
 const args=[];const store={claimEvent:async()=>lease,finishEvent:async(...v)=>{args.push(v);return true;}};
 await sandboxEventTick(store,c,async()=>Response.json({...charge,status:'RECEIVED',value:1}),now);
 assert.deepEqual(args,[[event.event_id,job.lease,'retry',null,null]]);
 await assert.rejects(sandboxEventTick({...store,finishEvent:async()=>false},c,async()=>Response.json(charge),now),/persistence/);
});
test('SQL repository binds every untrusted value as a parameter',async()=>{
 const calls=[];const store=sandboxStore(async(sql,values)=>{calls.push({sql,values});return {rows:[{value:true}]};});
 assert.equal(await store.enqueueEvent(event),true);
 assert.deepEqual(calls[0].values,[event.event_id,event.provider_payment_id,event.kind]);assert.match(calls[0].sql,/\$1::text,\$2::text,\$3::text/);assert.doesNotMatch(calls[0].sql,/evt_fixture/);
 await assert.rejects(sandboxStore(async()=>({rows:[]})).claimCharge(),/repository/);
});
