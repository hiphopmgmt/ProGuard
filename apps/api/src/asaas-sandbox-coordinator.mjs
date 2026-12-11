import {createSandboxPix,parseAsaasEvent,verifySandboxPayment} from './asaas-pix-sandbox.mjs';
// Transport-neutral coordinator. Store must commit before acknowledging.
// No runtime registration until a dedicated sandbox-only database role exists.
const uuid=x=>typeof x==='string'&&/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(x);
const sandbox=c=>{if(c?.mode!=='sandbox')throw Error('Sandbox required');};
export async function acceptSandboxWebhook(raw,token,c,store){
 if(!c)return {statusCode:503};
 sandbox(c);
 let event;
 try{event=parseAsaasEvent(raw,token,c);}catch{return {statusCode:400};}
 if(!event)return {statusCode:200};
 try{if(await store.enqueueEvent(event)!==true)throw Error();}catch{return {statusCode:503};}
 return {statusCode:200};
}
export async function sandboxChargeTick(store,c,fetcher=fetch,now=Date.now()){
 if(!c)return {status:'disabled'};
 sandbox(c);
 const job=await store.claimCharge();
 if(!job)return {status:'empty'};
 if(!uuid(job.id)||!uuid(job.lease)||job.mode!=='sandbox')throw Error('Invalid charge lease');
 let provider=null;
 try{const result=await createSandboxPix(job,c,fetcher,now);provider=result.provider_payment_id;}catch{/* Creation may have succeeded remotely: no automatic retry. */}
 if(await store.finishCharge(job.id,job.lease,provider)!==true)throw Error('Charge persistence failed');
 return {status:provider?'pending':'uncertain'};
}
export async function sandboxEventTick(store,c,fetcher=fetch,now=Date.now()){
 if(!c)return {status:'disabled'};
 sandbox(c);
 const claimed=await store.claimEvent();
 if(!claimed)return {status:'empty'};
 const {event,job,lease}=claimed;
 if(!uuid(lease)||!event||event.mode!=='sandbox'||!job||job.mode!=='sandbox')throw Error('Invalid event lease');
 let result;
 try{result=await verifySandboxPayment(event,job,c,fetcher,now);}catch{result={status:'retry'};}
 if(await store.finishEvent(event.event_id,lease,result.status,result.amount_minor??null,result.paid_on??null)!==true)throw Error('Event persistence failed');
 return {status:'recorded',outcome:result.status};
}
// Parameterized PostgreSQL repository contract. 'query' must be backed by a
// dedicated sandbox-only connection, with autocommit and no enclosing transaction.
// No credentials, connection factory or privileges are provisioned here.
export function sandboxStore(query){
 const one=async(sql,args=[])=>{const r=await query(sql,args);if(!Array.isArray(r?.rows)||r.rows.length!==1)throw Error('Invalid repository response');return r.rows[0].value;};
 return Object.freeze({
  claimCharge:()=>one('select proguard_private.asaas_sandbox_claim_charge() as value'),
  finishCharge:(id,lease,provider)=>one('select proguard_private.asaas_sandbox_finish_charge($1::uuid,$2::uuid,$3::text) as value',[id,lease,provider]),
  enqueueEvent:e=>one('select proguard_private.asaas_sandbox_enqueue_event($1::text,$2::text,$3::text) as value',[e.event_id,e.provider_payment_id,e.kind]),
  claimEvent:()=>one('select proguard_private.asaas_sandbox_claim_event() as value'),
  finishEvent:(id,lease,status,amount,paid)=>one('select proguard_private.asaas_sandbox_finish_event($1::text,$2::uuid,$3::text,$4::bigint,$5::date) as value',[id,lease,status,amount,paid])
 });
}
