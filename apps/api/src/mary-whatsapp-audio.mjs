import {localReady,transcribeLocal} from './mary-local-stt.mjs';
import {createHash} from 'node:crypto';
const maxBytes=8*1024*1024;
const fail=code=>{throw Object.assign(new Error('Audio processing failed'),{code});};
async function bounded(r,limit,code){
 if(!r.ok||!r.body)fail(code);
 const size=Number(r.headers.get('content-length')||0);if(size>limit)fail(code);
 const reader=r.body.getReader();let n=0;const chunks=[];
 try{while(true){const {done,value}=await reader.read();if(done)break;n+=value.byteLength;if(n>limit)fail(code);chunks.push(Buffer.from(value));}}finally{try{await reader.cancel();}catch{}}
 return Buffer.concat(chunks,n);
}
async function json(r,code){try{return JSON.parse((await bounded(r,65536,code)).toString('utf8'));}catch{fail(code);}}
const validId=s=>typeof s==='string'&&/^[0-9]{1,32}$/.test(s);
const uuid=s=>typeof s==='string'&&/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(s);
export function audioConfigurationIssues(env){
 const issues=[];
 const local=env.MARY_TRANSCRIPTION_BACKEND==='local';
 if(local&&!localReady(env))issues.push('Local transcription unavailable');
 if(!['local','openai'].includes(env.MARY_TRANSCRIPTION_BACKEND))issues.push('Invalid transcription backend');
 if(!local&&env.MARY_WHATSAPP_AUDIO_EXTERNAL_APPROVED!=='true')issues.push('External transcription approval missing');
 for(const k of local?['META_WA_ACCESS_TOKEN']:['META_WA_ACCESS_TOKEN','MARY_OPENAI_API_KEY'])if(typeof env[k]!=='string'||!env[k].trim())issues.push(k+' missing');
 if(!/^v\d{1,2}\.0$/.test(env.META_GRAPH_VERSION||''))issues.push('META_GRAPH_VERSION invalid');
 if(!validId(env.META_WA_RECIPIENT_ID))issues.push('META_WA_RECIPIENT_ID invalid');
 if(!local&&env.MARY_TRANSCRIPTION_MODEL!==undefined&&!/^[a-zA-Z0-9][a-zA-Z0-9._-]{0,99}$/.test(env.MARY_TRANSCRIPTION_MODEL))issues.push('MARY_TRANSCRIPTION_MODEL invalid');
 return issues;
}
function format(bytes,mime){
 const m=String(mime||'').split(';')[0].trim().toLowerCase();
 if(['audio/ogg','application/ogg'].includes(m)&&bytes.subarray(0,4).toString()==='OggS')return {mime:'audio/ogg',ext:'ogg'};
 if(['audio/mpeg','audio/mp3'].includes(m)&&(bytes.subarray(0,3).toString()==='ID3'||bytes[0]===255&&(bytes[1]&224)===224))return {mime:'audio/mpeg',ext:'mp3'};
 if(['audio/wav','audio/x-wav','audio/wave'].includes(m)&&bytes.subarray(0,4).toString()==='RIFF'&&bytes.subarray(8,12).toString()==='WAVE')return {mime:'audio/wav',ext:'wav'};
 if(['audio/mp4','audio/x-m4a','audio/m4a'].includes(m)&&bytes.subarray(4,8).toString()==='ftyp')return {mime:'audio/mp4',ext:'m4a'};
 fail('format');
}
export async function transcribeWhatsApp(mediaId,env,fetcher=fetch){
 const token=env.META_WA_ACCESS_TOKEN,key=env.MARY_OPENAI_API_KEY,version=env.META_GRAPH_VERSION,phone=env.META_WA_RECIPIENT_ID,model=env.MARY_TRANSCRIPTION_MODEL||'gpt-4o-mini-transcribe';
 if(audioConfigurationIssues(env).length||!validId(mediaId))fail('config');
 const auth={Authorization:'Bearer '+token.trim()};
 const meta=await json(await fetcher('https://graph.facebook.com/'+version+'/'+mediaId+'?phone_number_id='+phone,{headers:auth,redirect:'error',signal:AbortSignal.timeout(8000)}),'metadata');
 if(String(meta.id)!==mediaId||meta.messaging_product&&meta.messaging_product!=='whatsapp'||typeof meta.url!=='string'||!Number.isSafeInteger(Number(meta.file_size))||Number(meta.file_size)<16||Number(meta.file_size)>maxBytes)fail('metadata');
 let u;try{u=new URL(meta.url);}catch{fail('metadata');}
 if(u.protocol!=='https:'||u.hostname!=='lookaside.fbsbx.com'||u.port||u.username||u.password||u.hash)fail('metadata');
 const res=await fetcher(u,{headers:auth,redirect:'error',signal:AbortSignal.timeout(12000)});
 const bytes=await bounded(res,maxBytes,'download');
 if(bytes.length!==Number(meta.file_size))fail('download');
 if(typeof meta.sha256!=='string')fail('metadata');
 const digest=createHash('sha256').update(bytes).digest();if(meta.sha256!==digest.toString('hex')&&meta.sha256!==digest.toString('base64'))fail('download');
 const info=format(bytes,meta.mime_type);
 if(env.MARY_TRANSCRIPTION_BACKEND==='local'){
  let transcript;
  try{transcript=await transcribeLocal(bytes,info.mime,env)}catch(error){fail(error.code==='empty'?'empty':'transcription')}
  if(transcript.length>4000)fail('transcription');
  return transcript;
 }
 const body=new FormData();body.append('file',new Blob([bytes],{type:info.mime}),'voice.'+info.ext);body.append('model',model);body.append('response_format','json');body.append('language','pt');
 const transcription=await json(await fetcher('https://api.openai.com/v1/audio/transcriptions',{method:'POST',headers:{Authorization:'Bearer '+key.trim()},body,redirect:'error',signal:AbortSignal.timeout(30000)}),'transcription');
 const value=typeof transcription.text==='string'?transcription.text.replace(/[\u0000-\u001f\u007f]/g,' ').replace(/\s+/g,' ').trim():'';
 if(!value||value.length>4000)fail('empty');
 return value;
}
export async function runAudioInbox(db,env,fetcher=fetch){
 if(env.MARY_WHATSAPP_AUDIO_ENABLED!=='true')return {submitted:0,failed:0,disabled:true};
 if(audioConfigurationIssues(env).length)return {submitted:0,failed:0,unavailable:true,reason:'config'};
 const limit=env.MARY_TRANSCRIPTION_BACKEND==='local'?1:2;
 const {data,error}=await db.rpc('mary_audio_claim',{p_limit:limit});
 if(error||!Array.isArray(data)||data.length>limit||data.some(j=>!j||!uuid(j.inbox_id)||!uuid(j.lease)||!validId(j.media_id))||new Set(data.map(j=>j.inbox_id)).size!==data.length)throw Error('Audio queue claim failed');
 const outcomes=await Promise.all(data.map(async job=>{
  let text=null,code=null;
  try{text=await transcribeWhatsApp(job.media_id,env,fetcher);}catch(e){code=['metadata','download','format','transcription','empty','timeout','blocked','config'].includes(e?.code)?e.code:e?.name==='TimeoutError'?'timeout':'download';}
  try{
   const r=await db.rpc('mary_audio_finish',{p_inbox:job.inbox_id,p_lease:job.lease,p_transcript:text,p_error:code});
   // Database may reject the transcript after a privacy change while acknowledging the lease.
   // 'submitted' is NOT proof of a persisted transcribed state; use database audit for that.
   return !r.error&&r.data===true&&text!==null?'submitted':'failed';
  }catch{return 'failed';}
 }));
 return {submitted:outcomes.filter(x=>x==='submitted').length,failed:outcomes.filter(x=>x==='failed').length};
}
