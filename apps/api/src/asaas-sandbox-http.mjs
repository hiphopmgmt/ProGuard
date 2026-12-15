import {timingSafeEqual,createHash} from 'node:crypto';
import {acceptSandboxWebhook} from './asaas-sandbox-coordinator.mjs';
const MAX=262144;
const hash=s=>createHash('sha256').update(s).digest();
const response=status=>new Response(null,{status,headers:{'Cache-Control':'no-store'}});
// Injectable Fetch HTTP handler for a separately provisioned sandbox listener.
// No production routes, credentials, customer records or grants are added.
export function sandboxWebhookHandler(config,store){
 return async request=>{
  if(!config||config.mode!=='sandbox')return response(503);
  if(request.method!=='POST')return new Response(null,{status:405,headers:{Allow:'POST','Cache-Control':'no-store'}});
  if(new URL(request.url).pathname!=='/webhooks/asaas/sandbox')return response(404);
  const token=request.headers.get('asaas-access-token');
  if(typeof token!=='string'||token.length>255||typeof config.webhookToken!=='string'||!timingSafeEqual(hash(token),hash(config.webhookToken)))return response(403);
  if(!/^application\/json(?:\s*;\s*charset=utf-8)?$/i.test(request.headers.get('content-type')||''))return response(415);
  const encoding=request.headers.get('content-encoding');if(encoding&&encoding!=='identity')return response(415);
  const len=request.headers.get('content-length');if(len!==null&&(!/^\d+$/.test(len)||Number(len)>MAX))return response(413);
  if(!request.body)return response(400);
  const reader=request.body.getReader();let size=0;const chunks=[];
  try{
   while(true){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>MAX){await reader.cancel();return response(413);}chunks.push(Buffer.from(value));}
  }catch{return response(400);}finally{reader.releaseLock();}
  if(len!==null&&Number(len)!==size)return response(400);
  try{const result=await acceptSandboxWebhook(Buffer.concat(chunks,size),token,config,store);return response(result.statusCode);}catch{return response(503);}
 };
}
