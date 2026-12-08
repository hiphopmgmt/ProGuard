import {createClient} from '@supabase/supabase-js';
import {fileURLToPath} from 'node:url';import {resolve} from 'node:path';
import {opsConfig,runOpsTick} from './ops-core.mjs';
export async function runOperations(env=process.env,clientFactory=createClient){
 const config=opsConfig(env,'worker');if(!config)return {status:'disabled'};
 const db=clientFactory(config.url,config.key,{auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false}});
 return runOpsTick(db,'worker');
}
if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url)){try{console.log(JSON.stringify(await runOperations()))}catch{console.error('Internal operations tick failed.');process.exitCode=1;}}
