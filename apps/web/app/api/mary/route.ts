import {NextResponse} from 'next/server';
import {supabase,configured} from '../../../lib/supabase';
import {maryReadIntent,bookingReadReply} from '../../../lib/mary-read.mjs';
import {localPlan,permitted,planRange,classifyMary,taskReply,financialReply} from '../../../lib/mary-orchestrator.mjs';
export const dynamic='force-dynamic';
const response=(reply:string,status=200)=>NextResponse.json({reply},{status,headers:{'Cache-Control':'no-store'}});
export async function POST(request:Request){
 try{
  if(!configured())return response('ERP indisponível.',503);
  const origin=request.headers.get('origin');if(origin&&origin!==new URL(request.url).origin)return response('Origem inválida.',403);
  if(Number(request.headers.get('content-length')||0)>10000)return response('Mensagem muito longa.',413);
  const raw=await request.text();if(raw.length>10000)return response('Mensagem muito longa.',413);
  const payload=JSON.parse(raw);if(!payload||typeof payload.message!=='string'||Object.keys(payload).some(k=>k!=='message')||payload.message.length>2000)return response('Mensagem inválida.',400);
  const db=await supabase();const {data:auth,error:authError}=await db.auth.getUser();if(authError||!auth.user)return response('Sessão inválida.',401);
  const {data:m,error}=await db.from('memberships').select('role,active').eq('user_id',auth.user.id).eq('active',true).maybeSingle();if(error||!m||!['admin','manager','finance','operator'].includes(m.role))return response('Acesso negado.',403);
  if(m.role!=='operator'){const {data:aal,error:ae}=await db.auth.mfa.getAuthenticatorAssuranceLevel();if(ae||aal?.currentLevel!=='aal2')return response('Validação MFA necessária.',403);}
  const {data:budget,error:budgetError}=await db.rpc('consume_mary_request');
  if(budgetError)return response('Não foi possível validar o limite de consultas.',503);
  if(budget!==true)return response('Limite de consultas atingido. Tente novamente no próximo minuto.',429);
  // Explicit knowledge retrieval only: no model-created answers, no financial inference.
  const knowledge=/^\s*(?:base de conhecimento|política|politica)\s*:\s*(.{3,200})\s*$/iu.exec(payload.message);
  if(knowledge){
   if(!['admin','manager','operator'].includes(m.role))return response('Seu perfil não possui acesso à base de conhecimento.',403);
   const {data,error}=await db.rpc('search_mary_knowledge',{p_query:knowledge[1]});
   if(error)return response('Não foi possível consultar a base de conhecimento.',503);
   if(!data?.length)return response('Não encontrei uma resposta aprovada no seu escopo. Solicite a revisão de um gestor.');
   return response(data.slice(0,3).map((r:{title:string;answer:string;source_reference:string})=>r.title+'\n'+r.answer+'\nFonte: '+r.source_reference).join('\n\n'));
  }
  const cash=/^\s*(?:movimentações verificadas|movimentacoes verificadas|liquidações verificadas|liquidacoes verificadas)(?:\s+(hoje|ontem|últimos 7 dias|ultimos 7 dias|últimos 30 dias|ultimos 30 dias|últimos 90 dias|ultimos 90 dias))?\s*[?.!]*$/iu.exec(payload.message);
  if(cash){
   if(!['admin','finance'].includes(m.role))return response('Seu perfil não possui acesso financeiro.',403);
   const plan=localPlan('obrigações financeiras '+(cash[1]||'hoje'));if(!plan)return response('Período inválido.',400);
   const q=planRange(plan);const {data,error}=await db.rpc('mary_verified_cash_summary',{p_from:q.from,p_to:q.to});
   if(error)return response('Não foi possível consultar as liquidações.',503);
   let inflow=0n,outflow=0n,count=0;
   for(const r of (data||[]) as {direction:string;currency:string;total_minor:string;movement_count:number|string}[]){
    if(r.currency!=='BRL'||!/^\d+$/.test(r.total_minor)||!Number.isSafeInteger(Number(r.movement_count))||Number(r.movement_count)<0||!['payable','receivable'].includes(r.direction))return response('Dados financeiros inconsistentes.',503);
    if(r.direction==='receivable')inflow+=BigInt(r.total_minor);else outflow+=BigInt(r.total_minor);count+=Number(r.movement_count);
   }
   const money=(v:bigint)=>{const a=v<0n?-v:v;return (v<0n?'-':'')+'R$ '+(a/100n).toLocaleString('pt-BR')+','+(a%100n).toString().padStart(2,'0');};
   return response('Liquidações verificadas · '+q.from+' até '+q.to+' (exclusivo)\n\nRegistros: '+count+'\nEntradas: '+money(inflow)+'\nSaídas: '+money(outflow)+'\nVariação registrada: '+money(inflow-outflow)+'\n\nFonte: ERP. Verificação humana de registros de liquidação; não representa saldo bancário, DRE ou conciliação automática.');
  }
  let plan=localPlan(payload.message);
  const legacy=plan?null:maryReadIntent(payload.message);
  if(!plan&&!legacy){
   try{plan=await classifyMary(payload.message,m.role,{enabled:process.env.MARY_AI_CLASSIFIER_ENABLED==='true',key:process.env.MARY_OPENAI_API_KEY,model:process.env.MARY_OPENAI_MODEL});}catch{return response('Não consegui interpretar esta consulta. Use uma das opções diretas, como reservas hoje ou tarefas amanhã.',503);}
  }
  const q=legacy||(plan&&plan.intent!=='none'?planRange(plan):null);
  if(!q)return response('Posso consultar reservas, tarefas, rascunhos financeiros e obrigações aprovadas, conforme suas permissões. Experimente: reservas hoje, tarefas amanhã ou contas aprovadas próximos 7 dias. Não executo pagamentos ou confirmo reservas.');
  if(!permitted(m.role,q.intent))return response('Seu perfil não possui acesso a esta consulta.',403);
  if(q.intent==='bookings'){
   const {data,error}=await db.rpc('staff_booking_summary',{p_from:q.fromUtc,p_to:q.toUtc});if(error)return response('Não foi possível consultar as reservas.',503);return response(bookingReadReply(data||[],{...q,intent:'bookings'}));
  }
  if(q.intent==='tasks'){
   const {data,error}=await db.rpc('mary_task_summary',{p_from:q.from,p_to:q.to});if(error)return response('Não foi possível consultar as tarefas.',503);return response(taskReply(data||[],q));
  }
  if(q.intent==='obligations'||q.intent==='finance_drafts'){
   const {data,error}=await db.rpc(q.intent==='obligations'?'mary_obligation_summary':'finance_draft_summary',{p_from:q.from,p_to:q.to});if(error)return response('Não foi possível consultar o financeiro.',503);return response(financialReply(data||[],q,q.intent));
  }
  return response('Consulta não suportada.',400);
 }catch{return response('Não foi possível processar a consulta.',400);}
}
