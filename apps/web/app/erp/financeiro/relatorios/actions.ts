'use server';
import {access} from '../../../../lib/access';import {dateKey,addDays} from '../../../../lib/mary-finance.mjs';import {revalidatePath} from 'next/cache';import {redirect} from 'next/navigation';
const v=(f:FormData,k:string)=>String(f.get(k)||'').trim();
const id=(f:FormData,k:string)=>{const s=v(f,k);if(!/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(s))throw Error('Invalid ID');return s;};
const note=(f:FormData)=>{const s=v(f,'note');if(s.length<3||s.length>500)throw Error('Invalid note');return s;};
async function ctx(){const c=await access();if(!c.membership||!['admin','finance'].includes(c.membership.role))throw Error('Access denied');return c;}
function finish(ok:boolean){revalidatePath('/erp/financeiro/relatorios');redirect('/erp/financeiro/relatorios?'+(ok?'saved=1':'error=1')+'#fechamentos');}
export async function createClose(f:FormData){let ok=false;try{const {db}=await ctx();const from=dateKey(v(f,'from')),end=dateKey(v(f,'end'));if(!from||!end||end<from)throw Error('Invalid interval');const r=await db.rpc('create_finance_close',{p_dept:id(f,'department'),p_from:from,p_to:addDays(end,1),p_note:note(f)});ok=!r.error&&!!r.data;}catch{}finish(ok);}
export async function reviewClose(f:FormData){let ok=false;try{const {db}=await ctx();const decision=v(f,'decision');if(!['approved','rejected'].includes(decision))throw Error('Invalid decision');const r=await db.rpc('review_finance_close',{p_id:id(f,'close'),p_decision:decision,p_note:note(f)});ok=!r.error&&r.data===true;}catch{}finish(ok);}
