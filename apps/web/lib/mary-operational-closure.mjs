// Scoped ERP operations: use existing RLS and domain RPCs; never fabricate
// availability, inspection outcomes, approved documents, or knowledge answers.
import {createHash} from 'node:crypto';
import {parseLocal} from './mary-sales.mjs';
import {validDate} from './mary-media-policy.mjs';
const norm=s=>s.normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase().replace(/[?.!]+$/,'').trim();
const uuid=v=>typeof v==='string'&&/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(v);
const clean=(v,min,max)=>typeof v==='string'&&v.trim().length>=min&&v.trim().length<=max&&!/[\x00-\x1f\x7f]/.test(v);
const date=v=>typeof v==='string'&&validDate(v);
const safe=(v,max=160)=>clean(v,1,max)?v.trim():'Não identificado';
const day=now=>new Intl.DateTimeFormat('sv-SE',{timeZone:'America/Fortaleza',year:'numeric',month:'2-digit',day:'2-digit'}).format(now);
const add=(d,n)=>new Date(Date.parse(d+'T00:00:00Z')+n*86400000).toISOString().slice(0,10);
const local=v=>new Date(v).toLocaleString('pt-BR',{timeZone:'America/Fortaleza'});
const ok=reply=>({reply,status:200});const fail=(reply,status=400)=>({reply,status});
const aliases={'manutencoes pendentes':'maintenance','zeladoria nautica':'care','vagas nauticas':'garage','checklist de descida':'checklist','checklist de subida':'checklist_return','registrar avaria nautica':'incident','documentos a vencer':'documents','pesquisar conhecimento':'knowledge','ferramentas operacionais':'help','registrar checklist nautico':'inspection','solicitar renovacao documental':'renewal'};
const staff=['admin','manager','operator'];
export const commandsHelp=[
 'Manutenções pendentes — ordens abertas e em andamento',
 'Zeladoria náutica | ID patrimônio | lavagem/limpeza/flush/bateria/capa/inspeção | descrição | referência única',
 'Vagas náuticas | ID serviço garagem | início AAAA-MM-DDTHH:mm | fim AAAA-MM-DDTHH:mm',
 'Checklist de descida / Checklist de subida — roteiro para revisão',
 'Registrar avaria náutica | ID patrimônio | low/normal/high/critical | descrição observada | referência única',
 'Documentos a vencer | dias (0–90) — inclui documentos vencidos',
 'Registrar checklist náutico | ID patrimônio | descida/subida | seis resultados ok/falha/nao_aplicavel separados por vírgula | evidência observada | referência única',
 'Solicitar renovação documental | ID documento | descrição | referência única',
 'Pesquisar conhecimento | pergunta'
].join('\n');
export function operationsCommand(message){
 if(typeof message!=='string'||message.length>2000)return null;
 const [head,...fields]=message.split('|').map(x=>x.trim());const name=norm(head.replace(/^\/?mary[,: ]+/i,''));
 return Object.hasOwn(aliases,name)?{intent:aliases[name],fields}:null;
}
export function maintenanceSummary(rows,now=new Date()){
 if(!Array.isArray(rows)||rows.length>101)throw Error('Invalid maintenance rows');
 const lines=rows.slice(0,100).map(r=>{
  if(!uuid(r.id)||!clean(r.title,2,160)||!['planned','in_progress'].includes(r.status)||!['low','normal','high','critical'].includes(r.priority)||!Number.isFinite(Date.parse(r.planned_end)))throw Error('Invalid maintenance row');
  return (Date.parse(r.planned_end)<now.valueOf()?'🔴 Atrasada':r.priority==='critical'?'🔴 Crítica':'🟡 Pendente')+' · '+r.title+' · '+local(r.planned_end)+' · '+(r.status==='planned'?'Programada':'Em andamento');
 });
 return ['Manutenções pendentes no seu escopo',lines.length?lines.slice(0,20).join('\n'):'Nenhuma ordem pendente retornada.',rows.length>20?'Exibindo até 20 ordens. Consulte a lista completa no ERP.':'','Fonte: ERP. Não representa uma liberação operacional.'].filter(Boolean).join('\n\n');
}
export function documentSummary(rows,today,days){
 if(!date(today)||!Number.isInteger(days)||days<0||days>90||!Array.isArray(rows)||rows.length>101)throw Error('Invalid expiry query');
 const cutoff=add(today,days);
 const filtered=rows.map(r=>{if(!uuid(r.id)||!clean(r.title,2,160)||!date(r.expires_on)||r.status!=='approved'||r.expires_on>cutoff)throw Error('Invalid document row');return r;});
 const lines=filtered.slice(0,20).map(r=>{const delta=Math.round((Date.parse(r.expires_on)-Date.parse(today))/86400000);return (delta<0?'🔴 Vencido há '+(-delta)+' dias':delta===0?'🔴 Vence hoje':'🟡 Vence em '+delta+' dias')+' · '+r.title+' · '+r.expires_on;});
 return ['Documentos aprovados · vencidos e a vencer em '+days+' dias',lines.length?lines.join('\n'):'Nenhum documento com vencimento registrado no intervalo e no seu escopo.',filtered.length>20?'Exibindo até 20 documentos. Consulte a central documental.':'','Documentos sem data registrada não entram na consulta. A ausência de alerta não comprova regularidade.'].filter(Boolean).join('\n\n');
}
const careKinds={lavagem:'Lavagem',limpeza:'Limpeza',flush:'Flush',bateria:'Bateria',capa:'Capa',inspecao:'Inspeção'};
function requestKey(actor,intent,ref){
 if(!uuid(actor)||!clean(ref,1,100))throw Error('Invalid reference');
 const hash=createHash('sha256').update(JSON.stringify([actor,'mary-nautical-work',intent,ref])).digest('hex');
 return hash.slice(0,8)+'-'+hash.slice(8,12)+'-4'+hash.slice(13,16)+'-8'+hash.slice(17,20)+'-'+hash.slice(20,32);
}
export function workOrderArgs(cmd,asset,actor){
 if(!uuid(actor)||!asset||!uuid(asset.id)||!uuid(asset.department_id)||asset.category!=='vessel'||asset.status==='retired')throw Error('Vessel asset unavailable');
 const [id,kind,note,ref]=cmd.fields;
 if(cmd.fields.length!==4||id!==asset.id||!clean(note,3,1000)||!clean(ref,1,100))throw Error('Invalid work request');
 const care=cmd.intent==='care';if(!care&&cmd.intent!=='incident')throw Error('Invalid intent');
 if(care?!Object.hasOwn(careKinds,norm(kind)):!['low','normal','high','critical'].includes(kind))throw Error('Invalid type');
 const key=requestKey(actor,cmd.intent,ref);
 return {p_dept:asset.department_id,p_customer:null,p_asset:asset.id,p_title:care?'Zeladoria náutica · '+careKinds[norm(kind)]:'Avaria náutica · revisão',p_description:(care?'Serviço solicitado: ':'Ocorrência relatada, não verificada: ')+note+' | Ref.: '+ref,p_priority:care?'normal':kind,p_due:null,p_key:key};
}
const checklist={
 checklist:['Conferir identificação e autorização da embarcação','Verificar condição do casco e do reboque','Conferir combustível e condição aparente do motor','Conferir equipamentos de segurança e documentos aplicáveis','Confirmar condições ambientais e equipe autorizada','Registrar evidência e resultado real no ERP'],
 checklist_return:['Confirmar identificação e retorno da embarcação','Inspecionar avarias visíveis e registrar evidências','Registrar combustível e horímetro observados','Conferir chaves, equipamentos e pertences','Registrar pendências de limpeza ou manutenção','Confirmar local de guarda com a equipe']
};
export function inspectionArgs(cmd,asset,actor){
 const [id,stage,raw,note,ref]=cmd.fields;
 if(cmd.fields.length!==5||!asset||id!==asset.id||!uuid(id)||!uuid(asset.department_id)||asset.category!=='vessel'||asset.status==='retired'||!clean(note,3,1000))throw Error('Invalid inspection');
 const kind=norm(stage)==='descida'?'checklist':norm(stage)==='subida'?'checklist_return':null;
 if(!kind)throw Error('Invalid checklist stage');
 const results=raw.split(',').map(x=>x.trim());
 if(results.length!==checklist[kind].length||results.some(x=>!['ok','falha','nao_aplicavel'].includes(x)))throw Error('Every checklist item requires an explicit result');
 const priority=results.includes('falha')?'critical':results.includes('nao_aplicavel')?'high':'normal';
 const evidence=checklist[kind].map((item,i)=>(i+1)+'. '+item+' — '+results[i]).join('\n');
 return {p_dept:asset.department_id,p_customer:null,p_asset:id,p_title:'Inspeção náutica relatada · '+(kind==='checklist'?'descida':'subida'),p_description:'Resultados declarados para revisão:\n'+evidence+'\nEvidência: '+note+'\nRef.: '+ref,p_priority:priority,p_due:null,p_key:requestKey(actor,'inspection',ref)};
}
export function renewalArgs(cmd,document,actor){
 const [id,note,ref]=cmd.fields;
 if(cmd.fields.length!==3||!document||document.id!==id||!uuid(id)||!uuid(document.department_id)||document.status!=='approved'||!clean(document.title,2,160)||!date(document.expires_on)||!clean(note,3,1000))throw Error('Invalid document renewal');
 return {p_dept:document.department_id,p_customer:null,p_asset:null,p_title:'Renovação documental · '+document.title.slice(0,130),p_description:'Documento '+id+' · validade registrada '+document.expires_on+'\nSolicitação: '+note+'\nRef.: '+ref,p_priority:'high',p_due:null,p_key:requestKey(actor,'renewal',ref)};
}
export function checklistText(intent){
 if(!Object.hasOwn(checklist,intent))throw Error('Invalid checklist');
 return 'Checklist sugerido · '+(intent==='checklist'?'descida':'subida')+'\n\n'+checklist[intent].map((s,i)=>(i+1)+'. '+s).join('\n')+'\n\nRoteiro para revisão por operador autorizado. Nenhum item marcado como concluído, nenhuma movimentação ou liberação executada. Em caso de risco, interrompa a operação e consulte o responsável.';
}
const synonyms={habilitacao:['habilitacao','motonauta','arrais'],jetski:['jetski','jet ski','moto aquatica'],zeladoria:['zeladoria','lavagem','limpeza'],garagem:['garagem','guarda nautica','guarderia']};
export function knowledgeQueries(query){
 if(!clean(query,3,200))throw Error('Invalid query');
 const n=norm(query);const out=[query];
 // Narrow query expansion; never extrapolate a policy from a keyword.
 for(const [key,words] of Object.entries(synonyms))if(words.some(w=>new RegExp('(^|[^a-z0-9])'+w+'([^a-z0-9]|$)').test(n)))out.push(key==='jetski'?'jet ski':key);
 return [...new Set(out)].slice(0,3);
}
export function knowledgeReply(results,query){
 if(!Array.isArray(results)||results.length>15)throw Error('Invalid knowledge results');
 const entries=new Map();
 for(const r of results){if(!uuid(r.id)||!clean(r.title,2,160)||typeof r.answer!=='string'||!r.answer.trim()||r.answer.length>4000||!clean(r.source_reference,2,500))throw Error('Invalid published result');
  if(entries.has(r.id)&&JSON.stringify(entries.get(r.id))!==JSON.stringify(r))throw Error('Conflicting source version');entries.set(r.id,r);}
 const tokens=norm(knowledgeQueries(query).join(' ')).split(/[^a-z0-9]+/).filter(x=>x.length>=3&&!['qual','quanto','como','sobre','para','quais','gostaria','saber','preciso','queria'].includes(x));
 const score=r=>tokens.reduce((n,t)=>n+(norm(r.title).includes(t)?3:0)+(norm(r.answer).includes(t)?1:0),0);
 const sorted=[...entries.values()].sort((a,b)=>score(b)-score(a)||a.id.localeCompare(b.id));
 if(!sorted.length||score(sorted[0])===0)return 'Não encontrei conteúdo publicado suficientemente relacionado no seu escopo. Solicite revisão da equipe.';
 return 'Referências publicadas · confira a pergunta e a vigência\n\n'+sorted.filter(r=>score(r)>0).slice(0,3).map(r=>r.title+'\n'+r.answer+'\nFonte: '+r.source_reference).join('\n\n')+'\n\nTrechos da base aprovada, não uma nova política. Se divergirem, solicite revisão humana.';
}
export async function runOperationsCommand(cmd,role,actor,repo,now=new Date()){
 if(!cmd||!staff.includes(role)||!uuid(actor))return fail('Seu perfil não possui acesso a esta operação.',403);
 const f=cmd.fields;
 if(!Array.isArray(f))return fail('Comando inválido.');
 switch(cmd.intent){
  case 'help':if(f.length)return fail(commandsHelp);return ok(commandsHelp);
  case 'maintenance':if(f.length)return fail(commandsHelp);return ok(maintenanceSummary(await repo.maintenance(),now));
  case 'care':case 'incident':{
   if(f.length!==4||!uuid(f[0]))return fail(commandsHelp);
   const asset=await repo.asset(f[0]);if(!asset)return fail('Embarcação não localizada no patrimônio acessível.',404);
   let args;try{args=workOrderArgs(cmd,asset,actor);}catch{return fail('Confira embarcação, tipo, evidência e referência única.');}
   const id=await repo.workOrder(args);if(!uuid(id))throw Error('Work order not committed');
   return ok('Ordem de serviço registrada · '+id+'\n\n'+(cmd.intent==='incident'?'Avaria encaminhada para avaliação. Em caso de risco, interrompa a operação e avise o responsável imediatamente. Nenhum bloqueio ou liberação automática foi executado.':'Zeladoria solicitada. A execução ainda precisa ser registrada pela equipe.'));
  }
  case 'inspection':{
   if(f.length!==5||!uuid(f[0]))return fail(commandsHelp);
   const asset=await repo.asset(f[0]);let args;
   try{args=inspectionArgs(cmd,asset,actor);}catch{return fail('Confira patrimônio, seis resultados explícitos, evidência e referência.');}
   const id=await repo.workOrder(args);if(!uuid(id))throw Error('Inspection not committed');
   return ok('Inspeção relatada em ordem de serviço · '+id+'\n\n'+(args.p_priority==='critical'?'🔴 Falha relatada. Interrompa a operação e avise o responsável.':'Aguardando revisão da equipe.')+' Nenhuma liberação ou movimentação foi executada.');
  }
  case 'renewal':{
   if(!['admin','manager'].includes(role))return fail('Seu perfil não possui acesso documental.',403);
   if(f.length!==3||!uuid(f[0]))return fail(commandsHelp);
   const doc=await repo.document(f[0]);let args;
   try{args=renewalArgs(cmd,doc,actor);}catch{return fail('Documento aprovado com validade registrada não localizado ou dados inválidos.',404);}
   const id=await repo.workOrder(args);if(!uuid(id))throw Error('Renewal request not committed');
   return ok('Solicitação de renovação registrada · '+id+'\n\nO documento original e sua validade permanecem inalterados. A renovação exige documento válido e revisão autorizada.');
  }
  case 'garage':{
   if(f.length!==3||!uuid(f[0]))return fail(commandsHelp);
   const start=parseLocal(f[1]),end=parseLocal(f[2]);if(!start||!end||Date.parse(start)<=now.valueOf()||Date.parse(end)<=Date.parse(start)||Date.parse(end)-Date.parse(start)>365*86400000)return fail('Confira o intervalo futuro em horário local.');
   const service=await repo.garageService(f[0]);if(!service||service.kind!=='garagem'||service.id!==f[0])return fail('Serviço de garagem não ativo ou fora do seu escopo.',404);
   const rows=await repo.garageCandidates(f[0],start,end);if(!Array.isArray(rows)||rows.length>500||rows.some(r=>!uuid(r.id)||!clean(r.name,1,160)))throw Error('Invalid garage result');
   return ok('Vagas candidatas · '+safe(service.name)+'\n\n'+(rows.length?rows.slice(0,20).map(r=>r.name+' · '+r.id).join('\n'):'Nenhuma vaga candidata no período.')+'\n\nCapacidade física, dimensões, compatibilidade e ocupação real devem ser verificadas. Nenhuma vaga foi reservada.');
  }
  case 'checklist':case 'checklist_return':if(f.length)return fail(commandsHelp);return ok(checklistText(cmd.intent));
  case 'documents':{
   if(!['admin','manager'].includes(role))return fail('Seu perfil não possui acesso documental.',403);
   const days=f.length===0?30:f.length===1&&/^\d{1,2}$/.test(f[0])?Number(f[0]):-1;if(days<0||days>90)return fail(commandsHelp);
   const today=day(now);return ok(documentSummary(await repo.documents(add(today,days)),today,days));
  }
  case 'knowledge':{
   if(f.length!==1||!clean(f[0],3,200))return fail(commandsHelp);
   const sets=await Promise.all(knowledgeQueries(f[0]).map(q=>repo.knowledge(q)));
   if(sets.some(x=>!Array.isArray(x)||x.length>5))throw Error('Invalid knowledge result');
   return ok(knowledgeReply(sets.flat(),f[0]));
  }
  default:return fail('Comando não suportado.');
 }
}
