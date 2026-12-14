import {semanticConfigurationIssues} from './mary-semantic.mjs';
import {mediaInboxIssues} from './mary-media-inbox.mjs';
import {audioConfigurationIssues} from './mary-whatsapp-audio.mjs';
const bool=(env,key)=>env[key]==='true';
const required=(env,key)=>typeof env[key]==='string'&&env[key].trim().length>0;
const numeric=(env,key)=>/^\d{1,32}$/.test(env[key]||'');
export function runtimePlan(env){
 const problems=[];const flags=['OPS_ENABLED','MARY_INBOUND_WORKER_ENABLED','MARY_AUTO_FAQ_ENABLED','META_OUTBOUND_ENABLED','META_OUTBOUND_APPROVED','META_INGRESS_ENABLED','OPS_N8N_ENABLED','MARY_WHATSAPP_AUDIO_ENABLED','MARY_WHATSAPP_MEDIA_ENABLED','MARY_CUSTOMER_DELIVERY_ENABLED','MARY_CUSTOMER_DELIVERY_APPROVED'];
 for(const k of flags)if(env[k]!==undefined&&!['true','false',''].includes(env[k]))problems.push(k+' must be true or false');
 const active=flags.some(k=>bool(env,k));if(active){try{const u=new URL(env.SUPABASE_URL);if(u.protocol!=='https:'||u.username||u.password||u.pathname!=='/'||u.search||u.hash)throw Error();}catch{problems.push('SUPABASE_URL invalid');}}
 const need=(key)=>{if(!required(env,key))problems.push(key+' missing');};
 if(bool(env,'OPS_ENABLED'))need('OPS_SUPABASE_KEY');
 if(bool(env,'OPS_N8N_ENABLED')){if(!bool(env,'OPS_ENABLED'))problems.push('OPS_N8N_ENABLED requires OPS_ENABLED');if((env.OPS_N8N_SECRET||'').length<32)problems.push('OPS_N8N_SECRET missing or too short');}
 if(bool(env,'MARY_INBOUND_WORKER_ENABLED'))need('MARY_WORKER_SUPABASE_KEY');
 const mediaRequested=bool(env,'MARY_WHATSAPP_MEDIA_ENABLED');
 const mediaProblems=mediaRequested?[...(!bool(env,'MARY_INBOUND_WORKER_ENABLED')?['Media requires inbound worker']:[]),...mediaInboxIssues(env)]:[];
 if(bool(env,'MARY_CUSTOMER_DELIVERY_ENABLED') &&
    !['META_INGRESS_ENABLED','META_OUTBOUND_ENABLED','META_OUTBOUND_APPROVED','MARY_INBOUND_WORKER_ENABLED','MARY_CUSTOMER_DELIVERY_APPROVED'].every(key=>bool(env,key)))
   problems.push('Customer delivery requires approved ingress, inbound and outbound');
 const audioRequested=bool(env,'MARY_WHATSAPP_AUDIO_ENABLED');
 const audioProblems=audioRequested?[...(!bool(env,'MARY_INBOUND_WORKER_ENABLED')?['Audio requires inbound worker']:[]),...audioConfigurationIssues(env)]:[];
 const semanticRequested=bool(env,'MARY_SEMANTIC_ENABLED');
 const semanticProblems=semanticRequested?[...(!bool(env,'MARY_INBOUND_WORKER_ENABLED')?['Semantic planning requires inbound worker']:[]),...semanticConfigurationIssues(env)]:[];
 const channels=(env.META_RUNTIME_CHANNELS||'').split(',').map(x=>x.trim()).filter(Boolean);
 if(new Set(channels).size!==channels.length||channels.some(x=>!['whatsapp','instagram'].includes(x)))problems.push('META_RUNTIME_CHANNELS invalid');
 if(bool(env,'META_INGRESS_ENABLED')||bool(env,'META_OUTBOUND_ENABLED')){
  if(!channels.length)problems.push('META_RUNTIME_CHANNELS missing');
  for(const c of channels){const p=c==='whatsapp'?'META_WA_':'META_IG_';if(!numeric(env,p+'ACCOUNT_ID')||!numeric(env,p+'RECIPIENT_ID')||(c==='instagram'&&env[p+'ACCOUNT_ID']!==env[p+'RECIPIENT_ID']))problems.push(p+' account identifiers invalid');
   if(bool(env,'META_INGRESS_ENABLED')){need(p+'APP_SECRET');if((env[p+'VERIFY_TOKEN']||'').length<16)problems.push(p+'VERIFY_TOKEN missing or too short');}
   if(bool(env,'META_OUTBOUND_ENABLED'))need(p+'ACCESS_TOKEN');
  }
 }
 if(bool(env,'META_INGRESS_ENABLED'))need('META_INGRESS_SUPABASE_KEY');
 if(bool(env,'META_OUTBOUND_ENABLED')){if(!bool(env,'META_OUTBOUND_APPROVED'))problems.push('Outbound approval missing');need('META_OUTBOUND_SUPABASE_KEY');if(!/^v\d{1,2}\.0$/.test(env.META_GRAPH_VERSION||''))problems.push('META_GRAPH_VERSION missing or invalid');}
 if(bool(env,'MARY_AUTO_FAQ_ENABLED')){if(!bool(env,'MARY_INBOUND_WORKER_ENABLED')||!bool(env,'META_OUTBOUND_ENABLED')||!bool(env,'META_OUTBOUND_APPROVED'))problems.push('Auto FAQ requires inbound worker and approved outbound');}
 const seconds=Number(env.RUNTIME_INTERVAL_SECONDS||60);if(!Number.isSafeInteger(seconds)||seconds<5||seconds>300)problems.push('RUNTIME_INTERVAL_SECONDS must be 5–300');
 return {ok:problems.length===0,problems,media:{enabled:mediaRequested,ready:mediaRequested&&mediaProblems.length===0,problems:mediaProblems},audio:{enabled:audioRequested,ready:audioRequested&&audioProblems.length===0,problems:audioProblems},semantic:{enabled:semanticRequested,ready:semanticRequested&&semanticProblems.length===0,problems:semanticProblems},channels,intervalMs:seconds*1000,ops:bool(env,'OPS_ENABLED'),inbound:bool(env,'MARY_INBOUND_WORKER_ENABLED'),autoFAQ:bool(env,'MARY_AUTO_FAQ_ENABLED'),outbound:bool(env,'META_OUTBOUND_ENABLED')&&bool(env,'META_OUTBOUND_APPROVED')};
}
export async function runCycle(plan,steps){
 if(!plan.ok)throw Error('Runtime configuration invalid');
 const result={};
 if(plan.ops)result.ops=await steps.ops();
 if(plan.inbound)result.inbound=await steps.inbound();
 if(plan.autoFAQ)result.autoFAQ=await steps.autoFAQ();
 if(plan.outbound)for(const channel of plan.channels){const r=await steps.outbound(channel);result[channel]=r;if(r?.outcomes?.uncertain||r?.outcomes?.failed)break;}
 return result;
}
