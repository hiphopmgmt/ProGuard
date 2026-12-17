import {pathToFileURL} from 'node:url';
import {semanticConfigurationIssues,semanticSmoke} from './mary-semantic.mjs';

// No worker, queue, messaging, persistence or customer data dependencies.
export async function probe(env,live=false,fetcher=fetch){
 const problems=semanticConfigurationIssues(env);
 if(problems.length)return {status:'blocked',problems};
 if(!live)return {status:'configured_only'};
 if(env.MARY_SEMANTIC_SMOKE!=='true')return {status:'blocked',problems:['Synthetic provider test disabled']};
 const report=await semanticSmoke(env,fetcher);
 const passed=report.total===6&&report.passed===6&&report.failed===0;
 return {status:passed?'synthetic_pass':'synthetic_fail',...report};
}

if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href){
 const args=process.argv.slice(2);
 const result=args.length===0||args.length===1&&args[0]==='--live'
  ?await probe(process.env,args[0]==='--live')
  :{status:'blocked',problems:['Expected no arguments or --live']};
 console.log(JSON.stringify(result));
 process.exitCode=['configured_only','synthetic_pass'].includes(result.status)?0:2;
}
