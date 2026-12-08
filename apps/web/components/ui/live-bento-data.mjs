import {reportRange,validateReport} from '../../lib/mary-finance.mjs';
export const periods=[['today','Hoje'],['last7','7D'],['last30','30D'],['last90','90D'],['custom','Personalizado']];
export function selectedRange(p={},fallback='last30',now=new Date()){
 const key=typeof p.period==='string'?p.period:fallback;
 try{if(!periods.some(x=>x[0]===key))throw Error('Invalid period');return {key,range:reportRange(key,p.start,p.end,now),invalid:false};}
 catch{return {key:fallback,range:reportRange(fallback,undefined,undefined,now),invalid:true};}
}
export function bookingCounts(rows){
 if(!Array.isArray(rows))return null;
 const by={};let total=0;
 for(const r of rows){if(!r||typeof r.status!=='string'||!['DRAFT','HELD','PENDING_PAYMENT','CONFIRMED','CHECKED_IN','IN_PROGRESS','COMPLETED','EXPIRED','CANCELLED','NO_SHOW','NEEDS_RECONCILIATION'].includes(r.status))return null;
 const n=typeof r.booking_count==='string'&&/^\d+$/.test(r.booking_count)?Number(r.booking_count):r.booking_count;if(!Number.isSafeInteger(n)||n<0)return null;total+=n;if(!Number.isSafeInteger(total))return null;by[r.status]=(by[r.status]||0)+n;}
 return {total,confirmed:(by.CONFIRMED||0)+(by.CHECKED_IN||0)+(by.IN_PROGRESS||0)+(by.COMPLETED||0),pending:(by.HELD||0)+(by.PENDING_PAYMENT||0),other:total-(by.CONFIRMED||0)-(by.CHECKED_IN||0)-(by.IN_PROGRESS||0)-(by.COMPLETED||0)-(by.HELD||0)-(by.PENDING_PAYMENT||0)};
}
export function ratio(n,d){const a=BigInt(n),b=BigInt(d);return b>0n?Number(a*10000n/b)/10000:null;}
export function cashChart(raw){
 const r=validateReport(raw);
 // Preserve actual dates and exact original values; do not manufacture daily departmental allocations.
 return r.daily.map(x=>({date:x.date,income:x.incoming_minor,expense:x.outgoing_minor}));
}
export function chartHeight(v,max){const n=BigInt(v),m=BigInt(max);return m>0n?Number(n*10000n/m)/100:0;}
export function maxCash(rows){return rows.reduce((max,r)=>[r.income,r.expense].reduce((a,b)=>BigInt(b)>BigInt(a)?b:a,max),'0');}
