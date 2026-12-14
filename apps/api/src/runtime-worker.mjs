import {semanticSmoke} from './mary-semantic.mjs';
import {createClient} from '@supabase/supabase-js';
import {setTimeout as delay} from 'node:timers/promises';
import {runtimePlan,runCycle} from './runtime-policy.mjs';
import {runOperations} from './ops-worker.mjs';import {runMaryWorker} from './mary-worker.mjs';import {runOutbound} from './meta-outbound-worker.mjs';
import {checkoutConfig,checkoutTick} from './stripe-checkout.mjs';
let stripe=null;try{stripe=checkoutConfig(process.env);if(stripe&&!process.env.STRIPE_SUPABASE_KEY)throw Error();}catch{console.error('Stripe configuration invalid.');process.exit(1);}
const plan=runtimePlan(process.env);
if(!plan.ok){console.error(JSON.stringify({status:'invalid_config',problems:plan.problems}));process.exit(1);}
if(process.argv.includes('--check')){console.log(JSON.stringify({status:'config_valid',channels:plan.channels,ops:plan.ops,inbound:plan.inbound,autoFAQ:plan.autoFAQ,outbound:plan.outbound,audio:plan.audio,media:plan.media,semantic:plan.semantic,checkout:stripe?stripe.live?'live':'test':'disabled',notice:'Local validation only; credentials and providers not verified.'}));process.exit(0);}
if(plan.media.enabled&&!plan.media.ready)console.warn(JSON.stringify({status:'media_degraded',problems:plan.media.problems}));
if(plan.audio.enabled&&!plan.audio.ready)console.warn(JSON.stringify({status:'audio_degraded',problems:plan.audio.problems}));
if(plan.semantic.enabled&&!plan.semantic.ready)console.warn(JSON.stringify({status:'semantic_degraded',problems:plan.semantic.problems}));
if(process.env.MARY_SEMANTIC_SMOKE==='true'&&plan.semantic.ready){
 try{
 const report=await semanticSmoke(process.env);
 const db=createClient(process.env.SUPABASE_URL,process.env.MARY_WORKER_SUPABASE_KEY,{auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false}});
 const saved=await db.rpc('mary_cognitive_report',{p_suite:'semantic_v3',p_total:report.total,p_passed:report.passed,p_failed:report.failed});
 console.log(JSON.stringify({status:'semantic_certification',...report,persisted:!saved.error&&saved.data===true}));
 }catch{console.log(JSON.stringify({status:'semantic_certification_failed'}));}
}
const abort=new AbortController();process.on('SIGTERM',()=>abort.abort());process.on('SIGINT',()=>abort.abort());
const steps={ops:()=>runOperations(),inbound:()=>runMaryWorker(),autoFAQ:async()=>{const db=createClient(process.env.SUPABASE_URL,process.env.MARY_WORKER_SUPABASE_KEY,{auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false}});const {data,error}=await db.rpc('queue_mary_auto_faq',{p_limit:20});if(error||!Number.isSafeInteger(data)||data<0||data>20)throw Error('FAQ queue failed');return {queued:data};},outbound:channel=>runOutbound({...process.env,META_OUTBOUND_CHANNEL:channel})};
let failures=0;
while(!abort.signal.aborted){try{const r=await runCycle(plan,steps);if(stripe){const db=createClient(process.env.SUPABASE_URL,process.env.STRIPE_SUPABASE_KEY,{auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false}});r.checkout=await checkoutTick(db,stripe);}console.log(JSON.stringify({status:'cycle_completed',result:r}));failures=0;}catch{failures++;console.error(JSON.stringify({status:'cycle_failed',failures}));}
 if(abort.signal.aborted)break;
 try{await delay(Math.min(300000,plan.intervalMs*Math.max(1,failures)),undefined,{signal:abort.signal});}catch(e){if(e?.name!=='AbortError')throw e;}
}
