import {createHmac,timingSafeEqual} from 'node:crypto';
const uuid=v=>typeof v==='string'&&/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(v);
const session=(v,live)=>typeof v==='string'&&new RegExp('^cs_'+(live?'live':'test')+'_[A-Za-z0-9]{1,200}$').test(v);
const intent=v=>typeof v==='string'&&/^pi_[A-Za-z0-9]{1,200}$/.test(v);
const amount=v=>typeof v==='string'&&/^\d{1,8}$/.test(v)&&Number(v)>=100&&Number(v)<=99999999;
function safeReturn(v){const u=new URL(v);if(u.protocol!=='https:'||u.username||u.password||u.hash||u.search||u.port)throw Error('Invalid return URL');return u.toString();}
export function checkoutConfig(env){
 if(env.STRIPE_CHECKOUT_ENABLED!=='true'||env.STRIPE_CHECKOUT_APPROVED!=='true')return null;
 const mode=env.STRIPE_CHECKOUT_MODE,live=mode==='live';if(!['test','live'].includes(mode)||live&&env.STRIPE_CHECKOUT_LIVE_APPROVED!=='true')throw Error('Invalid checkout mode');
 const secret=env.STRIPE_SECRET_KEY,webhook=env.STRIPE_WEBHOOK_SECRET,version=env.STRIPE_API_VERSION;
 if(typeof secret!=='string'||!new RegExp('^(sk|rk)_'+mode+'_[A-Za-z0-9_]+$').test(secret)||typeof webhook!=='string'||!/^whsec_[A-Za-z0-9_]+$/.test(webhook)||!(/^\d{4}-\d{2}-\d{2}\.[a-z]+$/).test(version||''))throw Error('Checkout configuration invalid');
 return {secret,webhook,version,live,success:safeReturn(env.STRIPE_SUCCESS_URL),cancel:safeReturn(env.STRIPE_CANCEL_URL)};
}
async function jsonRequest(path,config,fetcher=fetch,options={}){
 const r=await fetcher('https://api.stripe.com/v1/'+path,{...options,headers:{Authorization:'Bearer '+config.secret,'Stripe-Version':config.version,...options.headers},redirect:'error',signal:AbortSignal.timeout(15000)});
 if(!r.ok||!r.body)throw Error('Provider response unavailable');
 const reader=r.body.getReader(),parts=[];let size=0;
 try{for(;;){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>262144){await reader.cancel();throw Error('Response too large');}parts.push(value);}}finally{reader.releaseLock();}
 return JSON.parse(Buffer.concat(parts).toString('utf8'));
}
export function checkoutParams(job,c,now=Date.now()){
 if(!uuid(job.id)||!amount(job.amount_minor)||job.live!==c.live)throw Error('Invalid checkout job');
 return new URLSearchParams({mode:'payment',success_url:c.success,cancel_url:c.cancel,client_reference_id:job.id,'metadata[proguard_checkout_id]':job.id,'payment_method_types[0]':'card','line_items[0][quantity]':'1','line_items[0][price_data][currency]':'brl','line_items[0][price_data][unit_amount]':job.amount_minor,'line_items[0][price_data][product_data][name]':'ProGuard - recebível aprovado','adaptive_pricing[enabled]':'false',expires_at:String(Math.floor(now/1000)+2100)});
}
function validSession(s,id,config){return s&&s.object==='checkout.session'&&session(s.id,config.live)&&s.client_reference_id===id&&s.metadata?.proguard_checkout_id===id&&s.livemode===config.live&&s.mode==='payment'&&s.currency==='brl'&&Number.isSafeInteger(s.amount_total)&&amount(String(s.amount_total));}
export async function createCheckout(job,c,fetcher=fetch,now=Date.now()){
 const body=checkoutParams(job,c,now);
 const s=await jsonRequest('checkout/sessions',c,fetcher,{method:'POST',headers:{'Content-Type':'application/x-www-form-urlencoded','Idempotency-Key':'proguard-checkout-'+job.id},body:body.toString()});
 if(!validSession(s,job.id,c)||s.amount_total!==Number(job.amount_minor)||s.status!=='open'||s.payment_status!=='unpaid'||typeof s.url!=='string'||s.url.length>4096||!Number.isSafeInteger(s.expires_at)||s.expires_at*1000<=now||s.expires_at*1000>now+7200000)throw Error('Invalid checkout response');
 const url=new URL(s.url);if(url.protocol!=='https:'||url.hostname!=='checkout.stripe.com'||url.username||url.password||url.port||!url.pathname.startsWith('/c/pay/'+s.id))throw Error('Invalid checkout link');
 return {session:s.id,url:s.url,expires:new Date(s.expires_at*1000).toISOString()};
}
export function parseStripeEvent(raw,signature,c,now=Date.now()){
 if(!Buffer.isBuffer(raw)||raw.length<2||raw.length>262144||typeof signature!=='string'||signature.length>4096)throw Error('Invalid webhook');
 const pairs=signature.split(',').map(v=>v.trim().split('='));const ts=pairs.filter(p=>p[0]==='t');const sigs=pairs.filter(p=>p[0]==='v1'&&/^[0-9a-f]{64}$/i.test(p[1]||''));
 if(ts.length!==1||!/^\d{10}$/.test(ts[0][1]||'')||!sigs.length||Math.abs(now-Number(ts[0][1])*1000)>300000)throw Error('Invalid signature');
 const expected=createHmac('sha256',c.webhook).update(ts[0][1]+'.').update(raw).digest();if(!sigs.some(p=>timingSafeEqual(expected,Buffer.from(p[1],'hex'))))throw Error('Invalid signature');
 const e=JSON.parse(raw.toString('utf8'));
 if(e.object!=='event'||typeof e.id!=='string'||!/^evt_[A-Za-z0-9]{1,200}$/.test(e.id)||e.livemode!==c.live||e.account||e.context)throw Error('Invalid event');
 if(!['checkout.session.completed','checkout.session.expired'].includes(e.type))return null;
 const s=e.data?.object;if(!session(s?.id,c.live))throw Error('Invalid session');
 // Ignore unrelated Stripe account checkouts; never infer ownership from a payment amount.
 const id=s.metadata?.proguard_checkout_id;if(!uuid(id)||s.client_reference_id!==id)return null;
 return {event:e.id,session:s.id,id,kind:e.type==='checkout.session.completed'?'paid':'expired'};
}
export async function verifyCheckoutEvent(e,c,fetcher=fetch,now=Date.now()){
 const s=await jsonRequest('checkout/sessions/'+e.session+'?expand[]=payment_intent.latest_charge',c,fetcher);
 if(!validSession(s,e.id,c)||s.id!==e.session)throw Error('Session mismatch');
 if(e.kind==='expired'){if(s.status!=='expired')throw Error('Not expired');return {p_event:e.event,p_id:e.id,p_session:s.id,p_kind:'expired',p_live:c.live,p_amount:s.amount_total,p_intent:null,p_paid_at:null};}
 const pi=s.payment_intent,charge=pi?.latest_charge;
 if(s.status!=='complete'||s.payment_status!=='paid'||!intent(pi?.id)||pi.status!=='succeeded'||pi.currency!=='brl'||pi.amount_received!==s.amount_total||pi.livemode!==c.live||!charge||charge.paid!==true||charge.refunded!==false||charge.amount_refunded!==0||charge.disputed!==false||charge.currency!=='brl'||charge.amount!==s.amount_total||!Number.isSafeInteger(charge.created)||charge.created*1000>now)throw Error('Payment not verified');
 return {p_event:e.event,p_id:e.id,p_session:s.id,p_kind:'paid',p_live:c.live,p_amount:s.amount_total,p_intent:pi.id,p_paid_at:new Date(charge.created*1000).toISOString()};
}
export async function checkoutTick(db,c,fetcher=fetch){
 const r=await db.rpc('claim_payment_checkout',{p_live:c.live});if(r.error)throw Error('Checkout claim failed');if(!r.data)return {status:'empty'};const job=r.data;
 let result=null;try{result=await createCheckout(job,c,fetcher)}catch{/* Never blindly retry an ambiguous creation. */}
 const f=await db.rpc('finish_payment_checkout',{p_id:job.id,p_lease:job.lease,p_session:result?.session||null,p_url:result?.url||null,p_expires:result?.expires||null});
 if(f.error||f.data!==true)throw Error('Checkout persistence failed');return {status:result?'open':'uncertain'};
}
