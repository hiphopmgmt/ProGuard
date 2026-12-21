import test from 'node:test';
import assert from 'node:assert/strict';
import {probe} from '../apps/api/src/mary-probe.mjs';
const env={MARY_OPENAI_API_KEY:'synthetic-secret',MARY_SEMANTIC_MODEL:'test',MARY_SEMANTIC_PRIVACY_APPROVED:'true',MARY_SEMANTIC_SMOKE:'true'};
test('provider requires explicit live mode, approval, configuration and smoke opt-in',async()=>{
 let calls=0;
 const fetcher=async()=>{calls++};
 assert.deepEqual(await probe(env,false,fetcher),{status:'configured_only'});
 for(const key of Object.keys(env)){
  assert.equal((await probe({...env,[key]:''},true,fetcher)).status,'blocked');
 }
 assert.equal(calls,0);
});
test('synthetic provider checks six outcomes including history and fails on a single error',async()=>{
 const expected=[['fuel'],['fuel'],['information','valentina'],['information','jetski'],['owner_service'],['information','localizacao']];
 for(const fail of [false,true]){
  const requests=[];
  const result=await probe(env,true,async(url,{body})=>{
   const index=requests.push(JSON.parse(body))-1;
   if(fail&&index===3)throw Error(env.MARY_OPENAI_API_KEY);
   const [goal,fact='none']=expected[index];
   const content=JSON.stringify({goal,fact,action:fact==='none'?'handoff':'answer',question:'none'});
   return Response.json({choices:[{finish_reason:'stop',message:{content}}]});
  });
  assert.equal(requests.length,6);
  assert.equal(JSON.parse(requests[1].messages[1].content).history[0].goal,'fuel');
  assert.ok(requests.every(r=>r.store===false));
  assert.deepEqual(result,{status:fail?'synthetic_fail':'synthetic_pass',total:6,passed:fail?5:6,failed:fail?1:0});
 }
});

import {certify} from '../apps/api/src/mary-certify.mjs';
test('synthetic certification requires active configuration and stores only aggregate failures',async()=>{
 const active={...env,MARY_INBOUND_WORKER_ENABLED:'true',MARY_SEMANTIC_ENABLED:'true',SUPABASE_URL:'https://example.invalid',MARY_WORKER_SUPABASE_KEY:'fake'};
 const calls=[];
 const factory=()=>({rpc:async(...args)=>{calls.push(args);return {data:true}}});
 const offline=async()=>{throw Error('offline')};
 assert.equal((await certify(env,factory,offline)).status,'blocked');
 assert.deepEqual(await certify(active,factory,offline),{status:'synthetic_fail',total:6,passed:0,failed:6,persisted:true});
 assert.deepEqual(calls,[['mary_cognitive_report',{p_suite:'semantic_v3',p_total:6,p_passed:0,p_failed:6}]]);
});
