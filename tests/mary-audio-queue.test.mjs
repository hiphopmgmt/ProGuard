import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash,randomUUID} from 'node:crypto';
import {runAudioInbox} from '../apps/api/src/mary-whatsapp-audio.mjs';

const env={MARY_WHATSAPP_AUDIO_ENABLED:'true',META_WA_ACCESS_TOKEN:'test',MARY_OPENAI_API_KEY:'fixture',
 META_GRAPH_VERSION:'v22.0',META_WA_RECIPIENT_ID:'123',MARY_TRANSCRIPTION_MODEL:'fixture-model'};

test('missing approved transcription model leaves leases untouched',async()=>{
 assert.equal((await runAudioInbox({}, {...env,MARY_TRANSCRIPTION_MODEL:undefined})).unavailable,true);
});

test('audio lease, metadata integrity and normalized transcript are bound to the claimed event',async()=>{
 for(const valid of [true,false]){
  const job={inbox_id:randomUUID(),media_id:'12345',lease:randomUUID()};
  const bytes=Buffer.from('OggS-synthetic-fixture');
  let calls=0,finish;
  const db={rpc:async(name,args)=>{
   if(name==='mary_audio_claim')return {data:[job]};
   assert.equal(name,'mary_audio_finish');finish=args;return {data:true};
  }};
  const result=await runAudioInbox(db,env,async(url,opts)=>{
   calls++;
   assert.equal(opts.redirect,'error');
   if(calls===1)return Response.json({id:job.media_id,file_size:bytes.length,url:'https://lookaside.fbsbx.com/test',
    mime_type:'audio/ogg',sha256:valid?createHash('sha256').update(bytes).digest('hex'):'bad'});
   if(calls===2)return new Response(bytes);
   assert.equal(opts.body.get('model'),'fixture-model');
   return Response.json({text:'  Bom   dia  '});
  });
  assert.equal(calls,valid?3:2);
  assert.equal(result.submitted,valid?1:0);
  assert.deepEqual(finish,{p_inbox:job.inbox_id,p_lease:job.lease,p_transcript:valid?'Bom dia':null,p_error:valid?null:'download'});
 }
});
