import {probe} from './mary-probe.mjs';
import {runtimePlan} from './runtime-policy.mjs';

// Run once against synthetic inputs. Only the aggregate report can be persisted.
export async function certify(env,createClient,fetcher=fetch){
  const plan=runtimePlan(env);
  if(!plan.ok || !plan.semantic.ready || env.MARY_SEMANTIC_SMOKE!=='true'){
    return {status:'blocked',persisted:false};
  }
  const db=createClient(env.SUPABASE_URL,env.MARY_WORKER_SUPABASE_KEY,{
    auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false}
  });
  const report=await probe(env,true,fetcher);
  if(report.total!==6)return {status:'blocked',persisted:false};
  const saved=await db.rpc('mary_cognitive_report',{
    p_suite:'semantic_v3',p_total:report.total,p_passed:report.passed,p_failed:report.failed
  });
  return {...report,persisted:!saved.error && saved.data===true};
}
