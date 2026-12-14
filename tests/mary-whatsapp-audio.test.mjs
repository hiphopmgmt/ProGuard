import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {audioConfigurationIssues,transcribeWhatsApp,runAudioInbox} from '../apps/api/src/mary-whatsapp-audio.mjs';
import {runtimePlan} from '../apps/api/src/runtime-policy.mjs';

const env={MARY_WHATSAPP_AUDIO_ENABLED:'true',MARY_WHATSAPP_AUDIO_EXTERNAL_APPROVED:'true',MARY_TRANSCRIPTION_BACKEND:'openai',META_WA_ACCESS_TOKEN:'fixture-meta',MARY_OPENAI_API_KEY:'fixture-openai',META_GRAPH_VERSION:'v23.0',META_WA_RECIPIENT_ID:'12345',MARY_TRANSCRIPTION_MODEL:'test-stt'};
const bytes=Buffer.concat([Buffer.from('OggS'),Buffer.alloc(20,1)]);
const meta={id:'123',url:'https://lookaside.fbsbx.com/media/fixture',file_size:bytes.length,mime_type:'audio/ogg',sha256:createHash('sha256').update(bytes).digest('hex'),messaging_product:'whatsapp'};
const a={inbox_id:'7d4d4272-a44d-48b3-a465-ef66080bf71b',lease:'d16c1a38-cf0d-4b30-9fb5-1d5a6b3a6c7d',media_id:'123'};
function provider(overrides={},audio=bytes,transcript='  Quero reservar amanhã.  '){
 const calls=[];
 return {calls,fetcher:async(url,req)=>{
  calls.push(String(url));assert.equal(req.redirect,'error');
  if(calls.length===1){assert.equal(String(url),'https://graph.facebook.com/v23.0/123?phone_number_id=12345');assert.equal(req.headers.Authorization,'Bearer fixture-meta');return Response.json({...meta,...overrides});}
  if(calls.length===2){assert.equal(new URL(url).hostname,'lookaside.fbsbx.com');assert.equal(req.headers.Authorization,'Bearer fixture-meta');return new Response(audio);}
  assert.equal(calls.length,3);assert.equal(String(url),'https://api.openai.com/v1/audio/transcriptions');assert.equal(req.headers.Authorization,'Bearer fixture-openai');assert.equal(req.body.get('model'),'test-stt');assert.equal(req.body.get('file').name,'voice.ogg');return Response.json({text:transcript});
 }};
}
test('audio configuration checks never leak secrets',()=>{
 assert.deepEqual(audioConfigurationIssues(env),[]);
 const issues=audioConfigurationIssues({...env,MARY_OPENAI_API_KEY:' ',META_WA_RECIPIENT_ID:'bad'});
 assert.equal(issues.length,2);assert.doesNotMatch(JSON.stringify(issues),/fixture-meta/);
 const plan=runtimePlan({MARY_WHATSAPP_AUDIO_ENABLED:'true',SUPABASE_URL:'https://example.supabase.co'});
 assert.equal(plan.ok,true);assert.equal(plan.audio.ready,false);assert.ok(plan.audio.problems.includes('Audio requires inbound worker'));
});
test('disabled or misconfigured audio never leases jobs or calls providers',async()=>{
 const db={rpc:()=>assert.fail('unexpected RPC')};
 assert.deepEqual(await runAudioInbox(db,{}),{submitted:0,failed:0,disabled:true});
 assert.deepEqual(await runAudioInbox(db,{...env,MARY_OPENAI_API_KEY:''}),{submitted:0,failed:0,unavailable:true,reason:'config'});
});
test('valid provider response is validated and transcribed through fixed endpoints',async()=>{
 const p=provider();assert.equal(await transcribeWhatsApp('123',env,p.fetcher),'Quero reservar amanhã.');assert.equal(p.calls.length,3);
});
test('forged metadata, untrusted redirect host, oversized file never reach transcription',async()=>{
 for(const patch of [{url:'https://example.com/a'},{id:'124'},{file_size:9000000},{messaging_product:'instagram'}]){
  const p=provider(patch);await assert.rejects(transcribeWhatsApp('123',env,p.fetcher),{code:'metadata'});assert.equal(p.calls.length,1);
 }
});
test('digest mismatch and unsupported formats are rejected',async()=>{
 const p=provider({sha256:'bad'});await assert.rejects(transcribeWhatsApp('123',env,p.fetcher),{code:'download'});assert.equal(p.calls.length,2);
 const q=provider({mime_type:'text/html'});await assert.rejects(transcribeWhatsApp('123',env,q.fetcher),{code:'format'});assert.equal(q.calls.length,2);
 const r=provider({},bytes,'   ');await assert.rejects(transcribeWhatsApp('123',env,r.fetcher),{code:'empty'});
});
test('invalid and duplicated queue jobs are rejected before network',async()=>{
 for(const data of [[{...a,lease:'wrong'}],[a,a],[{...a,media_id:'http://bad'}]]){
  await assert.rejects(runAudioInbox({rpc:async()=>({data})},env,()=>assert.fail('provider invoked')),/claim failed/);
 }
});
test('audio submission is acknowledged only through matching lease; persistence is not assumed',async()=>{
 const p=provider();const calls=[];const db={rpc:async(name,args)=>{calls.push({name,args});return name==='mary_audio_claim'?{data:[a]}:{data:true};}};
 assert.deepEqual(await runAudioInbox(db,env,p.fetcher),{submitted:1,failed:0});
 assert.deepEqual(calls[1],{name:'mary_audio_finish',args:{p_inbox:a.inbox_id,p_lease:a.lease,p_transcript:'Quero reservar amanhã.',p_error:null}});
});
test('provider failure is recorded without transcript and no false success on lost lease',async()=>{
 const p=provider({id:'999'});const calls=[];const db={rpc:async(name,args)=>{calls.push({name,args});return name==='mary_audio_claim'?{data:[a]}:{data:true};}};
 assert.deepEqual(await runAudioInbox(db,env,p.fetcher),{submitted:0,failed:1});assert.equal(calls[1].args.p_transcript,null);assert.equal(calls[1].args.p_error,'metadata');
 for(const finish of [async()=>({data:false}),async()=>{throw Error('network unavailable');}]){
  const q=provider();const bad={rpc:async name=>name==='mary_audio_claim'?{data:[a]}:finish()};assert.deepEqual(await runAudioInbox(bad,env,q.fetcher),{submitted:0,failed:1});
 }
});
