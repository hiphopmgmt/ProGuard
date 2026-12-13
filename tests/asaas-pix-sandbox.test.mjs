import test from 'node:test';
import assert from 'node:assert/strict';
import {asaasSandboxConfig,createSandboxPix,sandboxPixCode,parseAsaasEvent,verifySandboxPayment} from '../apps/api/src/asaas-pix-sandbox.mjs';
const env={ASAAS_SANDBOX_ENABLED:'true',ASAAS_SANDBOX_APPROVED:'true',ASAAS_MODE:'sandbox',ASAAS_SANDBOX_API_KEY:'test-api-key-'.repeat(4),ASAAS_SANDBOX_WEBHOOK_TOKEN:'test-webhook-'.repeat(4)};
const c=asaasSandboxConfig(env);
const now=Date.parse('2026-12-11T12:00:00Z');
const job={mode:'sandbox',id:'7d4d4272-a44d-48b3-a465-ef66080bf71b',customer_id:'cus_fixture',amount_minor:75000,due_date:'2026-12-12',approved:true};
const stored={...job,provider_payment_id:'pay_fixture'};
const charge={object:'payment',id:'pay_fixture',customer:job.customer_id,externalReference:job.id,billingType:'PIX',value:750,dueDate:job.due_date,deleted:false,status:'PENDING'};
const received={...charge,status:'RECEIVED',paymentDate:'2026-12-11'};
const event={event_id:'evt_test&123',provider_payment_id:'pay_fixture',kind:'PAYMENT_RECEIVED',mode:'sandbox'};
const reply=v=>async()=>Response.json(v);
test('sandbox is explicitly enabled, production and reused webhook credentials rejected',()=>{
 assert.equal(asaasSandboxConfig({}),null);
 assert.throws(()=>asaasSandboxConfig({...env,ASAAS_MODE:'live'}));
 assert.throws(()=>asaasSandboxConfig({...env,ASAAS_SANDBOX_APPROVED:'false'}));
 assert.throws(()=>asaasSandboxConfig({...env,ASAAS_SANDBOX_WEBHOOK_TOKEN:env.ASAAS_SANDBOX_API_KEY}));
});
test('create uses fixed sandbox endpoint, exact amount, approved reference and no redirect',async()=>{
 const out=await createSandboxPix(job,c,async(url,req)=>{
  assert.equal(url,'https://api-sandbox.asaas.com/v3/payments');assert.equal(req.method,'POST');assert.equal(req.redirect,'error');
  assert.equal(req.headers.access_token,c.apiKey);assert.deepEqual(JSON.parse(req.body),{customer:'cus_fixture',billingType:'PIX',value:750,dueDate:'2026-12-12',externalReference:job.id,description:'ProGuard - cobrança sandbox'});
  return Response.json(charge);
 },now);assert.deepEqual(out,{provider_payment_id:'pay_fixture',mode:'sandbox',status:'pending'});
});
test('invalid approval, amount, date or existing charge never call network',async()=>{
 for(const v of [{...job,approved:false},{...job,amount_minor:1.5},{...job,due_date:'2026-02-30'},{...job,due_date:'2026-12-10'},stored,{...job,mode:'live'}])
  await assert.rejects(createSandboxPix(v,c,()=>assert.fail('network invoked'),now));
});
test('creation does not retry network failures or mismatches',async()=>{
 let calls=0;await assert.rejects(createSandboxPix(job,c,async()=>{calls++;throw Error('timeout')},now));assert.equal(calls,1);
 for(const patch of [{value:749.99},{externalReference:'wrong'},{customer:'cus_other'},{billingType:'BOLETO'},{deleted:true},{status:'RECEIVED'}])
  await assert.rejects(createSandboxPix(job,c,reply({...charge,...patch}),now));
});
test('Pix code requires provider charge match and future expiry',async()=>{
 const calls=[];const out=await sandboxPixCode(stored,c,async url=>{calls.push(url);return Response.json(calls.length===1?charge:{payload:'000201010212fixturepayload',expirationDate:'2026-12-12 23:59:59'});},now);
 assert.equal(calls[1],'https://api-sandbox.asaas.com/v3/payments/pay_fixture/pixQrCode');assert.equal(out.expires_at,'2026-12-13T02:59:59.000Z');
 await assert.rejects(sandboxPixCode(stored,c,reply(received),now),/unavailable/);
});
test('webhook token validated, event identity retained, untrusted amounts discarded',()=>{
 const raw=Buffer.from(JSON.stringify({id:event.event_id,event:event.kind,payment:{id:event.provider_payment_id,value:1,externalReference:'forged',status:'RECEIVED'}}));
 assert.deepEqual(parseAsaasEvent(raw,c.webhookToken,c),event);
 assert.throws(()=>parseAsaasEvent(raw,'wrong-token',c));assert.throws(()=>parseAsaasEvent(Buffer.alloc(262145),c.webhookToken,c));
 assert.equal(parseAsaasEvent(Buffer.from(JSON.stringify({id:'evt_other',event:'PAYMENT_CREATED'})),c.webhookToken,c),null);
});
test('receipt evidence is based on an independent GET, not webhook body',async()=>{
 const out=await verifySandboxPayment(event,stored,c,async(url,req)=>{assert.equal(url,'https://api-sandbox.asaas.com/v3/payments/pay_fixture');assert.equal(req.method,'GET');return Response.json(received);},now);
 assert.deepEqual(out,{event_id:event.event_id,charge_id:job.id,provider_payment_id:'pay_fixture',amount_minor:75000,paid_on:'2026-12-11',status:'receipt_evidence',mode:'sandbox'});
 assert.equal(Object.hasOwn(out,'booking_confirmed'),false);
});
test('confirmed, late, refunded and disputed payments require review',async()=>{
 for(const p of [{...received,status:'CONFIRMED'},{...received,status:'REFUNDED'},{...received,paymentDate:'2026-12-13'},{...received,refunds:[{}]},{...received,chargeback:{}}]){
  assert.equal((await verifySandboxPayment(event,stored,c,reply(p),Date.parse('2026-12-14T12:00:00Z'))).status,'review_required');
 }
 assert.equal((await verifySandboxPayment({...event,kind:'PAYMENT_CONFIRMED'},stored,c,reply(received),now)).status,'observed');
 assert.equal((await verifySandboxPayment({...event,kind:'PAYMENT_CONFIRMED'},stored,c,reply({...received,status:'REFUNDED'}),now)).status,'review_required');
});
test('wrong payment mapping, amount and method cannot create receipt evidence',async()=>{
 await assert.rejects(verifySandboxPayment({...event,provider_payment_id:'pay_other'},stored,c,()=>assert.fail('network invoked'),now));
 for(const p of [{...received,value:750.01},{...received,billingType:'CREDIT_CARD'},{...received,externalReference:'wrong'}])await assert.rejects(verifySandboxPayment(event,stored,c,reply(p),now));
});

import {approvedBalancePix} from '../apps/api/src/asaas-balance-sandbox.mjs';
test('only the complete verified balance qualifies for an existing sandbox Pix',async()=>{
 const row={customer_id:job.customer_id,currency:'BRL',amount_minor:50000,paid_minor:0};
 const data={thread:'chat',authorized:true,complete:true,customer_id:job.customer_id,items:[{...row,id:'a'},{...row,id:'b',paid_minor:25000}],job:{...stored,allocations:[['b',25000],['a',50000]]}};
 const run=(readBalance,fetcher=()=>assert.fail('unexpected request'))=>approvedBalancePix('chat',{readBalance},c,fetcher,now);
 const provider=async url=>Response.json(url.endsWith('pixQrCode')?{payload:'000201010212fixturepayload',expirationDate:'2026-12-12 23:59:59'}:charge);
 assert.equal((await run(()=>data,provider)).amount_minor,75000);
 assert.equal(await run(()=>({...data,items:[]})),null);
 for(const patch of [{authorized:false},{complete:false},{thread:'other'},{customer_id:'cus_other'},{items:[...data.items,...data.items]},{job:{...data.job,amount_minor:1}},{job:{...data.job,allocations:[['a',75000]]}}])
 await assert.rejects(run(()=>({...data,...patch})),/review/);
 let reads=0;
 await assert.rejects(run(()=>reads++?{...data,items:[]}:data,provider),/changed/);
});
