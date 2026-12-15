import {notificationKinds,notificationSummary} from '../../lib/notification-engine.mjs';
import {alertInfo,states} from '../../lib/ops-alerts.mjs';
import type {OpsAlerts} from '../../lib/ops-alerts.mjs';
export type LiveNotice={id:string;title:string;description:string;category:string;time:string;group:'Hoje'|'Anteriores';href:string;priority:boolean;read:boolean;archived:boolean};
export function toLiveNotices(data:OpsAlerts|null,now=new Date()):LiveNotice[]{
 const day=(d:Date)=>new Intl.DateTimeFormat('en-CA',{timeZone:'America/Fortaleza',year:'numeric',month:'2-digit',day:'2-digit'}).format(d);
 return (data?.alerts||[]).slice().sort((a,b)=>Date.parse(b.updated_at)-Date.parse(a.updated_at)).map(a=>{const info=alertInfo[a.kind],d=new Date(a.updated_at);const category=a.kind.startsWith('finance')||a.kind==='settlement_pending'?'Financeiro':a.kind.startsWith('booking')||a.kind.startsWith('quote')||a.kind==='payment_pending'?'Reservas':a.kind.startsWith('delivery')||a.kind.startsWith('inbox')?'Sistema':'Operações';return {id:a.department_id+':'+a.kind+':'+a.revision,title:info.label,description:a.department_name+' · '+a.occurrence_count+' ocorrência(s) · '+states[a.state],category,time:d.toLocaleString('pt-BR',{timeZone:'America/Fortaleza'}),group:day(d)===day(now)?'Hoje':'Anteriores',href:'/erp/automacoes?department='+a.department_id+'&kind='+a.kind+'#historico',priority:info.level==='critical',read:a.state!=='open',archived:false};});
}


export function toEventNotices(raw:unknown,now=new Date()):LiveNotice[]{
 const summary=notificationSummary(raw);
 const day=(d:Date)=>new Intl.DateTimeFormat('en-CA',{timeZone:'America/Fortaleza',year:'numeric',month:'2-digit',day:'2-digit'}).format(d);
 return summary.jobs.filter(j=>j.source_event_id&&j.event_detail).map(j=>{
  const d=new Date(j.event_detail!.event_at);
  return {id:'mary-event:'+j.id,title:notificationKinds[j.kind],description:j.department+' · '+j.event_detail!.vessel_name+' · '+(j.stats.total?j.stats.delivered+'/'+j.stats.total+' entregas':'Sem envio registrado'),category:'Operações',time:d.toLocaleString('pt-BR',{timeZone:'America/Fortaleza'}),group:day(d)===day(now)?'Hoje':'Anteriores',href:'/erp/autonomia-mary#notification-'+j.id,priority:j.stats.failed+j.stats.uncertain>0,read:Boolean(j.acknowledged_at),archived:false};
 });
}
