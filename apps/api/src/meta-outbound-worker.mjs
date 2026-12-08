import {createClient} from '@supabase/supabase-js';
import {fileURLToPath} from 'node:url';import {resolve} from 'node:path';
import {sendConfig,deliverOne} from './meta-communication.mjs';
export async function runOutbound(env=process.env,clientFactory=createClient,fetcher=fetch){
 if(env.META_OUTBOUND_ENABLED!=='true'||env.META_OUTBOUND_APPROVED!=='true')return {status:'disabled',attempted:0};
 const channel=env.META_OUTBOUND_CHANNEL,config=sendConfig(env,channel),url=env.SUPABASE_URL,key=env.META_OUTBOUND_SUPABASE_KEY;
 if(!config||!url||!key)throw Error('Outbound not configured');const parsed=new URL(url);if(parsed.protocol!=='https:'||parsed.username||parsed.password||parsed.search||parsed.hash)throw Error('Invalid URL');
 const batch=Number(env.META_OUTBOUND_BATCH_SIZE||5);if(!Number.isSafeInteger(batch)||batch<1||batch>10)throw Error('Invalid batch');
 const db=clientFactory(url,key,{auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false}});let attempted=0;const outcomes={};
 for(let i=0;i<batch;i++){const r=await deliverOne(db,config,fetcher);if(r.status==='empty')break;attempted++;outcomes[r.status]=(outcomes[r.status]||0)+1;if(r.status!=='accepted')break;}
 return {status:'completed',attempted,outcomes};
}
if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url)){try{console.log(JSON.stringify(await runOutbound()))}catch{console.error('Outbound worker failed. Reconcile uncertain sends before any further attempt.');process.exitCode=1}}
