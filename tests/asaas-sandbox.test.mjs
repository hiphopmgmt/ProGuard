import test from 'node:test';
import assert from 'node:assert/strict';
import {sandboxConfig,sandboxEvent,sandboxEvidence} from '../apps/api/src/asaas-sandbox.mjs';

const env={ASAAS_SANDBOX_ENABLED:'true',ASAAS_SANDBOX_APPROVED:'true',
  ASAAS_SANDBOX_API_KEY:'$aact_hmlg_'+'x'.repeat(32),ASAAS_SANDBOX_WEBHOOK_TOKEN:'t'.repeat(40)};
const config=sandboxConfig(env);
const raw={id:'evt_1',event:'PAYMENT_RECEIVED',payment:{id:'pay_1',value:999,status:'RECEIVED'}};
const data={id:'pay_1',status:'REFUNDED',value:19.99,externalReference:'11111111-1111-4111-8111-111111111111'};

test('sandbox defaults off and rejects production keys, invalid tokens and paths',()=>{
  assert.equal(sandboxConfig({}),null);
  assert.equal(sandboxConfig({...env,ASAAS_SANDBOX_APPROVED:'false'}),null);
  assert.equal(sandboxConfig({...env,ASAAS_SANDBOX_API_KEY:'$aact_prod_'+'x'.repeat(32)}),null);
  assert.throws(()=>sandboxEvent(raw,'y'.repeat(40),config));
  assert.throws(()=>sandboxEvent({...raw,payment:{id:'pay_../charges'}},config.token,config));
  assert.equal(sandboxEvent({...raw,event:'PAYMENT_CREATED'},config.token,config),null);
});

test('sandbox lookup ignores webhook amounts and reports the current reversal',async()=>{
  const event=sandboxEvent(raw,config.token,config);
  const args=await sandboxEvidence(event,config,async(url,opts)=>{
    assert.equal(url,'https://api-sandbox.asaas.com/v3/payments/pay_1');
    assert.equal(opts.redirect,'error');
    assert.equal(opts.method,'GET');
    assert.equal(opts.headers.access_token,config.key);
    return Response.json(data);
  });
  assert.deepEqual(args,{p_event:'evt_1',p_payment:'pay_1',p_kind:'PAYMENT_RECEIVED',
    p_amount:1999,p_status:'REFUNDED',p_obligation:data.externalReference});
});

test('unavailable or inconsistent evidence cannot reach the ERP',async()=>{
  const event=sandboxEvent(raw,config.token,config);
  for(const patch of [{value:1.234},{value:0},{currency:'USD'},{externalReference:null},{id:'pay_other'}]){
    await assert.rejects(sandboxEvidence(event,config,async()=>Response.json({...data,...patch})));
  }
  await assert.rejects(sandboxEvidence(event,config,async()=>new Response(null,{status:503})));
});
