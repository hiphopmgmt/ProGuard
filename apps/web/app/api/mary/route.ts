import {staffDialogue} from '../../../lib/mary-staff';
import {reliabilityCommand,reliabilityReply} from '../../../lib/notification-reliability.mjs';
import {notificationCommand,notificationReply} from '../../../lib/notification-engine.mjs';
import {quoteAcceptanceCommand,acceptQuote} from '../../../lib/mary-quote-acceptance.mjs';
import {learningCommand,learningReply} from '../../../lib/mary-learning-query.mjs';
import {closingCommand,closingReply,comparisonReply} from '../../../lib/mary-executive-close.mjs';
import {operationsCommand,runOperationsCommand} from '../../../lib/mary-operational-closure.mjs';
import {createHash} from 'node:crypto';
import {NextResponse} from 'next/server';
import {supabase,configured} from '../../../lib/supabase';
import {risk,uuid,canUse,validateDecision,followupPeriod,localDecision,classifyCore,executeCore,NO_ANSWER,CORE_VERSION} from '../../../lib/mary-core.mjs';
import {customerCommand,customerReply} from '../../../lib/mary-customer.mjs';
import {availabilityCommand,availabilityReply} from '../../../lib/mary-sales.mjs';
import {financialCommand,reportRange,financialReportReply} from '../../../lib/mary-finance.mjs';
import {managementCommand,managementReply} from '../../../lib/mary-management-result.mjs';
import {opsCommand,opsReply} from '../../../lib/ops-alerts.mjs';
import {toolkitRecognizes,runMaryToolkit,planMaryOperationalCommand} from '../../../lib/mary-erp-toolkit';
import {nauticalRecognizes,runMaryNautical} from '../../../lib/mary-nautica';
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
  const message:string=payload.message.trim(),thread:string|undefined=payload.thread;
  const db=await supabase();const {data:auth,error:authError}=await db.auth.getUser();if(authError||!auth.user)return response('Sessão inválida.',401);
  const {data:m,error}=await db.from('memberships').select('role,active').eq('user_id',auth.user.id).eq('active',true).maybeSingle();if(error||!m||!['admin','manager','finance','operator'].includes(m.role))return response('Acesso negado.',403);
  if(m.role!=='operator'){const {data:aal,error:ae}=await db.auth.mfa.getAuthenticatorAssuranceLevel();if(ae||aal?.currentLevel!=='aal2')return response('Validação MFA necessária.',403);}
  const {data:budget,error:budgetError}=await db.rpc('consume_mary_request');
  if(budgetError)return response('Não foi possível validar o limite de consultas.',503);
  if(budget!==true)return response('Limite de consultas atingido. Tente novamente no próximo minuto.',429);
  const sensitive=(text:string)=>risk(text)==='restricted'||/(?:\bBearer\s+\S+|\bsk-[\w-]{12,}|\b(?:password|senha|token|secret|chave privada)\b|\b\d{3}\.?\d{3}\.?\d{3}-?\d{2}\b)/i.test(text);
  // History is display data. Never submit stored messages to the planner or replay a write.
  const remembered=async(reply:string,status=200)=>{
   if(!thread||status<200||status>=300)return response(reply,status);
   const note=/^lembre que /i.test(message);
   const structured=message.includes('|');
   if(!structured&&(sensitive(message)||sensitive(reply)))return response(reply+'\n\nPor privacidade, esta troca não foi salva no histórico.',status);
   const question=structured?'Operação estruturada · parâmetros omitidos':message;
   const answer=structured?'Resposta operacional omitida. Consulte o registro atual no ERP.':reply;
   try{
    const saved=await db.rpc('mary_history',{p_action:'append',p_thread:thread,p_question:question,p_answer:answer});
    if(!saved.error&&saved.data===true)return NextResponse.json({reply,version:CORE_VERSION,saved:true},{status,headers:{'Cache-Control':'no-store'}});
   }catch{}
   return response(note?'Não consegui salvar a anotação.':reply+'\n\nHistórico não salvo. Confira o ERP antes de repetir uma ação.',note?503:status);
  };
  if(/^lembre que /i.test(message)){
   if(sensitive(message))return response('Não salvei a anotação. Remova credenciais ou dados sensíveis.',400);
   if(!thread||message.includes('|')||message.length>511)return response('Use “Lembre que” e uma anotação de até 500 caracteres, sem barras verticais.',400);
   return remembered('Anotação salva nesta conversa. Pergunte “O que você lembra?” para consultar.');
  }
  const recall=/^(?:o que voc[eê] lembra|minhas anota[çc][õo]es)(?: sobre (.{1,100}?))?\??$/i.exec(message);
  if(recall&&thread){
   if(recall[1]&&sensitive(recall[1]))return response('Use um assunto sem dados sensíveis.',400);
   const notes=await db.rpc('mary_history',{p_action:'notes',p_thread:thread,p_question:recall[1]??null});
   if(notes.error||!Array.isArray(notes.data))return response('Não consegui consultar as anotações.',503);
   return remembered(notes.data.length?'Anotações mais recentes desta conversa (até 20):\n'+notes.data.map((v:string)=>'• '+v).join('\n'):'Nenhuma anotação encontrada nesta conversa.');
  }
  const staff=await staffDialogue(message,db,auth.user.id,m.role,thread);
  if(staff)return remembered(staff.reply,staff.status);
  const quoteAcceptance=quoteAcceptanceCommand(message);
  if(quoteAcceptance){
   if(thread){const clear=await db.rpc('remember_mary_context',{p_thread:thread,p_intent:'none',p_period:'today'});if(clear.error||clear.data!==true)return remembered('Não foi possível validar o contexto.',503);}
   const result=await acceptQuote(quoteAcceptance,m.role,async(name,args)=>{const r=await db.rpc(name,args);if(r.error)throw Error('Acceptance not confirmed');return r.data;});
   return remembered(result.reply,result.status);
  }
  const operational=operationsCommand(message);
  if(operational){
   if(thread){const clear=await db.rpc('remember_mary_context',{p_thread:thread,p_intent:'none',p_period:'today'});if(clear.error||clear.data!==true)return remembered('Não foi possível validar o contexto.',503);}
   const result=await runOperationsCommand(operational,m.role,auth.user.id,{
    maintenance:async()=>{const r=await db.from('maintenance_orders').select('id,title,status,priority,planned_end').in('status',['planned','in_progress']).order('planned_end').limit(101);if(r.error)throw Error('Maintenance query failed');return r.data;},
    asset:async id=>{const r=await db.from('company_assets').select('id,department_id,category,status').eq('id',id).maybeSingle();if(r.error)throw Error('Asset query failed');return r.data;},
    workOrder:async args=>{const r=await db.rpc('create_work_order',args);if(r.error)throw Error('Work order not confirmed');return r.data;},
    garageService:async id=>{const r=await db.rpc('list_staff_services');if(r.error||!Array.isArray(r.data))throw Error('Catalog query failed');return r.data.find((x:{id:string;kind:string})=>x.id===id&&x.kind==='garagem')??null;},
    garageCandidates:async(id,start,end)=>{const r=await db.rpc('find_exclusive_resources',{p_service:id,p_start:start,p_end:end});if(r.error)throw Error('Garage query failed');return r.data;},
    document:async id=>{const r=await db.from('business_documents').select('id,department_id,title,status,expires_on').eq('id',id).maybeSingle();if(r.error)throw Error('Document query failed');return r.data;},
    documents:async cutoff=>{const r=await db.from('business_documents').select('id,title,status,expires_on').eq('status','approved').lte('expires_on',cutoff).order('expires_on').limit(101);if(r.error)throw Error('Document query failed');return r.data;},
    knowledge:async query=>{const r=await db.rpc('search_mary_knowledge',{p_query:query});if(r.error)throw Error('Knowledge query failed');return r.data;}
   });
   return remembered(result.reply,result.status);
  }
  if(nauticalRecognizes(message)){
   if(thread){const clear=await db.rpc('remember_mary_context',{p_thread:thread,p_intent:'none',p_period:'today'});if(clear.error||clear.data!==true)return remembered('Não foi possível validar o contexto.',503);}
   const result=await runMaryNautical(message,db,auth.user.id,m.role);
   return remembered(result.reply,result.status??200);
  }
  if(toolkitRecognizes(message)){
   if(thread){const cleared=await db.rpc('remember_mary_context',{p_thread:thread,p_intent:'none',p_period:'today'});if(cleared.error||cleared.data!==true)return remembered('Não foi possível validar o contexto.',503);}
   const result=await runMaryToolkit(message,db,auth.user.id,m.role as Parameters<typeof runMaryToolkit>[3]);
   return remembered(result.reply,result.status??200);
  }
  const [command,...fields]=message.split('|').map(value=>value.trim());
  const operation=command.toLocaleLowerCase('pt-BR');
  const operationsHelp=[
   'Lembre que prefiro horários pela manhã · O que você lembra? · O que você lembra sobre horários?',
   'Cadastrar cliente | departamento | nome | telefone ou - | e-mail ou - | referência única',
   'Disponibilidade de Jet ski em AAAA-MM-DD às 09:00 para 1 pessoa (1 hora, Fortaleza). Depois pergunte “E às 10h?”',
   'Solicitar reagendamento | ID reserva | versão | AAAA-MM-DDTHH:MM (Fortaleza) | referência UUID',
   'Criar tarefa | departamento | título | descrição | prazo ISO com fuso ou - | referência única',
   'Ferramentas náuticas — solicitações, etapas e mensagens para revisão',
   'Criar despesa | departamento | valor em reais | vencimento AAAA-MM-DD | descrição | referência única',
   'Criar conta a receber | departamento | valor em reais | vencimento AAAA-MM-DD | descrição | referência única',
   'Criar cotação | ID cliente | ID serviço | ID recurso | início ISO com fuso | fim ISO com fuso | pessoas | referência única — aceite e conversão pelo ERP',
   'Preparar fechamento | departamento | primeiro dia AAAA-MM-DD | último dia incluído AAAA-MM-DD | observação'
  ];
  if(operation==='operações'||operation==='operações da mary')return remembered(operationsHelp.join('\n\n'));
  const day=(v:string)=>/^\d{4}-\d{2}-\d{2}$/.test(v)&&Number.isFinite(Date.parse(v))&&new Date(v).toISOString().slice(0,10)===v;
  const financeOps=['criar despesa','criar conta a receber','preparar fechamento'];
  if(financeOps.includes(operation)){
   if(!['admin','finance'].includes(m.role))return remembered('Seu perfil não possui acesso financeiro.',403);
   const closing=operation==='preparar fechamento';
   if(fields.length!==(closing?4:5)||fields.some(v=>!v))return remembered(operationsHelp[closing?3:operation==='criar despesa'?0:1]);
   const {data:departments,error:deptError}=await db.from('departments').select('id,name');
   if(deptError)return remembered('Falha ao consultar departamentos.',503);
   const matches=departments?.filter(d=>d.id===fields[0]||d.name.toLocaleLowerCase('pt-BR')===fields[0].toLocaleLowerCase('pt-BR'));
   if(matches?.length!==1)return remembered('Informe o nome exato ou ID de um departamento acessível.');
   const dept=matches[0].id;
   if(closing){
    if(!day(fields[1])||!day(fields[2])||fields[2]<fields[1])return remembered('Confira as datas do período.');
    const until=new Date(Date.parse(fields[2])+86400000).toISOString().slice(0,10);
    const args={p_dept:dept,p_from:fields[1],p_to:until,p_note:fields[3]};
    const hash=createHash('sha256').update(JSON.stringify([auth.user.id,'finance_close',args])).digest('hex');
    const key=hash.slice(0,8)+'-'+hash.slice(8,12)+'-4'+hash.slice(13,16)+'-8'+hash.slice(17,20)+'-'+hash.slice(20,32);
    const result=await db.rpc('mary_request_action',{p_operation:'finance_close',p_args:args,p_key:key});
    return result.error||!result.data?remembered('Não foi possível solicitar autorização para o fechamento.',409):remembered('Solicitação registrada para aprovação do Super Admin. Nenhum fechamento executado. ID '+result.data+' · /erp/autorizacoes-mary');
   }
   const amount=fields[1].replace(/^R\$\s*/,'');
   if(!/^(?:\d+|\d{1,3}(?:\.\d{3})+)(?:,\d{1,2})?$/.test(amount)||!day(fields[2])||fields[3].length>500||fields[4].length>100)return remembered('Confira valor em reais, vencimento, descrição e referência.');
   const cents=Math.round(Number(amount.replace(/\./g,'').replace(',','.'))*100);
   if(!Number.isSafeInteger(cents)||cents<1||cents>1e12)return remembered('Valor fora do intervalo permitido.');
   const draft={department_id:dept,direction:operation==='criar despesa'?'payable':'receivable',amount_minor:cents,due_date:fields[2],description:fields[3],mary_request_key:fields[4]};
   const hash=createHash('sha256').update(JSON.stringify([auth.user.id,operation,fields[4]])).digest('hex');
   const key=hash.slice(0,8)+'-'+hash.slice(8,12)+'-4'+hash.slice(13,16)+'-8'+hash.slice(17,20)+'-'+hash.slice(20,32);
   const result=await db.rpc('mary_request_action',{p_operation:'finance_draft',p_args:draft,p_key:key});
   return result.error||!result.data?remembered('Não foi possível solicitar autorização; confira a referência, os dados e as permissões.',409):remembered('Solicitação registrada. Nenhum lançamento financeiro executado. Super Admin deve aprovar em /erp/autorizacoes-mary. ID '+result.data);
  }
  if(operation==='criar pré-reserva'){
   if(!['admin','manager','operator'].includes(m.role))return remembered('Seu perfil não possui acesso às reservas.',403);
   return remembered('Para preservar quantidade de pessoas, política comercial e aceite, utilize Criar cotação no fluxo comercial. A pré-reserva será criada após aceite registrado e nova validação da disponibilidade. Nenhum bloqueio foi criado. Consulte /erp/reservas/comercial.',409);
  }
  // Only authorized typed tools are executable; natural language never selects sensitive operations.
  if(!message.includes('|')){
   try{
    const natural=await planMaryOperationalCommand(message,m.role as Parameters<typeof runMaryToolkit>[3],auth.user.id,thread,async()=>{const limit=Number(process.env.MARY_MODEL_DAILY_LIMIT||50);if(!Number.isSafeInteger(limit)||limit<1||limit>100)return false;const r=await db.rpc('reserve_mary_model_call',{p_limit:limit});return !r.error&&r.data===true;});
    if(natural&&toolkitRecognizes(natural)){
     if(thread){const clear=await db.rpc('remember_mary_context',{p_thread:thread,p_intent:'none',p_period:'today'});if(clear.error||clear.data!==true)return remembered('Não foi possível validar o contexto.',503);}
     const result=await runMaryToolkit(natural,db,auth.user.id,m.role as Parameters<typeof runMaryToolkit>[3]);
     return remembered(result.reply,result.status??200);
    }
   }catch{/* Fail closed to established local query paths. */}
  }
  let context:CoreDecision|null=null;
  if(thread&&followupPeriod(message)){const recent=await db.rpc('read_mary_context',{p_thread:thread});
  const {data,error}=recent.error||recent.data?recent:await db.rpc('mary_history',{p_action:'context',p_thread:thread});if(error)return remembered('Não foi possível recuperar o contexto. Informe a consulta completa.',503);if(data){try{context=validateDecision(data,m.role)}catch{context=null}}}
  // Clear previous context on every new attempt so failed or unrelated requests cannot silently reuse it.
  if(thread){const cleared=await db.rpc('remember_mary_context',{p_thread:thread,p_intent:'none',p_period:'today'});if(cleared.error||cleared.data!==true)return remembered('Não foi possível validar o contexto.',503);}
  const customer=customerCommand(message);
  if(customer){if(!['admin','manager','operator'].includes(m.role))return remembered('Seu perfil não possui acesso ao CRM.',403);const r=await db.rpc('mary_customer_360',{p_customer:customer});if(r.error||!r.data)return remembered('Perfil indisponível ou fora do seu escopo.',403);return remembered(customerReply(r.data));}
  if(/^perfil do cliente\b/i.test(message))return remembered('Informe o identificador exato disponível no Customer 360° do CRM.',400);
  const sales=availabilityCommand(message);
  if(sales){if(!['admin','manager','operator'].includes(m.role))return remembered('Seu perfil não possui acesso comercial.',403);const r=await db.rpc('mary_sales_availability',sales);if(r.error||!r.data)return remembered('Consulta indisponível ou fora do seu escopo.',403);return remembered(availabilityReply(r.data));}
  if(/^disponibilidade\b/i.test(message))return remembered('Para consultar disponibilidade, selecione serviço, início, fim e quantidade de pessoas em Reservas > Comercial. Copie o comando de consulta gerado. Não posso prometer disponibilidade sem consultar o ERP.');
  const closing=closingCommand(message);
  if(closing){
   if(!['admin','finance'].includes(m.role))return remembered('Seu perfil não possui acesso aos fechamentos financeiros.',403);
   const r=await db.rpc('finance_closes_read',{p_dept:closing.department});if(r.error)return remembered('Fechamentos indisponíveis ou fora do seu escopo.',403);
   return remembered(closingReply(r.data,closing.focus,closing.department));
  }
  const management=managementCommand(message);
  if(management){if(!['admin','finance'].includes(m.role))return remembered('Seu perfil não possui acesso aos demonstrativos gerenciais.',403);const range=reportRange(management.period);const r=await db.rpc('staff_finance_classifications',{p_dept:null,p_from:range.from,p_to:range.to});if(r.error||!r.data)return remembered('Demonstrativo indisponível.',503);return remembered(managementReply(r.data));}
  const financeReport=financialCommand(message);
  if(financeReport){if(!['admin','finance'].includes(m.role))return remembered('Seu perfil não possui acesso aos relatórios financeiros.',403);if(financeReport.unsupported)return remembered('Contas em aberto e vencidas representam a posição atual. Para períodos anteriores, consulte as liquidações verificadas.');const range=reportRange(financeReport.period);const r=await db.rpc('finance_report',{p_dept:null,p_from:range.from,p_to:range.to});if(r.error||!r.data)return remembered('Relatório indisponível ou fora do seu escopo.',503);return remembered(financeReport.focus==='comparativo financeiro'?comparisonReply(r.data):financialReportReply(r.data,financeReport.focus));}
  const learning=learningCommand(message);
  if(learning){
   if(!['admin','manager','operator'].includes(m.role))return remembered('Seu perfil não possui acesso ao relatório de aprendizado.',403);
   if(!learning.valid)return remembered('Informe um período de 1 a 30 dias.',400);
   const r=await db.rpc('mary_learning_report',{p_days:learning.days});if(r.error)return remembered('Relatório indisponível.',503);
   return remembered(learningReply(r.data,learning.days));
  }
  const reliability=reliabilityCommand(message);
  if(reliability){
   if(!reliability.valid)return remembered('Informe um período de 1 a 30 dias.',400);
   const r=await db.rpc('mary_notification_reliability',{p_days:reliability.days});
   if(r.error)return remembered('Relatório de notificações indisponível no seu escopo.',503);
   return remembered(reliabilityReply(r.data,reliability.days));
  }
  if(notificationCommand(message)){
   const r=await db.rpc('mary_proactive_read');if(r.error)return remembered('Notificações indisponíveis no seu escopo.',503);
   return remembered(notificationReply(r.data));
  }
  if(opsCommand(message)){const r=await db.rpc('staff_ops_alerts');if(r.error||!r.data)return remembered('Monitoramento indisponível.',503);return remembered(opsReply(r.data));}
  let plan=localDecision(message,context);
  if(!plan && message.length<=200){
   const {data:articles,error:knowledgeError}=await db.rpc('search_mary_knowledge',{p_query:message});
   if(knowledgeError)return remembered('A base de conhecimento está indisponível no momento.',503);
   const article=Array.isArray(articles)?articles[0]:undefined;
   if(typeof article?.answer==='string' && typeof article?.source_reference==='string'){
    const guidance=/^quero\s+uma\s+lancha\s+para\s+\d+\s+pessoas[?.! ]*$/i.test(message)
     ? '\n\nQual é a data desejada? A disponibilidade precisa ser consultada no ERP.'
     : '';
    return remembered(article.answer+guidance+'\n\nFonte: '+article.source_reference);
   }
  }
  if(!plan){
   try{plan=await classifyCore(message,m.role,{enabled:process.env.MARY_AI_CLASSIFIER_ENABLED==='true',privacyApproved:process.env.MARY_AI_PRIVACY_APPROVED==='true',key:process.env.MARY_OPENAI_API_KEY,model:process.env.MARY_OPENAI_MODEL,dailyLimit:Number(process.env.MARY_MODEL_DAILY_LIMIT||50)},async limit=>{const {data,error}=await db.rpc('reserve_mary_model_call',{p_limit:limit});return !error&&data===true;});}catch{return remembered('Não consegui interpretar esta consulta. Informe a operação e o período desejado.',503);}
  }
  if(!plan)return remembered(NO_ANSWER);
  if(!canUse(m.role,plan.intent))return remembered('Seu perfil não possui acesso a esta consulta.',403);
  const output=await executeCore(plan,m.role,message,async(name,args)=>{const {data,error}=await db.rpc(name,args);if(error||!Array.isArray(data))throw Error('ERP query failed');return data;});
  if(thread&&output.remember){const saved=await db.rpc('remember_mary_context',{p_thread:thread,p_intent:plan.intent,p_period:plan.period});if(saved.error||saved.data!==true)return remembered(output.reply+'\n\nContexto não salvo. Informe a consulta completa na próxima mensagem.');}
  return remembered(output.reply);
 }catch{return response('Não foi possível confirmar a consulta ou operação. Confira o ERP antes de repetir qualquer alteração.',503);}
}
