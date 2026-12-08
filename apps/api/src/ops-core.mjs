import {createHmac,timingSafeEqual,randomUUID} from 'node:crypto';
const uuid=v=>typeof v==='string'&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(v);
export function opsConfig(env,source='worker'){
 if(env.OPS_ENABLED!=='true'||(source==='n8n'&&env.OPS_N8N_ENABLED!=='true'))return null;
 if(!['worker','n8n'].includes(source))throw Error('Invalid source');
 const url=env.SUPABASE_URL,key=env.OPS_SUPABASE_KEY;
 if(typeof url!=='string'||typeof key!=='string'||!key)throw Error('Ops not configured');
 const parsed=new URL(url);if(parsed.protocol!=='https:'||parsed.username||parsed.password||parsed.search||parsed.hash||parsed.pathname!=='/')throw Error('Invalid Supabase URL');
 if(source==='n8n'&&(typeof env.OPS_N8N_SECRET!=='string'||env.OPS_N8N_SECRET.length<32))throw Error('Webhook secret unavailable');
 return {url,key,secret:source==='n8n'?env.OPS_N8N_SECRET:undefined};
}
export function parseOpsTrigger(raw,signature,timestamp,secret,now=Date.now()){
 if(!Buffer.isBuffer(raw)||raw.length<2||raw.length>1024||typeof signature!=='string'||!/^sha256=[a-f0-9]{64}$/i.test(signature)||typeof timestamp!=='string'||!/^\d{10}$/.test(timestamp)||typeof secret!=='string'||secret.length<32||!Number.isFinite(now)||Math.abs(now-Number(timestamp)*1000)>300000)throw Error('Invalid trigger');
 const expected=createHmac('sha256',secret).update(timestamp+'.').update(raw).digest();
 if(!timingSafeEqual(expected,Buffer.from(signature.slice(7),'hex')))throw Error('Invalid signature');
 const body=JSON.parse(raw.toString('utf8'));if(!body||Array.isArray(body)||Object.keys(body).length!==1||!uuid(body.run_id))throw Error('Invalid trigger payload');
 return body.run_id;
}
export function validateOpsResult(v){
 if(!v||typeof v!=='object')throw Error('Invalid ops result');
 if(v.status==='throttled')return {status:'throttled'};
 if(v.status!=='completed')throw Error('Invalid ops status');
 const out={status:'completed'};
 for(const k of ['expired_holds','cancelled_messages','uncertain_messages','changed_alerts']){if(!Number.isSafeInteger(v[k])||v[k]<0)throw Error('Invalid count');out[k]=v[k];}
 return out;
}
export async function runOpsTick(db,source='worker',runId=randomUUID()){
 if(!uuid(runId)||!['worker','n8n'].includes(source))throw Error('Invalid run');
 const {data,error}=await db.rpc('run_ops_tick',{p_id:runId,p_source:source});
 if(error)throw Error('Operations tick failed');
 return validateOpsResult(data);
}
