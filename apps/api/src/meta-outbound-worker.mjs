import {createClient} from '@supabase/supabase-js';
import {fileURLToPath} from 'node:url';import {resolve} from 'node:path';
import {sendConfig,deliverOne,sendMeta} from './meta-communication.mjs';
export async function deliverReminder(db,config,fetcher=fetch,updates=false){
 const claimed=await db.rpc(updates?'claim_mary_update':'claim_mary_reminder',{p_account:config.account,p_recipient:config.recipient});
 if(claimed.error)throw Error('Reminder claim failed');
 if(!claimed.data)return {status:'empty'};
 const job=claimed.data;
 const result=await sendMeta(job,config,fetcher);
 // A reminder reserves a single attempt. Do not reuse the legacy retry queue.
 const status=result.outcome==='rate_limited'?'failed':result.outcome;
 const finished=await db.rpc('finish_meta_outbound',{p_id:job.id,p_lease:job.lease,p_outcome:status,p_provider:result.provider,p_code:result.code});
 if(finished.error||finished.data!==true)throw Error('Reminder result unavailable. Reconcile before resending.');
 return {status};
}
export async function runOutbound(env=process.env,clientFactory=createClient,fetcher=fetch){
 if(env.META_OUTBOUND_ENABLED!=='true'||env.META_OUTBOUND_APPROVED!=='true')return {status:'disabled',attempted:0};
 const channel=env.META_OUTBOUND_CHANNEL,config=sendConfig(env,channel),url=env.SUPABASE_URL,key=env.META_OUTBOUND_SUPABASE_KEY;
 if(!config||!url||!key)throw Error('Outbound not configured');const parsed=new URL(url);if(parsed.protocol!=='https:'||parsed.username||parsed.password||parsed.search||parsed.hash)throw Error('Invalid URL');
 const batch=Number(env.META_OUTBOUND_BATCH_SIZE||5);if(!Number.isSafeInteger(batch)||batch<1||batch>10)throw Error('Invalid batch');
 const db=clientFactory(url,key,{auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false}});let attempted=0;const outcomes={};
 if(channel==='whatsapp'&&env.MARY_REMINDER_DELIVERY_ENABLED==='true'){
  const reminder=await deliverReminder(db,config,fetcher);
  if(reminder.status!=='empty'){attempted++;outcomes[reminder.status]=1;}
  if(reminder.status!=='empty'&&reminder.status!=='accepted')return {status:'completed',attempted,outcomes};
 }
 if(channel==='whatsapp'&&attempted<batch&&env.MARY_COMMITTED_UPDATES_ENABLED==='true'){
  const update=await deliverReminder(db,config,fetcher,true);
  if(update.status!=='empty'){attempted++;outcomes[update.status]=(outcomes[update.status]||0)+1;}
  if(update.status!=='empty'&&update.status!=='accepted')return {status:'completed',attempted,outcomes};
 }
 for(let i=attempted;i<batch;i++){const r=await deliverOne(db,config,fetcher);if(r.status==='empty')break;attempted++;outcomes[r.status]=(outcomes[r.status]||0)+1;if(r.status!=='accepted')break;}
 return {status:'completed',attempted,outcomes};
}
if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url)){try{console.log(JSON.stringify(await runOutbound()))}catch{console.error('Outbound worker failed. Reconcile uncertain sends before any further attempt.');process.exitCode=1}}
