import {runSemanticInbox} from './mary-semantic.mjs';
import {runAudioInbox} from './mary-whatsapp-audio.mjs';
import {sendConfig,showTyping} from './meta-communication.mjs';
import {createClient} from '@supabase/supabase-js';
import {fileURLToPath} from 'node:url';
import {resolve} from 'node:path';
// A bounded, explicit one-shot worker. No scheduler or customer sends.
export async function runMaryWorker(env=process.env,clientFactory=createClient,fetcher=fetch){
 if(env.MARY_INBOUND_WORKER_ENABLED!=='true')return {status:'disabled',processed:0};
 const url=env.SUPABASE_URL,key=env.MARY_WORKER_SUPABASE_KEY;
 if(!url||!key)throw Error('Worker not configured');
 const parsed=new URL(url);
 if(parsed.protocol!=='https:'||parsed.username||parsed.password||parsed.search||parsed.hash)throw Error('Invalid Supabase URL');
 const batch=Number(env.MARY_WORKER_BATCH_SIZE||20);
 if(!Number.isSafeInteger(batch)||batch<1||batch>50)throw Error('Invalid batch size');
 const db=clientFactory(url,key,{auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false}});
 let typing=0;
 let config=null;try{config=sendConfig(env,'whatsapp');}catch{config=null;}
 if(config){
  const targets=await db.rpc('mary_typing_targets',{p_limit:Math.min(batch,20)});
  if(!targets.error&&Array.isArray(targets.data)){
   for(const messageId of targets.data)if(await showTyping(messageId,config,fetcher))typing++;
  }
 }
 const audio=await runAudioInbox(db,env).catch(()=>({submitted:0,failed:1,unavailable:true}));
 const semantic=await runSemanticInbox(db,env).catch(()=>({submitted:0,failed:1,unavailable:true}));
 const {data,error}=await db.rpc('process_mary_inbound',{p_limit:batch});
 if(error||!Number.isSafeInteger(data)||data<0||data>batch)throw Error('Mary worker transaction failed');
 return {status:'review_only',processed:data,audio,semantic,typing};
}
if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url)){
 try{console.log(JSON.stringify(await runMaryWorker()))}catch{console.error('Mary worker failed; no delivery attempted.');process.exitCode=1}
}
