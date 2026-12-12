import {notificationKinds} from './notification-engine.mjs';
export const reliabilityLabels=Object.freeze({delivered:'Entregues',uncertain:'Entrega incerta',failed:'Falha',cancelled:'Cancelada',receipt_missing:'Sem recibo',queue_expired:'Fila expirada',pending:'Em processamento'});
const uuid=x=>typeof x==='string'&&/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(x);
const n=x=>Number.isSafeInteger(x)&&x>=0;
const reviewKinds=['uncertain','failed','receipt_missing','queue_expired'];
export function reliabilityCommand(message){
 if(typeof message!=='string')return null;
 const m=/^(?:mary,? )?(?:confiabilidade das notifica[cç][oõ]es|relat[oó]rio de notifica[cç][oõ]es)(?:\s*\|\s*(\d{1,2}))?$/i.exec(message.trim());if(!m)return null;
 const days=m[1]?Number(m[1]):7;return {days,valid:days>=1&&days<=30};
}
export function validateReliability(r,days,now=new Date()){
 if(!r||r.days!==days||!Number.isInteger(days)||days<1||days>30||!n(r.events)||!n(r.without_send)||r.without_send>r.events||!r.totals||!Array.isArray(r.by_kind)||!Array.isArray(r.review)||r.review.length>100)throw Error('Invalid report');
 const age=now.valueOf()-Date.parse(r.as_of);if(!Number.isFinite(age)||age<-5000||age>300000)throw Error('Stale report');
 const t=r.totals;const fields=Object.keys(reliabilityLabels);if(!n(t.total)||fields.some(k=>!n(t[k]))||fields.reduce((a,k)=>a+t[k],0)!==t.total)throw Error('Invalid totals');
 let sum=0,delivered=0,review=0;const kinds=new Set();
 for(const g of r.by_kind){if(!Object.hasOwn(notificationKinds,g.kind)||kinds.has(g.kind)||![g.total,g.delivered,g.review].every(n)||g.delivered+g.review>g.total)throw Error('Invalid group');kinds.add(g.kind);sum+=g.total;delivered+=g.delivered;review+=g.review;}
 const needsReview=reviewKinds.reduce((a,k)=>a+t[k],0);if(sum!==t.total||delivered!==t.delivered||review!==needsReview||r.review.length>needsReview)throw Error('Group mismatch');
 const ids=new Set();for(const row of r.review){if(!uuid(row.id)||!uuid(row.job_id)||ids.has(row.id)||!Object.hasOwn(notificationKinds,row.kind)||!reviewKinds.includes(row.outcome)||typeof row.department!=='string'||!row.department.trim()||row.department.length>160||!Number.isFinite(Date.parse(row.created_at)))throw Error('Invalid review row');ids.add(row.id);}
 return {...r,needsReview};
}
export function reliabilityReply(r,days){
 const x=validateReliability(r,days);return ['Confiabilidade das notificações · últimos '+days+' dias','Eventos: '+x.events+' · sem envio registrado: '+x.without_send,'Entregas comprovadas: '+x.totals.delivered+'/'+x.totals.total,'Em revisão: '+x.needsReview,...reviewKinds.map(k=>reliabilityLabels[k]+': '+x.totals[k]),'Consulte a Central de Autonomia. Nenhum reenvio foi executado. Entrega não significa ciência nem execução.'].join('\n');
}
