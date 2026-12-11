// Sandbox-only provider adapter. No routes or workers invoke this module until
// the approved charge ledger, event inbox and reconciliation RPCs are deployed.
import {timingSafeEqual} from 'node:crypto';
const BASE='https://api-sandbox.asaas.com/v3/';
const uuid=v=>typeof v==='string'&&/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(v);
const customer=v=>typeof v==='string'&&/^cus_[A-Za-z0-9_-]{1,100}$/.test(v);
const payment=v=>typeof v==='string'&&/^pay_[A-Za-z0-9_-]{1,100}$/.test(v);
const eventId=v=>typeof v==='string'&&/^evt_[A-Za-z0-9_&-]{1,200}$/.test(v);
const cents=v=>typeof v==='number'&&Number.isSafeInteger(v)&&v>=100&&v<=99999999;
const date=v=>typeof v==='string'&&/^\d{4}-\d{2}-\d{2}$/.test(v)&&Number.isFinite(Date.parse(v+'T00:00:00Z'))&&new Date(v+'T00:00:00Z').toISOString().slice(0,10)===v;
const localDay=now=>new Date(now-10800000).toISOString().slice(0,10);
const secret=v=>typeof v==='string'&&v.length>=32&&v.length<=255&&!/\s/.test(v);
export function asaasSandboxConfig(env){
 if(env.ASAAS_SANDBOX_ENABLED!=='true')return null;
 if(env.ASAAS_MODE!=='sandbox'||env.ASAAS_SANDBOX_APPROVED!=='true'||!secret(env.ASAAS_SANDBOX_API_KEY)||!secret(env.ASAAS_SANDBOX_WEBHOOK_TOKEN)||env.ASAAS_SANDBOX_API_KEY===env.ASAAS_SANDBOX_WEBHOOK_TOKEN)throw Error('Asaas sandbox configuration invalid');
 return Object.freeze({mode:'sandbox',apiKey:env.ASAAS_SANDBOX_API_KEY,webhookToken:env.ASAAS_SANDBOX_WEBHOOK_TOKEN});
}
function config(c){if(c?.mode!=='sandbox'||!secret(c.apiKey)||!secret(c.webhookToken)||c.apiKey===c.webhookToken)throw Error('Sandbox required');}
async function request(c,path,method,body,fetcher){
 config(c);
 if(!/^payments(?:\/pay_[A-Za-z0-9_-]{1,100}(?:\/pixQrCode)?)?$/.test(path))throw Error('Invalid provider path');
 const r=await fetcher(BASE+path,{method,headers:{access_token:c.apiKey,'User-Agent':'ProGuard-Sandbox/1.0',Accept:'application/json',...(body?{'Content-Type':'application/json'}:{})},...(body?{body:JSON.stringify(body)}:{}),redirect:'error',signal:AbortSignal.timeout(15000)});
 if(!r.ok||!r.body)throw Error('Asaas response unavailable');
 const reader=r.body.getReader(),chunks=[];let total=0;
 try{while(true){const {done,value}=await reader.read();if(done)break;total+=value.byteLength;if(total>524288){await reader.cancel();throw Error('Asaas response too large');}chunks.push(value);}}finally{reader.releaseLock();}
 const data=JSON.parse(Buffer.concat(chunks).toString('utf8'));if(!data||typeof data!=='object'||Array.isArray(data))throw Error('Invalid Asaas response');return data;
}
function minor(v){
 if(typeof v!=='number'||!Number.isFinite(v)||!/^\d+(?:\.\d{1,2})?$/.test(String(v)))throw Error('Invalid provider amount');
 const [whole,fraction='']=String(v).split('.');const n=Number(whole)*100+Number((fraction+'00').slice(0,2));if(!cents(n))throw Error('Amount outside policy');return n;
}
function expected(j){
 if(!j||j.mode!=='sandbox'||!uuid(j.id)||!customer(j.customer_id)||!cents(j.amount_minor)||!date(j.due_date))throw Error('Invalid approved charge snapshot');
 return j;
}
function bound(p,j,id){
 if(p.object!=='payment'||!payment(p.id)||(id&&p.id!==id)||p.customer!==j.customer_id||p.externalReference!==j.id||p.billingType!=='PIX'||minor(p.value)!==j.amount_minor||p.dueDate!==j.due_date||p.deleted!==false)throw Error('Provider charge mismatch');
 return p;
}
export async function createSandboxPix(job,c,fetcher=fetch,now=Date.now()){
 config(c);const j=expected(job);
 if(j.approved!==true||j.due_date<localDay(now)||j.due_date>localDay(now+30*86400000)||j.provider_payment_id!=null)throw Error('Charge not eligible');
 // Caller must hold a durable one-use creation lease before invoking. No retry.
 const p=bound(await request(c,'payments','POST',{customer:j.customer_id,billingType:'PIX',value:j.amount_minor/100,dueDate:j.due_date,externalReference:j.id,description:'ProGuard - cobrança sandbox'},fetcher),j);
 if(p.status!=='PENDING')throw Error('Unexpected initial charge state');
 return {provider_payment_id:p.id,mode:'sandbox',status:'pending'};
}
export async function sandboxPixCode(job,c,fetcher=fetch,now=Date.now()){
 const j=expected(job);if(!payment(j.provider_payment_id))throw Error('Missing stored provider ID');
 const p=bound(await request(c,'payments/'+j.provider_payment_id,'GET',null,fetcher),j,j.provider_payment_id);
 if(p.status!=='PENDING'||j.due_date<localDay(now))throw Error('Charge unavailable');
 const q=await request(c,'payments/'+p.id+'/pixQrCode','GET',null,fetcher);
 if(typeof q.payload!=='string'||q.payload.length<20||q.payload.length>2048||!/^[\x20-\x7E]+$/.test(q.payload)||typeof q.expirationDate!=='string')throw Error('Invalid Pix payload');
 // Do not equate QR expiration with a booking hold. Return no image or untrusted URLs.
 const stamp=/^(\d{4}-\d{2}-\d{2})[ T](\d{2}:\d{2}:\d{2})$/.exec(q.expirationDate);
 if(!stamp||!date(stamp[1])||!/^([01]\d|2[0-3]):[0-5]\d:[0-5]\d$/.test(stamp[2])||Date.parse(stamp[1]+'T'+stamp[2]+'-03:00')<=now)throw Error('Expired or invalid Pix payload');
 return {payload:q.payload,expires_at:new Date(stamp[1]+'T'+stamp[2]+'-03:00').toISOString()};
}
const relevant=new Set(['PAYMENT_RECEIVED','PAYMENT_CONFIRMED','PAYMENT_OVERDUE','PAYMENT_DELETED','PAYMENT_REFUNDED','PAYMENT_PARTIALLY_REFUNDED','PAYMENT_REFUND_IN_PROGRESS','PAYMENT_CHARGEBACK_REQUESTED']);
export function parseAsaasEvent(raw,token,c){
 config(c);
 if(!Buffer.isBuffer(raw)||raw.length<2||raw.length>262144||typeof token!=='string'||token.length>255)throw Error('Invalid webhook');
 const a=Buffer.from(token),b=Buffer.from(c.webhookToken);if(a.length!==b.length||!timingSafeEqual(a,b))throw Error('Invalid webhook token');
 const e=JSON.parse(raw.toString('utf8'));if(!e||!eventId(e.id)||typeof e.event!=='string')throw Error('Invalid event');
 if(!relevant.has(e.event))return null;
 if(!payment(e.payment?.id))throw Error('Invalid payment ID');
 // Never use webhook amount, reference or status as evidence. Persist event ID
 // and payment ID before acknowledgement; look up the local charge independently.
 return {event_id:e.id,provider_payment_id:e.payment.id,kind:e.event,mode:'sandbox'};
}
export async function verifySandboxPayment(event,job,c,fetcher=fetch,now=Date.now()){
 config(c);const j=expected(job);
 if(!event||event.mode!=='sandbox'||!eventId(event.event_id)||!relevant.has(event.kind)||!payment(j.provider_payment_id)||event.provider_payment_id!==j.provider_payment_id)throw Error('Event mapping mismatch');
 const p=bound(await request(c,'payments/'+j.provider_payment_id,'GET',null,fetcher),j,j.provider_payment_id);
 // Preliminary notices are processed without settlement or a sticky review state.
 if(event.kind==='PAYMENT_CONFIRMED'&&['PENDING','CONFIRMED','RECEIVED'].includes(p.status)&&(p.refunds==null||Array.isArray(p.refunds)&&p.refunds.length===0)&&p.chargeback==null)
  return {event_id:event.event_id,charge_id:j.id,provider_payment_id:p.id,status:'observed',mode:'sandbox'};
 if(event.kind!=='PAYMENT_RECEIVED'||p.status!=='RECEIVED'||!date(p.paymentDate)||p.paymentDate>localDay(now)||p.paymentDate>j.due_date||p.refunds!=null&&(!Array.isArray(p.refunds)||p.refunds.length!==0)||p.chargeback!=null){
  return {event_id:event.event_id,charge_id:j.id,provider_payment_id:p.id,status:'review_required',mode:'sandbox'};
 }
 return {event_id:event.event_id,charge_id:j.id,provider_payment_id:p.id,amount_minor:j.amount_minor,paid_on:p.paymentDate,status:'receipt_evidence',mode:'sandbox'};
}
