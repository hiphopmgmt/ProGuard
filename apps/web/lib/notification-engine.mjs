// Shared read model for ERP notification center and Mary's authenticated chat.
export const notificationKinds=Object.freeze({booking_upcoming:'Próximas reservas',payment_pending:'Pagamento pendente',quote_expiring:'Cotação a vencer',quote_expired:'Cotação expirada',maintenance_overdue:'Manutenção atrasada',inbox_waiting:'Atendimento pendente',delivery_uncertain:'Entrega de mensagem incerta',finance_overdue:'Obrigação vencida',settlement_pending:'Liquidação a verificar',nautical_documents:'Documentação náutica',nautical_pilots:'Habilitações de pilotos',nautical_operations:'Alertas de operação náutica',nautical_launch_requested:'Solicitação de descida',nautical_preparing:'Preparação iniciada',nautical_ready:'Embarcação pronta',nautical_departed:'Saída registrada',nautical_ascent:'Subida solicitada',nautical_returned:'Retorno registrado'});
export const deliveryLabels=Object.freeze({waiting_contact_or_window:'Aguardando contato ou janela',queued:'Na fila',sending:'Enviando',accepted:'Aceita pelo provedor',sent:'Enviada',delivered:'Entregue',read:'Lida',failed:'Falhou',cancelled:'Cancelada',uncertain:'Entrega incerta',pending:'Pendente',multiple:'Múltiplos destinatários'});
const uuid=x=>typeof x==='string'&&/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(x);
const safe=x=>typeof x==='string'&&x.trim().length>0&&x.length<=160&&!/[\x00-\x1f\x7f]/.test(x);
const date=x=>typeof x==='string'&&Number.isFinite(Date.parse(x));
const count=x=>Number.isSafeInteger(x)&&x>=0;
export function notificationCommand(message){
 return typeof message==='string'&&/^(?:mary,? )?(notificações pendentes|notificacoes pendentes|status das notificações|status das notificacoes|entregas pendentes)[?.!]*$/i.test(message.trim());
}
export function notificationSummary(raw){
 if(!raw||!Array.isArray(raw.jobs)||raw.jobs.length>100)throw Error('Invalid notification snapshot');
 const unique=new Map();const ids=new Set();let enhanced=Array.isArray(raw.routes)&&Array.isArray(raw.departments);
 for(const j of raw.jobs){
  if(!uuid(j.id)||!safe(j.department)||!Object.hasOwn(notificationKinds,j.kind)||!['open','resolved'].includes(j.state)||!date(j.created_at)||!Object.hasOwn(deliveryLabels,j.delivery))throw Error('Invalid notification event');
  const expanded=Array.isArray(j.deliveries);
  enhanced=enhanced||expanded;
  const deliveries=expanded?j.deliveries:[];if(deliveries.length>500)throw Error('Invalid deliveries');
  for(const d of deliveries){if(!uuid(d.id)||ids.has(d.id)||!date(d.created_at)||!Object.hasOwn(deliveryLabels,d.status)||['multiple','waiting_contact_or_window'].includes(d.status))throw Error('Invalid delivery');ids.add(d.id);}
  if(expanded&&(unique.has(j.id)||!count(j.acknowledgement_count)||j.acknowledged_at!==null&&!date(j.acknowledged_at)))throw Error('Invalid acknowledgment');
  if(j.event_detail!=null&&(!safe(j.event_detail.vessel_name)||!date(j.event_detail.event_at)||['planned_departure','planned_return'].some(k=>j.event_detail[k]!=null&&!date(j.event_detail[k]))))throw Error('Invalid event detail');
  if(unique.has(j.id))throw Error('Duplicate notification');
  const stats={total:0,delivered:0,pending:0,failed:0,uncertain:0,cancelled:0};
  for(const state of expanded?deliveries.map(d=>d.status):j.delivery==='waiting_contact_or_window'?[]:[j.delivery]){
   stats.total++;
   if(['delivered','read'].includes(state))stats.delivered++;
   else if(state==='failed')stats.failed++;
   else if(state==='uncertain')stats.uncertain++;
   else if(state==='cancelled')stats.cancelled++;
   else stats.pending++;
  }
  unique.set(j.id,{...j,deliveries,stats});
 }
 const jobs=[...unique.values()].sort((a,b)=>Date.parse(b.created_at)-Date.parse(a.created_at));
 const totals=jobs.reduce((t,j)=>{for(const k of Object.keys(t))t[k]+=j.stats[k];return t;},{total:0,delivered:0,pending:0,failed:0,uncertain:0,cancelled:0});
 return {jobs,totals,enhanced,open:jobs.filter(j=>j.state==='open').length,waiting:jobs.filter(j=>j.state==='open'&&!j.stats.total).length};
}
export function notificationReply(raw){
 const s=notificationSummary(raw);
 const open=s.jobs.filter(j=>j.state==='open');
 const lines=open.slice(0,12).map(j=>[notificationKinds[j.kind]+' · '+j.department+(j.event_detail?' · '+j.event_detail.vessel_name:''),j.stats.total?j.stats.delivered+'/'+j.stats.total+' entregues; '+j.stats.pending+' em processamento/sem recibo; '+(j.stats.failed+j.stats.uncertain)+' falhas/incertas':deliveryLabels.waiting_contact_or_window].join('\n'));
 return ['Notificações operacionais · ERP',s.open+' iniciativa(s) aberta(s); '+s.waiting+' sem envio registrado.',...lines,'Entregas no recorte: '+s.totals.delivered+'/'+s.totals.total+' · '+s.totals.uncertain+' incerta(s).','Consulte a Central de Autonomia para detalhes e ciência. Entrega não significa execução da tarefa. Até 100 iniciativas no escopo.'].join('\n\n');
}
