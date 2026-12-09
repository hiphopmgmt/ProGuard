import {NextResponse} from 'next/server';
import {supabase,configured} from '../../../lib/supabase';
import {uuid,canUse,validateDecision,followupPeriod,localDecision,classifyCore,executeCore,NO_ANSWER,CORE_VERSION} from '../../../lib/mary-core.mjs';
import {customerCommand,customerReply} from '../../../lib/mary-customer.mjs';
import {availabilityCommand,availabilityReply} from '../../../lib/mary-sales.mjs';
import {financialCommand,reportRange,financialReportReply} from '../../../lib/mary-finance.mjs';
import {managementCommand,managementReply} from '../../../lib/mary-management-result.mjs';
import {opsCommand,opsReply} from '../../../lib/ops-alerts.mjs';
import type {CoreDecision} from '../../../lib/mary-core.mjs';
export const dynamic='force-dynamic';
const response=(reply:string,status=200)=>NextResponse.json({reply,version:CORE_VERSION},{status,headers:{'Cache-Control':'no-store'}});
export async function POST(request:Request){
 try{
  if(!configured())return response('ERP indisponível.',503);
  const origin=request.headers.get('origin');if(origin&&origin!==new URL(request.url).origin)return response('Origem inválida.',403);
  if(Number(request.headers.get('content-length')||0)>10000)return response('Mensagem muito longa.',413);
  const raw=await request.text();if(raw.length>10000)return response('Mensagem muito longa.',413);
  let payload;try{payload=JSON.parse(raw)}catch{return response('Mensagem inválida.',400);}
  if(!payload||Array.isArray(payload)||typeof payload.message!=='string'||Object.keys(payload).some(k=>!['message','thread'].includes(k))||!payload.message.trim()||payload.message.length>2000||(payload.thread!==undefined&&!uuid(payload.thread)))return response('Mensagem inválida.',400);
  const message=payload.message.trim(),thread:string|undefined=payload.thread;
  const db=await supabase();const {data:auth,error:authError}=await db.auth.getUser();if(authError||!auth.user)return response('Sessão inválida.',401);
  const {data:m,error}=await db.from('memberships').select('role,active').eq('user_id',auth.user.id).eq('active',true).maybeSingle();if(error||!m||!['admin','manager','finance','operator'].includes(m.role))return response('Acesso negado.',403);
  if(m.role!=='operator'){const {data:aal,error:ae}=await db.auth.mfa.getAuthenticatorAssuranceLevel();if(ae||aal?.currentLevel!=='aal2')return response('Validação MFA necessária.',403);}
  const {data:budget,error:budgetError}=await db.rpc('consume_mary_request');
  if(budgetError)return response('Não foi possível validar o limite de consultas.',503);
  if(budget!==true)return response('Limite de consultas atingido. Tente novamente no próximo minuto.',429);
  let context:CoreDecision|null=null;
  if(thread&&followupPeriod(message)){const {data,error}=await db.rpc('read_mary_context',{p_thread:thread});if(error)return response('Não foi possível recuperar o contexto. Informe a consulta completa.',503);if(data){try{context=validateDecision(data,m.role)}catch{context=null}}}
  // Clear previous context on every new attempt so failed or unrelated requests cannot silently reuse it.
  if(thread){const cleared=await db.rpc('remember_mary_context',{p_thread:thread,p_intent:'none',p_period:'today'});if(cleared.error||cleared.data!==true)return response('Não foi possível validar o contexto.',503);}
  const customer=customerCommand(message);
  if(customer){if(!['admin','manager','operator'].includes(m.role))return response('Seu perfil não possui acesso ao CRM.',403);const r=await db.rpc('mary_customer_360',{p_customer:customer});if(r.error||!r.data)return response('Perfil indisponível ou fora do seu escopo.',403);return response(customerReply(r.data));}
  if(/^perfil do cliente\b/i.test(message))return response('Informe o identificador exato disponível no Customer 360° do CRM.',400);
  const sales=availabilityCommand(message);
  if(sales){if(!['admin','manager','operator'].includes(m.role))return response('Seu perfil não possui acesso comercial.',403);const r=await db.rpc('mary_sales_availability',sales);if(r.error||!r.data)return response('Consulta indisponível ou fora do seu escopo.',403);return response(availabilityReply(r.data));}
  if(/^disponibilidade\b/i.test(message))return response('Para consultar disponibilidade, selecione serviço, início, fim e quantidade de pessoas em Reservas > Comercial. Copie o comando de consulta gerado. Não posso prometer disponibilidade sem consultar o ERP.');
  const management=managementCommand(message);
  if(management){if(!['admin','finance'].includes(m.role))return response('Seu perfil não possui acesso aos demonstrativos gerenciais.',403);const range=reportRange(management.period);const r=await db.rpc('staff_finance_classifications',{p_dept:null,p_from:range.from,p_to:range.to});if(r.error||!r.data)return response('Demonstrativo indisponível.',503);return response(managementReply(r.data));}
  const financeReport=financialCommand(message);
  if(financeReport){if(!['admin','finance'].includes(m.role))return response('Seu perfil não possui acesso aos relatórios financeiros.',403);if(financeReport.unsupported)return response('Contas em aberto e vencidas representam a posição atual. Para períodos anteriores, consulte as liquidações verificadas.');const range=reportRange(financeReport.period);const r=await db.rpc('finance_report',{p_dept:null,p_from:range.from,p_to:range.to});if(r.error||!r.data)return response('Relatório indisponível ou fora do seu escopo.',503);return response(financialReportReply(r.data,financeReport.focus));}
  if(opsCommand(message)){const r=await db.rpc('staff_ops_alerts');if(r.error||!r.data)return response('Monitoramento indisponível.',503);return response(opsReply(r.data));}
  let plan=localDecision(message,context);
  if(!plan && message.length<=200){
   const {data:articles,error:knowledgeError}=await db.rpc('search_mary_knowledge',{p_query:message});
   if(knowledgeError)return response('A base de conhecimento está indisponível no momento.',503);
   const article=Array.isArray(articles)?articles[0]:undefined;
   if(typeof article?.answer==='string' && typeof article?.source_reference==='string'){
    const guidance=/^quero\s+uma\s+lancha\s+para\s+\d+\s+pessoas[?.! ]*$/i.test(message)
     ? '\n\nQual é a data desejada? A disponibilidade precisa ser consultada no ERP.'
     : '';
    return response(article.answer+guidance+'\n\nFonte: '+article.source_reference);
   }
  }
  if(!plan){
   try{plan=await classifyCore(message,m.role,{enabled:process.env.MARY_AI_CLASSIFIER_ENABLED==='true',privacyApproved:process.env.MARY_AI_PRIVACY_APPROVED==='true',key:process.env.MARY_OPENAI_API_KEY,model:process.env.MARY_OPENAI_MODEL,dailyLimit:Number(process.env.MARY_MODEL_DAILY_LIMIT||50)},async limit=>{const {data,error}=await db.rpc('reserve_mary_model_call',{p_limit:limit});return !error&&data===true;});}catch{return response('Não consegui interpretar esta consulta. Informe a operação e o período desejado.',503);}
  }
  if(!plan)return response(NO_ANSWER);
  if(!canUse(m.role,plan.intent))return response('Seu perfil não possui acesso a esta consulta.',403);
  const output=await executeCore(plan,m.role,message,async(name,args)=>{const {data,error}=await db.rpc(name,args);if(error||!Array.isArray(data))throw Error('ERP query failed');return data;});
  if(thread&&output.remember){const saved=await db.rpc('remember_mary_context',{p_thread:thread,p_intent:plan.intent,p_period:plan.period});if(saved.error||saved.data!==true)return response(output.reply+'\n\nContexto não salvo. Informe a consulta completa na próxima mensagem.');}
  return response(output.reply);
 }catch{return response('Não foi possível consultar o ERP. Nenhuma operação foi executada.',503);}
}
