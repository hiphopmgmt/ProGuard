// Pure arithmetic over explicit, synthetic demo fixtures. Currency is integer BRL cents.
export const DEPARTMENTS=[
 {id:'rental',label:'Aluguel',amount:3840000},
 {id:'restaurant',label:'Laté 28',amount:2980000},
 {id:'hotel',label:'Pousada',amount:2420000},
 {id:'marina',label:'Marina e garagem',amount:2010000},
 {id:'events',label:'Eventos',amount:1595000}
];
const END=Date.UTC(2026,11,7);
const day=86400000;
const sum=a=>a.reduce((s,n)=>s+n,0);
export function distribute(total,weights){
 if(!Number.isSafeInteger(total)||total<0||!weights.length||weights.some(w=>!Number.isFinite(w)||w<0)||sum(weights)<=0)throw new RangeError('Invalid distribution');
 const divisor=sum(weights),raw=weights.map(w=>total*w/divisor),out=raw.map(Math.floor);
 let left=total-sum(out);
 const order=raw.map((v,i)=>({i,f:v-out[i]})).sort((a,b)=>b.f-a.f||a.i-b.i);
 for(let j=0;j<left;j++)out[order[j%out.length].i]++;
 return out;
}
function buildDemo(){
 const n=120;
 const dates=Array.from({length:n},(_,i)=>new Date(END-(n-1-i)*day).toISOString().slice(0,10));
 const weights=dates.map((_,i)=>Math.max(.2,1+.3*Math.sin(i*.46)+.2*Math.cos(i*1.27)+i*.005));
 const blocks=[.72,.83,.89,1];
 const byBlock=(total,salt)=>blocks.flatMap((factor,b)=>distribute(Math.round(total*factor),weights.slice(b*30,b*30+30).map((w,i)=>w*(1+.12*Math.sin(i*.77+salt)))));
 const dept=DEPARTMENTS.map((d,i)=>byBlock(d.amount,i));
 const expense=byBlock(4280000,3.5),reservations=byBlock(86,1.4),capacity=byBlock(116,2.1);
 return dates.map((date,i)=>({date,departments:dept.map(d=>d[i]),income:sum(dept.map(d=>d[i])),expense:expense[i],reservations:reservations[i],capacity:Math.max(capacity[i],reservations[i])}));
}
export const demoHistory=buildDemo();
export const demoPayments=[{name:'Fornecedor demo A',date:'2026-12-09',amount:128000}];
export const demoReceivables=2432000;
export const demoGoals=[{label:'Receita',target:15000000},{label:'Reservas',target:100}];
export function summarize(rows){
 const income=sum(rows.map(r=>r.income)),expense=sum(rows.map(r=>r.expense)),reservations=sum(rows.map(r=>r.reservations)),capacity=sum(rows.map(r=>r.capacity));
 return {income,expense,net:income-expense,reservations,capacity,occupancy:capacity?reservations/capacity:0,departments:DEPARTMENTS.map((d,i)=>({id:d.id,label:d.label,amount:sum(rows.map(r=>r.departments[i]))}))};
}
export function bucket(rows,count){
 if(!rows.length)return [];
 const n=Math.max(1,Math.min(rows.length,Math.floor(count)));
 return Array.from({length:n},(_,i)=>{const chunk=rows.slice(Math.floor(i*rows.length/n),Math.floor((i+1)*rows.length/n));return {date:chunk.at(-1).date,...summarize(chunk)}});
}
export function localToday(now=new Date()){
 const parts=new Intl.DateTimeFormat('en-CA',{timeZone:'America/Fortaleza',year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(now);
 const part=t=>parts.find(p=>p.type===t)?.value;
 return part('year')+'-'+part('month')+'-'+part('day');
}
const dayMs=86400000;
const stamp=s=>Date.parse(s+'T00:00:00Z');
const iso=t=>new Date(t).toISOString().slice(0,10);
export function validDate(s){return typeof s==='string'&&/^\d{4}-\d{2}-\d{2}$/.test(s)&&Number.isFinite(stamp(s))&&iso(stamp(s))===s}
export function range(history,period,custom,today=localToday()){
 const ordered=[...history].sort((a,b)=>a.date.localeCompare(b.date));
 const latest=ordered.at(-1)?.date;
 const days=period==='Hoje'?1:period==='7 dias'?7:period==='90 dias'?90:30;
 const end=period==='Personalizado'?custom?.end:period==='Hoje'?today:latest||today;
 const start=period==='Personalizado'?custom?.start:validDate(end)?iso(stamp(end)-(days-1)*dayMs):'';
 if(!validDate(start)||!validDate(end)||start>end||end>today)return {current:[],previous:[],start:start||'',end:end||'',days:0,complete:false,previousComplete:false};
 const n=Math.round((stamp(end)-stamp(start))/dayMs)+1;
 const previousEnd=iso(stamp(start)-dayMs),previousStart=iso(stamp(start)-n*dayMs);
 const current=ordered.filter(r=>r.date>=start&&r.date<=end),previous=ordered.filter(r=>r.date>=previousStart&&r.date<=previousEnd);
 return {current,previous,start,end,days:n,complete:new Set(current.map(r=>r.date)).size===n,previousComplete:new Set(previous.map(r=>r.date)).size===n};
}
export function change(now,before){return before>0?(now-before)/before*100:null}
