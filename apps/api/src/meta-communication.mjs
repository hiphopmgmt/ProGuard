import {parseMetaBatch} from './meta-ingress.mjs';
const id=(v,max=255)=>typeof v==='string'&&v.length>0&&v.length<=max&&!/[\x00-\x1f]/.test(v);
const timestamp=(v,millis=false)=>{if((typeof v!=='string'&&typeof v!=='number')||!/^\d{1,15}$/.test(String(v)))return null;const n=Number(v)*(millis?1:1000);return Number.isSafeInteger(n)&&n>=946684800000&&n<=Date.now()?new Date(n).toISOString():null;};
export function parseCommunication(raw,signature,secret,channel,account,recipient,includeMedia=false){
 const batch=parseMetaBatch(raw,signature,secret,channel,account,recipient,includeMedia);
 const payload=JSON.parse(raw.toString('utf8'));const times=new Map(),receipts=[];
 const recordTime=(id,at)=>{if(times.has(id)&&times.get(id)!==at)throw Error('Conflicting inbound timestamp');times.set(id,at);};
 const receipt=(provider,sender,status,at)=>{if(id(provider)&&id(sender,128)&&['sent','delivered','read','failed'].includes(status)&&at)receipts.push({provider_id:provider,sender_ref:sender,status,provider_at:at});};
 if(channel==='whatsapp'){for(const e of payload.entry)for(const c of e.changes||[]){if(c.field!=='messages')continue;for(const m of c.value.messages||[])recordTime(m.id,timestamp(m.timestamp));for(const s of c.value.statuses||[])receipt(s.id,s.recipient_id,s.status,timestamp(s.timestamp));}}
 else{for(const e of payload.entry)for(const m of e.messaging||[]){if(m.recipient?.id!==recipient)continue;if(m.message&&!m.message.is_echo)recordTime(m.message.mid,timestamp(m.timestamp,true));if(m.read?.mid)receipt(m.read.mid,m.sender?.id,'read',timestamp(m.timestamp,true));}}
 if(receipts.length>1000)throw Error('Batch too large');
 // An identical repeated message in a signed batch is harmless, but two
 // different payloads for the same message ID must never be silently merged.
 const unique=new Map();
 for(const e of batch.events){
  const v={...e,provider_at:times.get(e.event_id)||null};
  const prior=unique.get(e.event_id);
  if(prior&&JSON.stringify(prior)!==JSON.stringify(v))throw Error('Conflicting inbound message ID');
  unique.set(e.event_id,v);
 }
 const receiptMap=new Map();
 for(const r of receipts){const key=JSON.stringify([r.provider_id,r.sender_ref,r.status,r.provider_at]);receiptMap.set(key,r);}
 return {...batch,events:[...unique.values()],receipts:[...receiptMap.values()]};
}
const numeric=v=>typeof v==='string'&&/^\d{1,32}$/.test(v);
export function sendConfig(env,channel){
 if(env.META_OUTBOUND_ENABLED!=='true'||env.META_OUTBOUND_APPROVED!=='true')return null;
 if(!['whatsapp','instagram'].includes(channel))throw Error('Invalid channel');
 const prefix=channel==='whatsapp'?'META_WA_':'META_IG_';
 const account=env[prefix+'ACCOUNT_ID'],recipient=env[prefix+'RECIPIENT_ID'],token=env[prefix+'ACCESS_TOKEN'],version=env.META_GRAPH_VERSION;
 if(!numeric(account)||!numeric(recipient)||typeof token!=='string'||!token||!/^v\d{1,2}\.0$/.test(version||'')||(channel==='instagram'&&account!==recipient))throw Error('Outbound not configured');
 return {channel,account,recipient,token,version};
}
export function buildSend(job,config){
 if(job.channel!==config.channel||job.account!==config.account||job.recipient!==config.recipient||!numeric(job.to)||!numeric(config.recipient)||!/^v\d{1,2}\.0$/.test(config.version))throw Error('Account mismatch');
 let body;
 if(job.kind==='text'){if(typeof job.text!=='string'||!job.text.trim()||job.text.length>1000)throw Error('Invalid text');body=config.channel==='whatsapp'?{messaging_product:'whatsapp',recipient_type:'individual',to:job.to,type:'text',text:{body:job.text,preview_url:false}}:{recipient:{id:job.to},message:{text:job.text}};}
 else{
  if(config.channel!=='whatsapp'||!job.asset||job.asset.kind!==job.kind)throw Error('Invalid asset');
  const ref=job.asset.provider_ref;
  if(job.kind==='template'){if(typeof ref!=='string'||!/^[a-z0-9_]{1,128}$/.test(ref)||typeof job.asset.language!=='string'||!/^[a-z]{2}(?:_[A-Z]{2})?$/.test(job.asset.language))throw Error('Invalid template');body={messaging_product:'whatsapp',to:job.to,type:'template',template:{name:ref,language:{code:job.asset.language}}};}
  else if(['audio','image','video','document'].includes(job.kind)&&numeric(ref))body={messaging_product:'whatsapp',to:job.to,type:job.kind,[job.kind]:{id:ref}};
  else throw Error('Unsupported media');
 }
 return {url:'https://'+(config.channel==='whatsapp'?'graph.facebook.com':'graph.instagram.com')+'/'+config.version+'/'+config.recipient+'/messages',body};
}
export async function sendMeta(job,config,fetcher=fetch){
 let request;try{request=buildSend(job,config);}catch{return {outcome:'failed',provider:null,code:'invalid_payload'};}
 try{
  const r=await fetcher(request.url,{method:'POST',headers:{Authorization:'Bearer '+config.token,'Content-Type':'application/json'},body:JSON.stringify(request.body),redirect:'error',signal:AbortSignal.timeout(15000)});
  // Bound responses. An unreadable or ambiguous response cannot establish that no send occurred.
  const reader=r.body?.getReader();if(!reader)return {outcome:'uncertain',provider:null,code:'empty_response'};let size=0,parts=[];try{for(;;){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>65536){await reader.cancel();throw Error('Oversize');}parts.push(value);}}finally{reader.releaseLock();}
  const j=JSON.parse(Buffer.concat(parts).toString('utf8'));const provider=config.channel==='whatsapp'?j.messages?.[0]?.id:j.message_id;
  // This worker sends to exactly one recipient. Multiple response IDs or a
  // contradictory recipient must be reconciled, not treated as success.
  if(config.channel==='whatsapp'&&((Array.isArray(j.messages)&&j.messages.length!==1)||(Array.isArray(j.contacts)&&(j.contacts.length!==1||j.contacts[0]?.wa_id!==job.to))))return {outcome:'uncertain',provider:null,code:'recipient_or_message_mismatch'};
  if(config.channel==='instagram'&&j.recipient_id!==undefined&&j.recipient_id!==job.to)return {outcome:'uncertain',provider:null,code:'recipient_or_message_mismatch'};
  if(r.ok&&id(provider)&&!j.error)return {outcome:'accepted',provider,code:null};
  const error=j.error;const code=Number.isSafeInteger(error?.code)?String(error.code):null;
  if(!provider&&code&&r.status===429&&error)return {outcome:'rate_limited',provider:null,code:'meta_'+code};
  if(!provider&&code&&[400,401,403,404].includes(r.status))return {outcome:'failed',provider:null,code:'meta_'+code};
  return {outcome:'uncertain',provider:null,code:'ambiguous_response'};
 }catch{return {outcome:'uncertain',provider:null,code:'transport_unknown'};}
}
export async function deliverOne(db,config,fetcher=fetch){
 const c=await db.rpc('claim_meta_outbound',{p_channel:config.channel,p_account:config.account,p_recipient:config.recipient});
 if(c.error)throw Error('Claim failed');if(!c.data)return {status:'empty'};const job=c.data;
 const result=await sendMeta(job,config,fetcher);
 const f=await db.rpc('finish_meta_outbound',{p_id:job.id,p_lease:job.lease,p_outcome:result.outcome,p_provider:result.provider,p_code:result.code});
 if(f.error||f.data!==true)throw Error('Result persistence failed; never retry ambiguous send');
 return {status:result.outcome};
}
