const norm=s=>s.normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase().trim();
export const alerts={overdue_payable:{label:'Obrigações a pagar vencidas',level:'critical'},overdue_receivable:{label:'Recebíveis vencidos',level:'attention'},settlement_review:{label:'Liquidações aguardando revisão',level:'attention'},draft_review:{label:'Rascunhos aguardando revisão',level:'attention'},undated_obligation:{label:'Obrigações sem vencimento',level:'attention'},duplicate_evidence:{label:'Referências de comprovante repetidas — investigar',level:'attention'},outflow_increase:{label:'Saídas verificadas aumentaram 50% ou mais',level:'attention'},inflow_decline:{label:'Entradas verificadas caíram 50% ou mais',level:'attention'}};
export function dateKey(v){if(typeof v!=='string'||!/^\d{4}-\d{2}-\d{2}$/.test(v))return null;const d=new Date(v+'T00:00:00Z');return Number.isFinite(d.valueOf())&&d.toISOString().slice(0,10)===v?v:null;}
export const addDays=(day,n)=>{const d=new Date(day+'T00:00:00Z');d.setUTCDate(d.getUTCDate()+n);return d.toISOString().slice(0,10);};
export function todayKey(now=new Date()){const parts=new Intl.DateTimeFormat('en-CA',{timeZone:'America/Fortaleza',year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(now);return ['year','month','day'].map(k=>parts.find(x=>x.type===k).value).join('-');}
export function reportRange(period='last30',start,end,now=new Date()){
 const today=todayKey(now);const offsets={today:0,yesterday:1,last7:6,last30:29,last90:89};let from,to;
 if(period==='custom'){from=dateKey(start);const last=dateKey(end);if(!from||!last||last>today||last<from)throw Error('Invalid dates');to=addDays(last,1);}
 else if(period==='month'){from=today.slice(0,7)+'-01';to=addDays(today,1);}
 else if(period==='previous_month'){to=today.slice(0,7)+'-01';from=addDays(to,-1).slice(0,7)+'-01';}
 else if(Object.hasOwn(offsets,period)){from=addDays(today,-offsets[period]);to=period==='yesterday'?today:addDays(today,1);}
 else throw Error('Invalid period');
 if((Date.parse(to)-Date.parse(from))/86400000>366)throw Error('Interval too long');return {from,to,through:addDays(to,-1),today};
}
export function financialCommand(message){
 if(typeof message!=='string'||message.length>2000)return null;const s=norm(message);
 const m=/^(?:(?:mary,? |por favor,? |me (?:mostre|diga|informe) |mostre |qual (?:e |foi )?o |qual (?:e |foi )?a |quais (?:sao )?os |quais (?:sao )?as |quanto (?:foi de |temos de )?)*)(comparativo financeiro|relatorio financeiro|resumo financeiro|fluxo de caixa|entradas verificadas|saidas verificadas|recebimentos verificados|pagamentos verificados|contas a pagar em aberto|contas a receber em aberto|contas vencidas|recebiveis vencidos|inadimplencia|alertas financeiros|indicadores financeiros|variacao de caixa)(?: (?:de |do |dos |nos |no )?(hoje|ontem|ultimos 7 dias|ultimos 30 dias|ultimos 90 dias|este mes|mes passado))?[?.!]*$/.exec(s);
 if(!m)return null;
 const map={'hoje':'today','ontem':'yesterday','ultimos 7 dias':'last7','ultimos 30 dias':'last30','ultimos 90 dias':'last90','este mes':'month','mes passado':'previous_month'};
 const currentOnly=/^(contas a pagar em aberto|contas a receber em aberto|contas vencidas|recebiveis vencidos|inadimplencia)$/.test(m[1]);
 if(currentOnly&&m[2]&&m[2]!=='hoje')return {unsupported:true};
 return {period:map[m[2]]||(currentOnly?'today':'last30'),focus:m[1],unsupported:false};
}
const amount=(v,signed=false)=>{if(typeof v!=='string'||!(signed?/^-?\d+$/:/^\d+$/).test(v))throw Error('Invalid amount');return BigInt(v);};
export function money(v){const n=amount(v,true),a=n<0n?-n:n;return (n<0n?'-':'')+'R$ '+(a/100n).toLocaleString('pt-BR')+','+(a%100n).toString().padStart(2,'0');}
const count=v=>{if(!Number.isSafeInteger(v)||v<0)throw Error('Invalid count');return v;};
export function validateReport(r){
 if(!r||r.currency!=='BRL'||r.basis!=='erp_verified_movements'||!dateKey(r.from)||!dateKey(r.to_exclusive)||!dateKey(r.as_of)||r.to_exclusive<=r.from||!Array.isArray(r.departments)||!r.departments.length||!Array.isArray(r.daily)||!Array.isArray(r.by_department)||!Array.isArray(r.alerts))throw Error('Invalid report');
 const incoming=amount(r.cash.incoming_minor),outgoing=amount(r.cash.outgoing_minor);if(incoming-outgoing!==amount(r.cash.net_minor,true))throw Error('Inconsistent net');count(r.cash.count);count(r.previous.count);amount(r.previous.incoming_minor);amount(r.previous.outgoing_minor);
 for(const k of ['receivable_minor','payable_minor','overdue_receivable_minor','overdue_payable_minor','next7_receivable_minor','next7_payable_minor'])amount(r.open[k]);
 if(amount(r.open.overdue_receivable_minor)+amount(r.open.next7_receivable_minor)>amount(r.open.receivable_minor)||amount(r.open.overdue_payable_minor)+amount(r.open.next7_payable_minor)>amount(r.open.payable_minor))throw Error('Inconsistent open balances');
 count(r.open.undated_count);for(const k of ['settlements','drafts','duplicate_evidence_groups'])count(r.pending[k]);
 if(r.alerts.some(x=>!Object.hasOwn(alerts,x)))throw Error('Unknown alert');
 let di=0n,doo=0n,bi=0n,bo=0n,bn=0;const days=new Set(),deps=new Set();
 for(const x of r.daily){if(!dateKey(x.date)||x.date<r.from||x.date>=r.to_exclusive||days.has(x.date))throw Error('Invalid daily');days.add(x.date);di+=amount(x.incoming_minor);doo+=amount(x.outgoing_minor);}
 for(const x of r.by_department){if(typeof x.name!=='string'||typeof x.id!=='string'||deps.has(x.id)||!r.departments.some(d=>d.id===x.id))throw Error('Invalid department');deps.add(x.id);bi+=amount(x.incoming_minor);bo+=amount(x.outgoing_minor);bn+=count(x.count);}
 if(di!==incoming||doo!==outgoing||bi!==incoming||bo!==outgoing||bn!==r.cash.count||deps.size!==r.departments.length)throw Error('Inconsistent aggregates');return r;
}
export function financialReportReply(raw,focus='resumo financeiro'){
 const r=validateReport(raw),c=r.cash,o=r.open,p=r.pending;const moneyLine=(label,v)=>label+': '+money(v);
 const warning='Fonte: ERP, liquidações verificadas manualmente. Não é extrato bancário, faturamento por competência, DRE ou lucro. Saldos em aberto e pendências são atuais, não históricos.';
 const header='Relatório financeiro · '+r.from+' a '+addDays(r.to_exclusive,-1);
 const cash=[moneyLine('Entradas verificadas',c.incoming_minor),moneyLine('Saídas verificadas',c.outgoing_minor),moneyLine('Variação registrada',c.net_minor),'Movimentos: '+c.count];
 const balances=['Posição atual · '+r.as_of,moneyLine('A receber em aberto',o.receivable_minor),moneyLine('A pagar em aberto',o.payable_minor),moneyLine('Recebíveis vencidos',o.overdue_receivable_minor),moneyLine('Obrigações a pagar vencidas',o.overdue_payable_minor),moneyLine('A receber nos próximos 7 dias',o.next7_receivable_minor),moneyLine('A pagar nos próximos 7 dias',o.next7_payable_minor)];
 const alertLines=r.alerts.map(x=>(alerts[x].level==='critical'?'🔴 ':'🟡 ')+alerts[x].label);
 const pending=['Liquidações pendentes: '+p.settlements,'Rascunhos pendentes: '+p.drafts,'Grupos de referências repetidas: '+p.duplicate_evidence_groups];
 if(focus==='alertas financeiros')return [header,alertLines.length?alertLines.join('\n'):'Nenhuma regra de alerta disparada nos dados disponíveis.',pending.join('\n'),warning].join('\n\n');
 if(/^(contas |recebiveis vencidos|inadimplencia)/.test(focus))return [balances.join('\n'),warning].join('\n\n');
 return [header,c.count?cash.join('\n'):'Nenhuma liquidação verificada registrada no período. Isso não confirma ausência de movimentações bancárias.',balances.join('\n'),alertLines.length?alertLines.join('\n'):'',warning].filter(Boolean).join('\n\n');
}
