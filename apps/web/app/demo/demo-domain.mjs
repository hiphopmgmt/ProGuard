import {startReminders,dueReminder,nextReminder} from '../../lib/mary-reminders.mjs';
import {slotQuery} from '../../lib/mary-dialogue.mjs';
// Isolated demonstration domain. Never import from production routes or connect to a provider.
export const vessels=[{id:'v1',name:'Valentina',capacity:12,price:170000},{id:'v2',name:'Viva a Vida',capacity:11,price:240000},{id:'v3',name:'Pérola do Bonfim',capacity:19,price:400000},{id:'v4',name:'Jean Mermoz',capacity:75,price:400000}];
export const money=n=>new Intl.NumberFormat('pt-BR',{style:'currency',currency:'BRL'}).format(n/100);
export function initialDemo(){return {clients:[{id:'c1',name:'Cliente Demo 01',contact:'Contato fictício'},{id:'c2',name:'Cliente Demo 02',contact:'Contato fictício'},{id:'lucas',name:'Lucas · Pix demonstrativo',contact:'Contato fictício'}],dues:[
 {id:'01',client:'lucas',label:'Mensalidade',amount:75000,paid:0},
 {id:'02',client:'lucas',label:'Abastecimento',amount:25000,paid:5000}
],viewer:'c1',fleet:vessels.map(v=>({...v,owner:({v1:'c1',v2:'c1',v3:'c2',v4:'lucas'})[v.id]??null,stage:'Garagem'})),bookings:[],records:[{id:'f1',label:'Receita demonstrativa',amount:240000},{id:'f2',label:'Despesa demonstrativa',amount:-45000}],tasks:[],notices:[],chat:[{role:'mary',text:'Olá! Sou a Mary, em modo de demonstração. Posso apresentar os passeios, preços, reservas, operações náuticas e indicadores financeiros fictícios.'}],subject:null,lastSlot:null,next:3};}
const norm=s=>s.normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase().trim();
const stages=['Garagem','Descida solicitada','Preparação','Pronta','Navegando','Subida solicitada','Retornada'];
function addNotice(s,title,detail){return {...s,notices:[{id:'n'+s.next,title,detail,read:false},...s.notices],next:s.next+1}}
export function demoBalance(state){
 const items=state.dues.filter(d=>d.client===state.viewer&&d.amount>d.paid).map(d=>({id:d.id,label:d.label,remaining:d.amount-d.paid}));
 const total=items.reduce((sum,d)=>sum+d.remaining,0);
 const code=total?'DEMO-SEM-VALOR-'+state.viewer.toUpperCase()+'-'+items.map(d=>d.id+'X'+d.remaining).join('-')+'-BRL'+total:null;
 return {items,total,code};
}
export function demoAction(state,action,now=Date.now()){
 if(action.type==='reminder'){
  if(!state.plan)return state;
  const due=action.preview?nextReminder(state.plan).at:now;
  const result=dueReminder(state.plan,due);
  if(!result)return state;
  const plan=result.plan&&action.preview?{...result.plan,start:result.plan.start+now-due}:result.plan;
  return {...state,plan,chat:[...state.chat,{role:'mary',text:result.text}]};
 }
 const next=applyAction(state,action);
 if(action.type==='viewer'||action.type==='simulatePix')return {...next,plan:null};
 if(action.type!=='chat')return next;
 const q=norm(action.message.trim());
 const vessel=vessels.find(v=>v.id===next.subject);
 const slot=next.lastSlot;
 const detail=slot?slot.date+' às '+slot.slot:vessel?.name;
 const requested=next.subject!==state.subject||(slot&&slot!==state.lastSlot)||/^(solicitar descida|quero uma descida|pix|pagar via pix|ver minhas pendencias|jet ski|quais passeios)/.test(q);
 const plan=requested&&next.subject&&!/(paguei|comprovante|ja fiz o pix)/.test(q)
  ?startReminders(vessel?'boats':next.subject,now,detail):null;
 return {...next,plan};
}
function applyAction(state,action){
 let s=state;
 if(action.type==='simulatePix'){
  const {code,total}=demoBalance(s);
  if(!code||s.subject!=='pix-code'||action.code!==code)throw Error('O saldo mudou. Solicite um novo Pix.');
  const updated=demoAction(s,{type:'finance',label:'Pix simulado · pendências',amount:total});
  return {...updated,dues:s.dues.map(d=>d.client===s.viewer&&d.amount>d.paid?{...d,paid:d.amount}:d),subject:null,
   chat:[...s.chat,{role:'mary',text:'✅ Pagamento simulado de '+money(total)+' confirmado. Não há mais pendências. Você já pode solicitar a descida.'}]};
 }
 if(action.type==='viewer'){
  if(!s.clients.some(c=>c.id===action.id))throw Error('Cliente indisponível.');
  return {...s,viewer:action.id,chat:initialDemo().chat,subject:null,lastSlot:null};
 }
 if(action.type==='reset')return initialDemo();
 if(action.type==='client'){const name=action.name.trim();if(!name||name.length>80)throw Error('Informe um nome de até 80 caracteres.');return {...s,clients:[...s.clients,{id:'c'+s.next,name,contact:'Contato fictício'}],next:s.next+1};}
 if(action.type==='book'){
  if(!s.clients.some(c=>c.id===action.client)||!/^\d{4}-\d{2}-\d{2}$/.test(action.date)||!Number.isFinite(Date.parse(action.date))||new Date(action.date).toISOString().slice(0,10)!==action.date||!['09:00','10:00','11:00','12:00','13:00','14:00','15:00','16:00'].includes(action.slot))throw Error('Selecione cliente, data e horário válidos.');
  const used=s.bookings.filter(b=>b.date===action.date&&b.slot===action.slot&&b.status!=='Cancelada').map(b=>b.resource);
  const resource=[1,2,3,4,5].find(n=>!used.includes(n));if(!resource)throw Error('Os cinco jet skis estão ocupados neste horário demonstrativo.');
  s={...s,bookings:[...s.bookings,{id:'b'+s.next,client:action.client,date:action.date,slot:action.slot,resource,status:'Aguardando aprovação',payment:'Pix no local',amount:75000}],next:s.next+1};
  return addNotice(s,'Solicitação de reserva','Jet ski '+resource+' · aguardando aprovação humana');
 }
 if(action.type==='confirm'||action.type==='cancel'){
  const b=s.bookings.find(b=>b.id===action.id);if(!b||b.status==='Cancelada'||action.type==='confirm'&&b.status!=='Aguardando aprovação')throw Error('Reserva indisponível para esta ação.');
  return addNotice({...s,bookings:s.bookings.map(x=>x.id===b.id?{...x,status:action.type==='confirm'?'Confirmada':'Cancelada'}:x)},action.type==='confirm'?'Reserva aprovada':'Reserva cancelada','Jet ski '+b.resource+' · '+b.date+' '+b.slot);
 }
 if(action.type==='advance'){
  const v=s.fleet.find(v=>v.id===action.id);if(!v)throw Error('Embarcação não encontrada.');
  const stage=stages[stages.indexOf(v.stage)+1];if(!stage)throw Error('Ciclo demonstrativo encerrado.');
  s={...s,fleet:s.fleet.map(x=>x.id===v.id?{...x,stage}:x)};
  if(stage==='Descida solicitada')s={...s,tasks:[...s.tasks,{id:'t'+s.next,title:'Preparar '+v.name,done:false}],next:s.next+1};
  return addNotice(s,stage,v.name+' · gerente e operador (destinatários simulados)');
 }
 if(action.type==='task'){if(!s.tasks.some(t=>t.id===action.id&&!t.done))throw Error('Tarefa indisponível.');return {...s,tasks:s.tasks.map(t=>t.id===action.id?{...t,done:true}:t)};}
 if(action.type==='read')return {...s,notices:s.notices.map(n=>n.id===action.id?{...n,read:true}:n)};
 if(action.type==='finance'){const label=action.label.trim();if(!label||label.length>80||!Number.isSafeInteger(action.amount)||action.amount===0||Math.abs(action.amount)>100000000)throw Error('Descrição e valor válidos são obrigatórios.');return {...s,records:[...s.records,{id:'f'+s.next,label,amount:action.amount}],next:s.next+1};}
 if(action.type==='chat'){
  const message=action.message.trim();if(!message||message.length>500)throw Error('Digite uma mensagem de até 500 caracteres.');
  const q=norm(message);let subject=s.subject,answer;const v=vessels.find(v=>q.includes(norm(v.name))||v.id==='v3'&&q.includes('perola'));
  const respond=(reply,next=s,topic=null,slot=null)=>({...next,subject:topic,lastSlot:slot,chat:[...s.chat,{role:'user',text:message},{role:'mary',text:reply}]});
  if(/^(cancelar|parar|pare|nao|nao quero mais|depois|agora nao|obrigad[oa]|nao precisa|sem lembretes)[.! ,]*$/.test(q))return respond(s.subject==='launch-menu'?'Tudo bem! Não registrei nenhuma descida.':'Tudo bem! Vou parar os lembretes por aqui. Quando quiser, é só me chamar.');
  const acceptsPix=s.subject==='pix-offer'&&/^(sim|quero|continuar)[.! ]*$/.test(q);
  const {items,total}=demoBalance(s);
  const pix=acceptsPix||/\bpix\b/.test(q)&&!/\b(paguei|pago|pagamento feito|comprovante|confirmado|recebido)\b/.test(q)&&(/^(pix|codigo pix|pix copia e cola|pagar (via |com |no |por )?pix)[.!? ]*$/.test(q)||/\b(gerar|ger[ea]|enviar|envie|manda|mande|quero|solicitar|codigo|copia e cola|pendencias|debitos)\b/.test(q));
  if(/\b(paguei|comprovante|ja fiz o pix)\b/.test(q))return respond('A baixa depende da confirmação do pagamento. Uma mensagem ou um comprovante não altera o saldo.',s,s.subject);
  if(pix||/^(ver |consultar |detalhar )?(minhas )?(pendencias|debitos)[?!]*$/.test(q)){
   if(!total)return respond('Tudo em dia! 😊 Não encontrei pendências no seu cadastro. Nenhum Pix foi gerado.');
   if(pix)return respond('💠 Aqui está o Pix para quitar todas as suas pendências. O valor já está preenchido. Confira o total antes de copiar.',s,'pix-code');
   return respond('📋 Suas pendências\n\n'+items.map(d=>d.label+' · '+money(d.remaining)).join('\n')+'\n\nTotal em aberto: '+money(total),s,'pix-offer');
  }
  const query=slotQuery(message,s.lastSlot);
  const [op,...args]=message.split('|').map(x=>x.trim());
  const command=norm(op);
  if(query){
   if(!/^jet[ -]?ski$/.test(query.service)||query.party!==1||!/^((09|1[0-6]):00)$/.test(query.slot))return respond('A simulação cobre um jet ski por pessoa, das 09h às 16h em horas inteiras.');
   const used=s.bookings.filter(b=>b.status!=='Cancelada'&&b.date===query.date&&b.slot===query.slot).length;
   return respond(query.date+' às '+query.slot+' · '+(5-used)+' de 5 disponíveis por uma hora. Para solicitar, digite “Reservar | nome do cliente”.',s,'jet',query);
  }
  if(command==='operacoes')return respond('Cadastrar cliente | nome\nDisponibilidade de Jet ski em AAAA-MM-DD às 09:00\nE às 10h?\nReservar | nome do cliente\nReagendar | ID | AAAA-MM-DD | HH:MM\nSolicitar descida | Valentina\nCriar tarefa | título\nNotificações');
  if(command==='cadastrar cliente'){
   if(args.length!==1||!args[0])return respond('Cadastrar cliente | nome fictício');
   if(s.clients.some(c=>norm(c.name)===norm(args[0])))return respond('Já existe um cliente com esse nome.');
   return respond('Cliente cadastrado em Clientes.',demoAction(s,{type:'client',name:args[0]}));
  }
  if(command==='reservar'){
   const clients=s.clients.filter(c=>norm(c.name)===norm(args[0]||''));
   if(!s.lastSlot||clients.length!==1||args.length!==1)return respond('Consulte um horário e envie Reservar | nome exato do cliente.',s,s.subject,s.lastSlot);
   const next=demoAction(s,{type:'book',client:clients[0].id,date:s.lastSlot.date,slot:s.lastSlot.slot});
   return respond('Solicitação '+next.bookings.at(-1).id+' aguardando aprovação humana em Reservas. Sem cobrança.',next);
  }
  if(command==='reagendar'){
   const [id,date,slot]=args;
   const old=s.bookings.find(b=>b.id===id);
   if(args.length!==3||old?.status!=='Aguardando aprovação')return respond('Somente solicitações pendentes. Use Reagendar | ID | AAAA-MM-DD | HH:MM.');
   const base={...s,bookings:s.bookings.filter(b=>b.id!==id)};
   const updated=demoAction(base,{type:'book',client:old.client,date,slot});
   updated.bookings.at(-1).id=id;
   return respond('Horário atualizado. Aprovação humana ainda necessária.',updated);
  }
  const choosing=s.subject==='launch-menu';
  if(choosing&&/^(sim|continuar|quero)[.! ]*$/.test(q))return respond('Claro! Escolha a embarcação na lista abaixo.',s,'launch-menu');
  if(/^(?:solicitar descida|quero (?:uma )?descida|(?:pode |quero )?descer(?: (?:meu|minha|o|a) (?:jet(?: ski)?|embarcacao|barco|lancha))?)[?!.]*$/.test(command)||(choosing&&/^\d+$/.test(q))){
   const owned=s.fleet.filter(x=>x.owner===s.viewer);
   if(!owned.length)return respond('Não encontrei embarcações no seu cadastro. A equipe pode conferir o vínculo com você.');
   const choice=choosing&&/^\d+$/.test(q)?owned[Number(q)-1]:null;
   const vessel=args.length?owned.find(x=>norm(x.name)===norm(args[0])):choice||(owned.length===1?owned[0]:null);
   if(!vessel&&owned.length>1)return respond('🚜🪝 Descida de embarcação\n\nQual das suas embarcações você quer que a equipe prepare?\n\n'+owned.map((x,i)=>(i+1)+'. '+x.name).join('\n')+'\n\nToque no nome ou responda com o número.',s,'launch-menu');
   if(!vessel||args.length>1)return respond('Não identifiquei essa embarcação no seu cadastro.');
   if(vessel.stage!=='Garagem')return respond(vessel.name+' · '+vessel.stage+'. Acompanhe a operação em Embarcações.');
   if(total)return respond('🚜🪝 Descida de embarcação\n🛥️ '+vessel.name+'\n\nSó falta um detalhe, Lucas. Você tem '+money(total)+' em aberto. Quer receber um único Pix com o valor total para prosseguirmos?',s,'pix-offer');
   return respond('Descida solicitada. Tarefa aberta e aviso simulado para gerente e operador.\n\n🛥️ '+vessel.name,demoAction(s,{type:'advance',id:vessel.id}));
  }
  if(command==='criar tarefa'){
   if(args.length!==1||!args[0]||args[0].length>200)return respond('Criar tarefa | título de até 200 caracteres');
   const task={id:'t'+s.next,title:args[0],done:false};
   return respond('Tarefa aberta.',addNotice({...s,tasks:[...s.tasks,task],next:s.next+1},'Nova tarefa',task.title+' · gerente e operador (simulação)'));
  }
  if(command==='notificacoes')return respond(s.notices.slice(0,5).map(n=>n.title+' · '+n.detail).join('\n')||'Nenhuma notificação.');
  s={...s,lastSlot:null};
  const greeting=q.match(/^(bom dia|boa tarde|boa noite)\b/)?.[1];
  if(/^(outro assunto|novo assunto|esquece)/.test(q)){subject=null;answer='Claro. Qual assunto você gostaria de tratar?';}
  else if(/(faturamento|saldo|financeiro|caixa)/.test(q)){subject='finance';answer='No ambiente fictício, o saldo dos registros é '+money(s.records.reduce((a,r)=>a+r.amount,0))+'. Esse valor não é uma informação financeira real.';}
  else if(/descida|subida/.test(q)){subject=v?.id||subject;answer='Use o módulo Embarcações para registrar a operação demonstrativa. A ação será refletida em Tarefas e Notificações.';}
  else {
   if(/jet[ -]?ski/.test(q))subject='jet';else if(v)subject=v.id;else if(/passeios?|lanchas?|catamara/.test(q))subject='boats';
   const active=vessels.find(v=>v.id===subject);
   if(subject==='jet')answer='Jet ski: '+money(75000)+'/hora, mínimo de 1 hora, habilitação de motonauta e Pix no local, sem sinal. A disponibilidade demonstrativa é consultada em Reservas.';
   else if(active)answer=active.name+': até '+active.capacity+' pessoas, '+money(active.price)+' pelo pacote de 6 horas. Disponibilidade real não verificada.';
   else if(subject==='boats')answer=vessels.map(v=>v.name+' — '+money(v.price)+' / 6h').join('\n')+'\nConsulte a equipe para disponibilidade real.';
   else answer='Nesta simulação, posso apresentar tarifas de embarcações, jet ski, reservas, operações e saldo demonstrativo. Qual deles você deseja consultar?';
  }
  if(greeting)answer=greeting[0].toUpperCase()+greeting.slice(1)+'! '+answer;
  return {...s,subject,chat:[...s.chat,{role:'user',text:message},{role:'mary',text:answer}]};
 }
 throw Error('Ação demonstrativa não reconhecida.');
}
