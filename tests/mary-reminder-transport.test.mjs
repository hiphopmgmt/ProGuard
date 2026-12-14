import test from 'node:test';
import assert from 'node:assert/strict';
import {deliverReminder,runOutbound} from '../apps/api/src/meta-outbound-worker.mjs';

const config={channel:'whatsapp',account:'111',recipient:'222',token:'synthetic',version:'v23.0'};
const job={id:'out',lease:'lease',channel:'whatsapp',account:'111',recipient:'222',to:'333',kind:'text',text:'Quer continuar?'};
function worker(finish=true){
 const calls=[];
 const db={rpc:async(name,args)=>{
  calls.push([name,args]);
  return {data:name==='claim_mary_reminder'?job:finish};
 }};
 return {calls,db};
}
test('reminder flags default off and never initialize the transport',async()=>{
 assert.deepEqual(await runOutbound({},()=>assert.fail('Client created')), {status:'disabled',attempted:0});
});
test('reminder uses scoped endpoint and holds an ambiguous network failure for review',async()=>{
 const {calls,db}=worker();
 const result=await deliverReminder(db,config,async(url,request)=>{
  assert.equal(url,'https://graph.facebook.com/v23.0/222/messages');
  assert.equal(JSON.parse(request.body).to,'333');
  throw new Error('Synthetic timeout');
 });
 assert.equal(result.status,'uncertain');
 assert.deepEqual(calls.map(([name])=>name),['claim_mary_reminder','finish_meta_outbound']);
 assert.equal(calls[1][1].p_outcome,'uncertain');
 assert.equal(calls[1][1].p_lease,'lease');
});
test('reminders avoid the legacy retry queue on rate limit',async()=>{
 const {calls,db}=worker();
 await deliverReminder(db,config,async()=>new Response('{"error":{"code":4}}',{status:429}));
 assert.equal(calls[1][1].p_outcome,'failed');
});
test('lost database acknowledgement does not cause a repeated HTTP request',async()=>{
 const {db}=worker(false);
 let sends=0;
 await assert.rejects(deliverReminder(db,config,async()=>{
  sends++;
  return new Response('{"messages":[{"id":"fixture"}]}');
 }),/Reconcile/);
 assert.equal(sends,1);
});
