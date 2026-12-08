const normalize=s=>s.normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase().trim();
const add=(day,n)=>{const d=new Date(day+'T00:00:00.000Z');d.setUTCDate(d.getUTCDate()+n);return d.toISOString().slice(0,10);};
export function maryReadIntent(message,now=new Date()){
 if(typeof message!=='string'||message.length>2000)throw Error('Invalid message');
 const m=/^(?:(?:quantas? |total de |resumo de |mostrar |mostrar as |listar )?)(reservas|rascunhos financeiros)(?: (hoje|ontem|amanha|ultimos 7 dias|ultimos 30 dias))?[?.!]*$/.exec(normalize(message));
 if(!m)return null;
 const p=new Intl.DateTimeFormat('en-CA',{timeZone:'America/Fortaleza',year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(now);
 const get=type=>p.find(x=>x.type===type).value;
 const today=get('year')+'-'+get('month')+'-'+get('day');
 const period=m[2]||'hoje';let from=today,to=add(today,1);
 if(period==='ontem'){from=add(today,-1);to=today;}
 if(period==='amanha'){from=add(today,1);to=add(today,2);}
 if(period==='ultimos 7 dias')from=add(today,-6);
 if(period==='ultimos 30 dias')from=add(today,-29);
 return {intent:m[1]==='reservas'?'bookings':'finance_drafts',from,to,fromUtc:new Date(from+'T00:00:00-03:00').toISOString(),toUtc:new Date(to+'T00:00:00-03:00').toISOString()};
}
export function bookingReadReply(rows,range){
 const names={DRAFT:'Rascunho',HELD:'Bloqueio temporário',PENDING_PAYMENT:'Aguardando pagamento',CONFIRMED:'Confirmadas',CHECKED_IN:'Check-in',IN_PROGRESS:'Em andamento',COMPLETED:'Concluídas',EXPIRED:'Expiradas',CANCELLED:'Canceladas',NO_SHOW:'Não compareceu',NEEDS_RECONCILIATION:'Requer conciliação'};
 const counts=new Map();for(const r of rows){if(!Object.hasOwn(names,r.status)||!Number.isSafeInteger(Number(r.booking_count))||Number(r.booking_count)<0)throw Error('Invalid booking result');counts.set(r.status,(counts.get(r.status)||0)+Number(r.booking_count));}
 const lines=[...counts].map(([status,n])=>names[status]+': '+n);
 return 'Reservas no ERP · '+range.from+' a '+add(range.to,-1)+'\n\n'+(lines.length?lines.join('\n'):'Nenhuma reserva encontrada no seu escopo de acesso.')+'\n\nFonte: ERP, registros por início do serviço. Não representa disponibilidade.';
}
export function financeReadReply(rows,range){
 const values={payable:0n,receivable:0n};let count=0;for(const r of rows){if(!Object.hasOwn(values,r.direction)||r.currency!=='BRL'||!/^\d+$/.test(String(r.total_minor))||!Number.isSafeInteger(Number(r.draft_count))||Number(r.draft_count)<0)throw Error('Invalid finance result');values[r.direction]+=BigInt(r.total_minor);count+=Number(r.draft_count);}
 const money=v=>'R$ '+(v/100n).toLocaleString('pt-BR')+','+(v%100n).toString().padStart(2,'0');
 return 'Rascunhos financeiros · '+range.from+' a '+add(range.to,-1)+'\n\nRegistros: '+count+'\nA pagar: '+money(values.payable)+'\nA receber: '+money(values.receivable)+'\n\nFonte: ERP, apenas rascunhos por data de criação. Não representa caixa, receita realizada nem pagamentos liquidados.';
}
