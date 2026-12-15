// Read-only executive queries. Authorization is enforced by the authenticated
// ERP route and the existing scoped RPCs; no close is created or approved here.
import {dateKey,addDays,money,validateReport} from './mary-finance.mjs';
const norm=s=>s.normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase().trim().replace(/[?.!]+$/,'');
const uuid=x=>typeof x==='string'&&/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(x);
export function closingCommand(message){
 const m=/^(?:mary,? )?(fechamentos de caixa|fechamentos pendentes|fechamentos desatualizados)(?:\s*\|\s*([a-f0-9-]{36}))?$/.exec(norm(message));
 if(!m||m[2]&&!uuid(m[2]))return null;
 return {focus:m[1],department:m[2]??null};
}
export function closingReply(rows,focus,department=null){
 if(!Array.isArray(rows)||rows.length>50)throw Error('Invalid closes');
 const seen=new Set();
 for(const c of rows){
  if(!uuid(c.id)||seen.has(c.id)||!uuid(c.department_id)||department&&c.department_id!==department||typeof c.department_name!=='string'||!c.department_name.trim()||c.department_name.length>160||!dateKey(c.period_from)||!dateKey(c.period_to)||c.period_from>=c.period_to||!Number.isSafeInteger(c.version)||c.version<1||!['pending','approved','rejected'].includes(c.status)||typeof c.stale!=='boolean'||typeof c.own_request!=='boolean'||!c.snapshot||!Number.isSafeInteger(c.snapshot.count)||c.snapshot.count<0)throw Error('Invalid close row');
  const s=c.snapshot;
  if(![s.incoming_minor,s.outgoing_minor].every(x=>typeof x==='string'&&/^\d+$/.test(x))||typeof s.net_minor!=='string'||!/^[-]?\d+$/.test(s.net_minor)||BigInt(s.incoming_minor)-BigInt(s.outgoing_minor)!==BigInt(s.net_minor))throw Error('Invalid close totals');
  seen.add(c.id);
 }
 const selected=rows.filter(c=>focus==='fechamentos pendentes'?c.status==='pending':focus==='fechamentos desatualizados'?c.stale&&c.status!=='rejected':true);
 const lines=selected.slice(0,10).map(c=>[c.department_name+' · v'+c.version+' · '+c.period_from+' a '+addDays(c.period_to,-1),(c.stale?'🔴 Desatualizado · ':c.status==='pending'?'🟡 ':'')+({pending:'Em revisão',approved:'Aprovado',rejected:'Rejeitado'}[c.status]),'Entradas: '+money(c.snapshot.incoming_minor)+' · Saídas: '+money(c.snapshot.outgoing_minor),'Variação: '+money(c.snapshot.net_minor)+' · '+c.snapshot.count+' registro(s)'].join('\n'));
 return ['Fechamentos gerenciais · ERP',selected.length?'Resultados nesta consulta: '+selected.length:'Nenhum fechamento correspondente nos registros retornados.',...lines,selected.length>10?'Exibindo 10 resultados.':'','Consulta limitada aos 50 fechamentos mais recentes do escopo. Snapshots gerenciais, não saldo bancário nem fechamento contábil. Aprovação independente pelo ERP; nenhuma alteração executada.'].filter(Boolean).join('\n\n');
}
export function comparisonReply(raw){
 const r=validateReport(raw);
 const c=r.cash,p=r.previous;
 const line=(label,a,b)=>{const delta=BigInt(a)-BigInt(b);return label+': '+money(a)+' · anterior '+money(b)+' · diferença '+money(delta.toString());};
 return ['Comparativo financeiro · '+r.from+' a '+addDays(r.to_exclusive,-1),c.count&&p.count?[line('Entradas verificadas',c.incoming_minor,p.incoming_minor),line('Saídas verificadas',c.outgoing_minor,p.outgoing_minor)].join('\n'):'Comparação indisponível: um ou ambos os períodos não têm liquidações verificadas registradas.', 'Período imediatamente anterior de igual duração. Fonte: ERP. Não é faturamento por competência, lucro ou extrato bancário.'].join('\n\n');
}
