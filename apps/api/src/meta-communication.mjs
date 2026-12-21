import {parseMetaBatch} from './meta-ingress.mjs';
const id=(v,max=255)=>typeof v==='string'&&v.length>0&&v.length<=max&&!/[\x00-\x1f]/.test(v);
const timestamp=(v,millis=false)=>{if((typeof v!=='string'&&typeof v!=='number')||!/^\d{1,15}$/.test(String(v)))return null;const n=Number(v)*(millis?1:1000);return Number.isSafeInteger(n)&&n>=946684800000&&n<=Date.now()?new Date(n).toISOString():null;};
export function parseCommunication(raw,signature,secret,channel,account,recipient){
 const batch=parseMetaBatch(raw,signature,secret,channel,account,recipient);
 const payload=JSON.parse(raw.toString('utf8'));const times=new Map(),receipts=[];
 const receipt=(provider,sender,status,at)=>{if(id(provider)&&id(sender,128)&&['sent','delivered','read','failed'].includes(status)&&at)receipts.push({provider_id:provider,sender_ref:sender,status,provider_at:at});};
 if(channel==='whatsapp'){for(const e of payload.entry)for(const c of e.changes||[]){if(c.field!=='messages')continue;for(const m of c.value.messages||[])times.set(m.id,timestamp(m.timestamp));for(const s of c.value.statuses||[])receipt(s.id,s.recipient_id,s.status,timestamp(s.timestamp));}}
 else{for(const e of payload.entry)for(const m of e.messaging||[]){if(m.recipient?.id!==recipient)continue;if(m.message&&!m.message.is_echo)times.set(m.message.mid,timestamp(m.timestamp,true));if(m.read?.mid)receipt(m.read.mid,m.sender?.id,'read',timestamp(m.timestamp,true));}}
 if(receipts.length>1000)throw Error('Batch too large');
 return {...batch,events:batch.events.map(e=>({...e,provider_at:times.get(e.event_id)||null})),receipts};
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
 const audience=job.audience==='group'?'group':'individual';
 if(job.channel!==config.channel||job.account!==config.account||job.recipient!==config.recipient||!numeric(config.recipient)||!/^v\d{1,2}\.0$/.test(config.version))throw Error('Account mismatch');
 if(audience==='group'){if(config.channel!=='whatsapp'||typeof job.to!=='string'||!/^\d{5,32}(@g\.us)?$/.test(job.to))throw Error('Invalid group');}
 else if(!numeric(job.to))throw Error('Account mismatch');
 let body;
 if(job.kind==='text'){if(typeof job.text!=='string'||!job.text.trim()||job.text.length>1000)throw Error('Invalid text');body=config.channel==='whatsapp'?{messaging_product:'whatsapp',recipient_type:audience,to:job.to,type:'text',text:{body:job.text,preview_url:false}}:{recipient:{id:job.to},message:{text:job.text}};}
 else if(job.kind==='interactive'){
  if(config.channel!=='whatsapp'||audience!=='individual'||typeof job.text!=='string'||!job.text.trim()||job.text.length>1000||!Array.isArray(job.buttons)||job.buttons.length<1||job.buttons.length>3)throw Error('Invalid interactive');
  const buttons=job.buttons.map(button=>{if(!button||typeof button.id!=='string'||typeof button.title!=='string'||!/^[A-Za-z0-9:_-]{1,256}$/.test(button.id)||button.title.trim().length<1||button.title.trim().length>20)throw Error('Invalid button');return {type:'reply',reply:{id:button.id,title:button.title.trim()}};});
  body={messaging_product:'whatsapp',recipient_type:'individual',to:job.to,type:'interactive',interactive:{type:'button',body:{text:job.text},action:{buttons}}};
 }
 else{
  if(config.channel!=='whatsapp'||!job.asset||job.asset.kind!==job.kind)throw Error('Invalid asset');
  const ref=job.asset.provider_ref;
  if(job.kind==='template'){if(typeof ref!=='string'||!/^[a-z0-9_]{1,128}$/.test(ref)||typeof job.asset.language!=='string'||!/^[a-z]{2}(?:_[A-Z]{2})?$/.test(job.asset.language))throw Error('Invalid template');body={messaging_product:'whatsapp',to:job.to,type:'template',template:{name:ref,language:{code:job.asset.language}}};}
  else if(['audio','image','video','document'].includes(job.kind)&&numeric(ref))body={messaging_product:'whatsapp',to:job.to,type:job.kind,[job.kind]:{id:ref}};
  else throw Error('Unsupported media');
 }
 return {url:'https://'+(config.channel==='whatsapp'?'graph.facebook.com':'graph.instagram.com')+'/'+config.version+'/'+config.recipient+'/messages',body};
}
const inboundId=v=>typeof v==='string'&&/^wamid\.[A-Za-z0-9._=-]{8,240}$/.test(v);
export function buildTyping(messageId,config){
 if(config?.channel!=='whatsapp'||!numeric(config.recipient)||!/^v\d{1,2}\.0$/.test(config.version||'')||!inboundId(messageId))throw Error('Invalid typing target');
 return {url:'https://graph.facebook.com/'+config.version+'/'+config.recipient+'/messages',body:{messaging_product:'whatsapp',status:'read',message_id:messageId,typing_indicator:{type:'text'}}};
}
export async function showTyping(messageId,config,fetcher=fetch){
 let request;try{request=buildTyping(messageId,config);}catch{return false;}
 try{
  const r=await fetcher(request.url,{method:'POST',headers:{Authorization:'Bearer '+config.token,'Content-Type':'application/json'},body:JSON.stringify(request.body),redirect:'error',signal:AbortSignal.timeout(8000)});
  const text=await r.text();
  if(!r.ok||text.length>4096)return false;
  const j=JSON.parse(text);
  return j?.success===true&&!j.error;
 }catch{return false;}
}
export async function sendMeta(job,config,fetcher=fetch){
 let request;try{request=buildSend(job,config);}catch{return {outcome:'failed',provider:null,code:'invalid_payload'};}
 try{
  const r=await fetcher(request.url,{method:'POST',headers:{Authorization:'Bearer '+config.token,'Content-Type':'application/json'},body:JSON.stringify(request.body),redirect:'error',signal:AbortSignal.timeout(15000)});
  // Bound responses. An unreadable or ambiguous response cannot establish that no send occurred.
  const reader=r.body?.getReader();if(!reader)return {outcome:'uncertain',provider:null,code:'empty_response'};let size=0,parts=[];try{for(;;){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>65536){await reader.cancel();throw Error('Oversize');}parts.push(value);}}finally{reader.releaseLock();}
  const j=JSON.parse(Buffer.concat(parts).toString('utf8'));const provider=config.channel==='whatsapp'?j.messages?.[0]?.id:j.message_id;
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
 if(config.channel==='whatsapp'&&job.inbound_message_id)await showTyping(job.inbound_message_id,config,fetcher);
 const result=await sendMeta(job,config,fetcher);
 const f=await db.rpc('finish_meta_outbound',{p_id:job.id,p_lease:job.lease,p_outcome:result.outcome,p_provider:result.provider,p_code:result.code});
 if(f.error||f.data!==true)throw Error('Result persistence failed; never retry ambiguous send');
 return {status:result.outcome};
}
