import {technicalFields,technicalSections} from './nautical-technical-fields';
import {askMary,garageData} from './garage.mjs';
import {createHash} from 'node:crypto';
import type {supabase} from './supabase';
type DB=Awaited<ReturnType<typeof supabase>>;
type Vessel={id:string;name:string;registration:string;department:string;department_id:string;version:number;stage:string;owner_name:string;last_engine_turn:string|null;last_launch:string|null;last_ascent:string|null;fuel_liters:number|null;fuel_percent:number|null;capacity:number|null;occupancy:number|null;trailer:string;planned_departure:string|null;planned_return:string|null;responsible:string|null;destination:string|null;finance_link_count:number;finance_pending:number;finance_overdue:number;finance_remaining_minor:number;technical_profile:Record<string,string|number>;recorded_expired_dates:number;engine_interval_days:number|null;fuel_warning_percent:number|null;engine_due:boolean;fuel_low:boolean;history:{operation:string;created_at:string;source:string}[]};
const normalize=(s:string)=>s.normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase().trim().replace(/[?.!]+$/,'').replace(/\s+/g,' ');
const stages:Record<string,string>={requested:'Solicitações',preparing:'Preparando',ready:'Prontas',navigating:'Navegando',ascent:'Subida',returned:'Retornadas'};
const actions:Record<string,{event?:string;op:string}>={'iniciar descida':{op:'advance',event:'prepare'},'iniciar preparacao':{op:'advance',event:'prepare'},'marcar pronta':{op:'advance',event:'ready'},'marcar navegando':{op:'advance',event:'depart'},'iniciar subida':{op:'advance',event:'ascend'},'marcar retornada':{op:'advance',event:'return'},'registrar giro motor':{op:'engine_turn'}};
const help='Comandos da operação náutica:\n\nInsights náuticos | dias (1 a 90) — documentos, pilotos, manutenção e riscos\nEmbarcações / operação náutica — resumo do Kanban\nEmbarcação | nome ou registro — ficha e histórico\nFicha técnica | nome ou registro | seção ou -\nAtualizar ficha técnica | nome ou registro | campo (chave ou rótulo exato) | valor | referência\nRegistrar embarcação | departamento | ID proprietário CRM | nome | registro | capacidade ou - | referência\nNova solicitação náutica | nome ou registro | saída ISO com fuso ou - | retorno ISO com fuso ou - | ocupação ou - | responsável ou - | destino ou - | referência\nAtualizar embarcação | nome ou registro | campo | valor | referência\nIniciar descida / iniciar preparação / marcar pronta / marcar navegando / iniciar subida / marcar retornada / registrar giro motor | nome ou registro | versão atual | evidência real | CONFIRMO | referência\nEnviar mensagem náutica | nome ou registro | mensagem | referência — encaminha à revisão do Inbox.\n\nCampos: nome, registro, capacidade, gasolina litros, gasolina percentual, reboque (own/proguard/none/unknown), ocupação, responsável, destino, saída prevista, retorno previsto, observações, intervalo giro motor (dias), alerta combustivel (percentual). Use - para limpar dados opcionais. Financeiro e acesso mantêm a autorização administrativa. Consulte /erp/embarcacoes.';
const uuid=(s:string)=>/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(s);
const fmt=(s:string|null)=>s?new Date(s).toLocaleString('pt-BR',{timeZone:'America/Fortaleza'}):'Não registrado';
const key=(actor:string,op:string,ref:string)=>{const h=createHash('sha256').update(JSON.stringify([actor,'nautical',op,ref])).digest('hex');return h.slice(0,8)+'-'+h.slice(8,12)+'-4'+h.slice(13,16)+'-8'+h.slice(17,20)+'-'+h.slice(20,32);};
const refValid=(s:string)=>s.length>=1&&s.length<=100&&!/[\x00-\x1f]/.test(s);
function parseTime(s:string){if(s==='-')return null;if(!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(?::\d{2})?(?:Z|[+-]\d\d:\d\d)$/.test(s)||!Number.isFinite(Date.parse(s)))throw Error('Horário inválido');return new Date(s).toISOString();}
function num(s:string,max:number,integer=true){if(s==='-')return null;if(!/^\d+(?:[.,]\d{1,2})?$/.test(s))throw Error('Número inválido');const n=Number(s.replace(',','.'));if(n>max||integer&&!Number.isInteger(n))throw Error('Número inválido');return n;}
function bounded(s:string,max:number){if(s==='-')return null;if(!s||s.length>max||/[\x00-\x1f]/.test(s))throw Error('Campo inválido');return s;}
const isInsights=(s:string)=>/^(insights nauticos|alertas nauticos|habilitacoes nauticas|documentos nauticos)$/.test(s)||/\b(documentos?|habilitacoes?|carteiras?|pilotos?|marinheiros?|giro motor|manutencao|combustivel|retornos?)\b.*\b(vencid[oa]s?|vencendo|vencer|atrasad[oa]s?|pendentes?|revisao|validade|baix[oa]|alertas?|prazo)\b/.test(s)||/\b(vencid[oa]s?|vencendo|atrasad[oa]s?|pendentes?)\b.*\b(embarcacoes|pilotos|marinheiros|habilitacoes|documentos)\b/.test(s);
const garageQuery=(message:string)=>!message.includes('|') && !isInsights(normalize(message)) && !/^(?:embarcacoes|kanban nautico|operacao nautica|ferramentas nauticas)$/.test(normalize(message)) && /(?:mary[, :]+)?(?:\b(?:mapa da garagem|garagem|vagas?|embarcac\w*|jet ?skis?|giro(?: do)? motor|combustivel|cotistas?|abastec\w*|navegando|descida|resumo da embarcacao)\b)/.test(normalize(message));
const careQuery=(message:string)=>!message.includes('|') && /\b(zeladoria|lavagem|lavagens|cuidados?|polimento|abastecimentos? abertos?)\b/.test(normalize(message));
export function nauticalRecognizes(message:string){
 if(careQuery(message)||garageQuery(message))return true;
 const op=normalize(message.split('|')[0].replace(/^\/?mary[,: ]+/i,''));
 return isInsights(op)||Object.hasOwn(actions,op)||['embarcacoes','operacao nautica','kanban nautico','ferramentas nauticas','ficha tecnica','atualizar ficha tecnica','embarcacao','registrar embarcacao','nova solicitacao nautica','atualizar embarcacao','enviar mensagem nautica'].includes(op)||/^(quais|quantas|liste|mostre|me mostre|como esta|qual o status|status|consultar)\b.*\b(embarcacao|embarcacoes|navegando|giro motor|operacao nautica)\b/.test(op);
}
export async function runMaryNautical(message:string,db:DB,actor:string,role:string):Promise<{reply:string;status?:number}>{
 if(!['admin','manager','operator'].includes(role))return {reply:'Seu perfil não possui acesso à operação náutica.',status:403};
 if(careQuery(message)){
  const board=await db.rpc('nautical_board');
  if(board.error||!Array.isArray(board.data?.vessels))return {reply:'Zeladoria indisponível.',status:503};
  const vessels=(board.data.vessels as Vessel[]).filter(v=>normalize(message).includes(normalize(v.name))||normalize(message).includes(normalize(v.registration)));
  const chosen=vessels.length?vessels:(board.data.vessels as Vessel[]).slice(0,20);
  if(!chosen.length)return {reply:'Nenhuma embarcação neste escopo.\n\nFonte: ERP. https://proguard-erp.vercel.app/erp/garagem'};
  const care=await db.rpc('garage_care_read',{p_vessels:chosen.map(v=>v.id)});
  const jobs=Array.isArray(care.data?.jobs)?care.data.jobs as {vessel_name?:string;title?:string;kind?:string;status?:string}[]:[];
  const open=jobs.filter(job=>['scheduled','assigned','in_progress'].includes(String(job.status)));
  if(care.error)return {reply:'Zeladoria indisponível.',status:503};
  const lines=open.slice(0,20).map(job=>[job.vessel_name,job.title,job.status].filter(Boolean).join(' · '));
  return {reply:(lines.length?lines.join('\n'):'Nenhum cuidado aberto neste escopo.')+'\n\nFonte: ERP. https://proguard-erp.vercel.app/erp/garagem'};
 }
 if(garageQuery(message)){
  const snapshot=await db.rpc('garage_snapshot');
  const map=garageData(snapshot.data,role);
  if(snapshot.error||!map)return {reply:'Mapa da garagem indisponível.',status:503};
  const result=askMary(message,map.slips);
  const lines=map.slips.filter(s=>result.codes.includes(s.code)||(s.vessel_id!=null&&result.codes.includes(s.vessel_id))).map(s=>{
   const who=String(s.owner_name||'').trim().split(/\s+/)[0];
   const stage=s.stage==='navigating'?'Navegando':s.stage==='requested'?'Descida solicitada':s.stage==='preparing'?'Em preparação':s.stage==='ready'?'Pronta':s.stage==='ascent'?'Aguardando subida':s.occupied?'Guardada':'Livre';
   return [s.code,s.name,who,stage].filter(Boolean).join(' · ');
  });
  const navigating=map.slips.filter(s=>s.stage==='navigating').length;
  const requested=map.slips.filter(s=>s.stage==='requested').length;
  return {reply:[result.message,lines.length?lines.join('\n'):'Navegando: '+navigating+' · Descida solicitada: '+requested,'Fonte: ERP. https://proguard-erp.vercel.app/erp/garagem'].join('\n\n')};
 }
 const [head,...fields]=message.replace(/^\/?mary[,: ]+/i,'').split('|').map(s=>s.trim()),op=normalize(head);
 if(op==='ferramentas nauticas')return {reply:help};
 if(isInsights(op)){
  const n=Number(fields[0]||(/(?:proximos|em ate|em) (\d{1,2}) dias/.exec(op)?.[1]??30));
  const days=Number.isInteger(n)&&n>=1&&n<=90?n:30;
  const result=await db.rpc('nautical_insights',{p_days:days});
  if(result.error||!Array.isArray(result.data?.alerts))return {reply:'Insights náuticos indisponíveis.',status:503};
  type A={entity_name:string;category:string;label:string;severity:string;days_left:number|null;detail:string};
  const category=/\b(pilotos?|marinheiros?|habilitacoes?|carteiras?)\b/.test(op)?'pilot':/\b(documentos?)\b/.test(op)?'document':/\b(giro motor|manutencao|revisao)\b/.test(op)?'maintenance':null;
  const selected=(result.data.alerts as A[]).filter(a=>(!category||a.category===category)&&(!/\bvencid[oa]s?\b/.test(op)||a.days_left!==null&&a.days_left<0));
  const counts=result.data.counts??{};
  return {reply:'*Insights Náuticos — próximos '+days+' dias*\n\nEmbarcações com documentos vencidos: '+(counts.vessels_expired??0)+'\nEmbarcações com documentos a vencer: '+(counts.vessels_soon??0)+'\nPilotos com habilitação vencida: '+(counts.pilots_expired??0)+'\nPilotos com habilitação a vencer: '+(counts.pilots_soon??0)+'\n\n'+(selected.length?selected.slice(0,20).map(a=>a.entity_name+' — '+a.label+' · '+(a.days_left===null?a.severity==='critical'?'Crítico':a.severity==='warning'?'Atenção':'Conferir':a.days_left<0?'Vencido há '+(-a.days_left)+' dias':a.days_left===0?'Vence hoje':'Vence em '+a.days_left+' dias')).join('\n'):'Nenhum alerta correspondente no escopo consultado.')+'\n\nDatas registradas não certificam regularidade. Consulte a central: https://proguard-erp.vercel.app/erp/embarcacoes/insights'};
 }

 const b=await db.rpc('nautical_board');if(b.error||!Array.isArray(b.data?.vessels))return {reply:'Operação náutica indisponível.',status:503};
 const board=b.data as {vessels:Vessel[];departments:{id:string;name:string}[];owners:{id:string;department_id:string;name:string}[]};
 const find=(s:string)=>board.vessels.filter(v=>v.id===s||normalize(v.name)===normalize(s)||normalize(v.registration)===normalize(s));
 try{
  if(op==='registrar embarcacao'){
   if(fields.length!==6||!refValid(fields[5]))return {reply:help,status:400};
   const [dep,owner,name,registration,capacity,ref]=fields,departments=board.departments.filter(d=>d.id===dep||normalize(d.name)===normalize(dep));if(departments.length!==1||!uuid(owner)||!board.owners.some(o=>o.id===owner&&(o.department_id===departments[0].id||role==='admin'&&!board.departments.some(d=>d.id===o.department_id))))return {reply:'Departamento ou proprietário não localizado no CRM acessível.',status:409};
   const r=await db.rpc('nautical_action',{p_operation:'register',p_data:{department_id:departments[0].id,owner_id:owner,name:bounded(name,160),registration:bounded(registration,80),capacity:num(capacity,500)},p_key:key(actor,op,ref),p_source:'mary'});
   if(r.error||!r.data?.id)return {reply:'Cadastro não confirmado. Confira registro, proprietário e referência.',status:409};
   return {reply:'Embarcação cadastrada e solicitação aberta: '+r.data.name+' · versão '+r.data.version+'.\nhttps://proguard-erp.vercel.app/erp/embarcacoes'};
  }
  if(op==='ficha tecnica'||op==='atualizar ficha tecnica'){
   if(!fields[0])return {reply:help,status:400};
   const matches=find(fields[0]);if(matches.length!==1)return {reply:'Embarcação não localizada de forma única no seu escopo.',status:409};
   const v=matches[0],profile=v.technical_profile??{};
   if(op==='ficha tecnica'){
    const section=fields[1]&&fields[1]!=='-'?technicalSections.find(s=>normalize(s)===normalize(fields[1])):null;
    if(fields[1]&&fields[1]!=='-'&&!section)return {reply:'Seções disponíveis: '+technicalSections.join(' · '),status:400};
    const data=technicalFields.filter(f=>(!section||f.section===section)&&profile[f.key]!==undefined).map(f=>f.label+' ('+f.key+'): '+String(profile[f.key]));
    return {reply:'Ficha técnica — '+v.name+'\n'+(data.length?data.join('\n'):'Nenhum dado registrado nesta seção.')+'\nValidades / vistorias vencidas registradas: '+v.recorded_expired_dates+'\nSeções: '+technicalSections.join(' · ')+'\nO cadastro não certifica regularidade legal.'};
   }
   if(fields.length!==4||!refValid(fields[3]))return {reply:help,status:400};
   const candidates=technicalFields.filter(f=>normalize(f.key)===normalize(fields[1])||normalize(f.label)===normalize(fields[1]));
   if(candidates.length!==1)return {reply:'Campo ausente ou ambíguo. Use a chave exata da ficha técnica. Ex.: manufacturer, model, motor_1_serial.',status:400};
   const f=candidates[0],val=fields[2]==='-'?null:fields[2];
   const result=await db.rpc('nautical_action',{p_operation:'edit',p_data:{vessel_id:v.id,version:v.version,technical_profile:{[f.key]:val}},p_key:key(actor,op,fields[3]),p_source:'mary'});
   return result.error||!result.data?.id?{reply:'Alteração não confirmada. Confira o valor, a versão e as permissões.',status:409}:{reply:'Ficha técnica atualizada: '+v.name+' · '+f.label+' · versão '+result.data.version};
  }
  if(op==='embarcacao'||Object.hasOwn(actions,op)||['nova solicitacao nautica','atualizar embarcacao','enviar mensagem nautica'].includes(op)){
   if(!fields[0])return {reply:help,status:400};const matches=find(fields[0]);if(matches.length!==1)return {reply:matches.length?'Há mais de uma correspondência. Informe o número de registro.':'Embarcação não localizada no seu escopo.',status:409};
   const v=matches[0];if(op==='embarcacao')return {reply:'*'+v.name+'* · '+v.registration+'\n'+v.department+' · '+stages[v.stage]+'\nProprietário: '+v.owner_name+'\nGiro Motor: '+fmt(v.last_engine_turn)+'\nÚltima descida: '+fmt(v.last_launch)+'\nÚltima subida: '+fmt(v.last_ascent)+'\nGasolina: '+(v.fuel_liters??'—')+' L · '+(v.fuel_percent??'—')+'%\nOcupação: '+(v.occupancy??'—')+' / '+(v.capacity??'—')+'\nReboque: '+v.trailer+'\nSaída prevista: '+fmt(v.planned_departure)+'\nRetorno previsto: '+fmt(v.planned_return)+'\nResponsável: '+(v.responsible||'—')+'\nDestino: '+(v.destination||'—')+'\nFinanceiro: '+(v.finance_link_count?v.finance_remaining_minor==null?'Valor restrito':(v.finance_remaining_minor/100).toLocaleString('pt-BR',{style:'currency',currency:'BRL'})+' em aberto · '+v.finance_pending+' pendência(s), '+v.finance_overdue+' vencida(s)':'Não vinculado')+'\nInsights: '+(v.engine_due?'Giro Motor pendente. ':'')+(v.fuel_low?'Combustível baixo. ':'')+(!v.engine_due&&!v.fuel_low?'Nenhum alerta configurado disparado.':'')+'\nVersão: '+v.version+'\nÚltimas atividades: '+v.history.slice(0,5).map(h=>h.operation+' ('+fmt(h.created_at)+')').join(', ')+'\nFonte: ERP.'};
   if(op==='enviar mensagem nautica'){
    if(fields.length!==3||!refValid(fields[2])||fields[1].length>1000)return {reply:help,status:400};
    const r=await db.rpc('nautical_message',{p_vessel:v.id,p_body:fields[1],p_key:key(actor,op,fields[2])});return r.error||!r.data?{reply:'Contato verificado ou janela de atendimento indisponível.',status:409}:{reply:'Mensagem registrada para revisão no Inbox. Ainda não foi entregue. ID '+r.data};
   }
   let pOperation:string,pData:Record<string,unknown>={vessel_id:v.id,version:v.version},reference:string;
   if(Object.hasOwn(actions,op)){
    if(fields.length!==5||!refValid(fields[4])||normalize(fields[3])!=='confirmo'||fields[2].length<3||fields[2].length>500||!/^\d+$/.test(fields[1]))return {reply:'Confirme o evento físico ocorrido. Formato: '+head+' | nome ou registro | versão atual | evidência real | CONFIRMO | referência. Versão atual: '+v.version,status:400};
    pOperation=actions[op].op;pData.version=Number(fields[1]);pData.confirmed=true;pData.evidence=fields[2];if(actions[op].event)pData.event=actions[op].event;reference=fields[4];
   }else if(op==='nova solicitacao nautica'){
    if(fields.length!==7||!refValid(fields[6]))return {reply:help,status:400};pOperation='request';Object.assign(pData,{planned_departure:parseTime(fields[1]),planned_return:parseTime(fields[2]),occupancy:num(fields[3],500),responsible:bounded(fields[4],160),destination:bounded(fields[5],240)});reference=fields[6];
   }else{
    if(fields.length!==4||!refValid(fields[3]))return {reply:help,status:400};
    const fieldMap:Record<string,string>={nome:'name',registro:'registration',capacidade:'capacity','gasolina litros':'fuel_liters','gasolina percentual':'fuel_percent',reboque:'trailer',ocupacao:'occupancy',responsavel:'responsible',destino:'destination','saida prevista':'planned_departure','retorno previsto':'planned_return',observacoes:'notes','intervalo giro motor':'engine_interval_days','alerta combustivel':'fuel_warning_percent'};
    const field=fieldMap[normalize(fields[1])];if(!field)return {reply:'Campo não permitido. '+help,status:400};
    const s=fields[2];pOperation='edit';pData[field]=field==='fuel_liters'?num(s,100000,false):['fuel_percent','fuel_warning_percent'].includes(field)?num(s,100):field==='engine_interval_days'?num(s,365):['capacity','occupancy'].includes(field)?num(s,500):['planned_departure','planned_return'].includes(field)?parseTime(s):bounded(s,field==='notes'?2000:field==='destination'?240:160);reference=fields[3];
   }
   const r=await db.rpc('nautical_action',{p_operation:pOperation,p_data:pData,p_key:key(actor,op,reference),p_source:'mary'});
   if(r.error||!r.data?.id)return {reply:'Operação não confirmada. Confira versão, etapa, capacidade e permissões. Nenhuma mudança será presumida.',status:409};
   return {reply:'Operação registrada no ERP: '+v.name+(r.data.stage?' · '+stages[r.data.stage]:'')+' · versão '+r.data.version+'.\nhttps://proguard-erp.vercel.app/erp/embarcacoes'};
  }
  const filtered=op.includes('navegando')?board.vessels.filter(v=>v.stage==='navigating'):board.vessels;
  const count=Object.keys(stages).map(k=>stages[k]+': '+board.vessels.filter(v=>v.stage===k).length).join('\n');
  return {reply:'Operação náutica — dados do ERP\n\n'+count+'\n\n'+(filtered.length?filtered.slice(0,30).map(v=>v.name+' · '+v.registration+' · '+stages[v.stage]).join('\n'):'Nenhuma embarcação neste escopo.')+'\n\nConsulte uma ficha: embarcação | nome ou registro. Digite ferramentas náuticas para operar.'};
 }catch{return {reply:'Confira o formato e os valores informados. Nenhuma alteração foi confirmada.\n\n'+help,status:400};}
}
