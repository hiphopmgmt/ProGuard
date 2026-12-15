export const alertInfo={
 booking_upcoming:{label:'Reservas confirmadas nas próximas 24 horas',level:'attention',href:'/erp/reservas'},
 payment_pending:{label:'Reservas aguardando pagamento',level:'attention',href:'/erp/reservas'},
 quote_expiring:{label:'Propostas vencendo em até 10 minutos',level:'attention',href:'/erp/reservas/comercial'},
 quote_expired:{label:'Propostas expiradas nas últimas 24 horas',level:'attention',href:'/erp/reservas/comercial'},
 task_overdue:{label:'Tarefas atrasadas',level:'attention',href:'/erp/tarefas'},
 maintenance_overdue:{label:'Ordens de manutenção atrasadas',level:'critical',href:'/erp/manutencao'},
 inbox_waiting:{label:'Mensagens aguardando atendimento',level:'attention',href:'/erp/inbox'},
 delivery_uncertain:{label:'Mensagens com entrega incerta',level:'critical',href:'/erp/inbox'},
 finance_overdue:{label:'Obrigações financeiras vencidas',level:'critical',href:'/erp/financeiro/relatorios'},
 settlement_pending:{label:'Liquidações aguardando revisão',level:'attention',href:'/erp/financeiro'}
};
export const states={open:'Aberto',acknowledged:'Ciência registrada',escalated:'Escalonado',resolved:'Resolvido'};
const uuid=v=>typeof v==='string'&&/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(v);
const validDate=v=>typeof v==='string'&&Number.isFinite(Date.parse(v));
export function validateAlerts(v){
 if(!v||!Array.isArray(v.alerts)||v.alerts.length>200||(v.last_scan!==null&&!validDate(v.last_scan)))throw Error('Invalid alert response');
 const keys=new Set();
 for(const a of v.alerts){if(!a||!uuid(a.department_id)||typeof a.department_name!=='string'||!Object.hasOwn(alertInfo,a.kind)||!Object.hasOwn(states,a.state)||!Number.isSafeInteger(a.occurrence_count)||a.occurrence_count<0||!Number.isSafeInteger(a.revision)||a.revision<1||typeof a.can_escalate!=='boolean'||!validDate(a.updated_at)||(a.state==='resolved')!==(a.occurrence_count===0))throw Error('Invalid alert');const k=a.department_id+':'+a.kind;if(keys.has(k))throw Error('Duplicate alert');keys.add(k);}
 return v;
}
export function opsCommand(message){return typeof message==='string'&&/^(?:mary,? )?(?:alertas operacionais|pendencias operacionais|monitoramento operacional|situacao operacional)[?.!]*$/.test(message.normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase().trim());}
export function opsReply(raw,now=new Date()){
 const v=validateAlerts(raw);
 if(!v.last_scan)return 'Monitoramento operacional\n\nNenhuma varredura registrada. Não é possível afirmar que não há pendências.';
 const date=new Date(v.last_scan);const age=now.valueOf()-date.valueOf();const active=v.alerts.filter(a=>a.state!=='resolved').sort((a,b)=>(alertInfo[a.kind].level==='critical'?0:1)-(alertInfo[b.kind].level==='critical'?0:1)||Date.parse(a.updated_at)-Date.parse(b.updated_at)||a.kind.localeCompare(b.kind));const label=date.toLocaleString('pt-BR',{timeZone:'America/Fortaleza'});
 if(!Number.isFinite(age)||age<-5000)return 'Monitoramento operacional\n\nHorário da última varredura inconsistente. Consulte o ERP; não é possível confirmar a situação atual.';
 const lines=active.slice(0,20).map(a=>(alertInfo[a.kind].level==='critical'?'🔴 ':'🟡 ')+alertInfo[a.kind].label+' — '+a.occurrence_count+' · '+a.department_name+' · '+states[a.state]);
 return ['Monitoramento operacional · '+label,age>300000?'Atenção: última varredura há mais de 5 minutos. Consulte os módulos de origem antes de agir.':'Snapshot da última varredura; não é monitoramento contínuo.',active.length?lines.join('\n'):'Nenhum alerta ativo retornado no seu escopo.',active.length>20?'Exibindo 20 grupos de alertas. Consulte o ERP para a lista disponível.':'','Fonte: ERP · nenhuma ação externa executada.'].filter(Boolean).join('\n\n');
}
