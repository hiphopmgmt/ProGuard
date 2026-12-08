'use server';
import {access} from '../../lib/access';import {revalidatePath} from 'next/cache';import {redirect} from 'next/navigation';
const v=(f:FormData,k:string)=>String(f.get(k)||'').trim();
function id(f:FormData,k:string){const s=v(f,k);if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(s))throw Error('Invalid id');return s;}
function date(f:FormData,k:string){const s=v(f,k);if(!s)return null;if(!/^\d{4}-\d{2}-\d{2}$/.test(s)||!Number.isFinite(Date.parse(s))||new Date(s).toISOString().slice(0,10)!==s)throw Error('Invalid date');return s;}
async function run(rpc:string,args:()=>Record<string,unknown>){const {db,membership}=await access();let ok=false;try{if(!membership||!['admin','manager'].includes(membership.role))throw Error('Denied');const r=await db.rpc(rpc,args());ok=!r.error&&!!r.data;}catch{}revalidatePath('/erp/documentos');redirect('/erp/documentos?'+(ok?'saved=1':'error=1'));}
export async function registerDocument(f:FormData){return run('register_business_document',()=>({p_dept:id(f,'department_id'),p_title:v(f,'title'),p_category:v(f,'category'),p_reference:v(f,'reference'),p_issued:date(f,'issued'),p_expires:date(f,'expires'),p_key:id(f,'key')}));}
export async function reviewDocument(f:FormData){return run('review_business_document',()=>({p_id:id(f,'id'),p_decision:v(f,'decision'),p_note:v(f,'note')}));}
