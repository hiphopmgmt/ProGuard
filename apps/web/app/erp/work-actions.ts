'use server';
import {access} from '../../lib/access';import {redirect} from 'next/navigation';import {revalidatePath} from 'next/cache';
const v=(f:FormData,k:string)=>String(f.get(k)||'').trim();
function id(f:FormData,k:string){const s=v(f,k);if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(s))throw Error('Invalid id');return s;}
function time(f:FormData,k:string){const s=v(f,k);if(!s)return null;if(!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/.test(s))throw Error('Invalid date');const d=new Date(s+':00-03:00');if(!Number.isFinite(d.valueOf())||new Date(d.valueOf()-10800000).toISOString().slice(0,16)!==s)throw Error('Invalid date');return d.toISOString();}
async function run(rpc:string,args:()=>Record<string,unknown>){const {db,membership}=await access();let ok=false;try{if(!membership||!['admin','manager','operator'].includes(membership.role))throw Error('Denied');const r=await db.rpc(rpc,args());ok=!r.error&&!!r.data;}catch{}revalidatePath('/erp/ordens');redirect('/erp/ordens?'+(ok?'saved=1':'error=1'));}
export async function createWorkOrder(f:FormData){return run('create_work_order',()=>({p_dept:id(f,'department_id'),p_customer:v(f,'customer_id')?id(f,'customer_id'):null,p_asset:v(f,'asset_id')?id(f,'asset_id'):null,p_title:v(f,'title'),p_description:v(f,'description'),p_priority:v(f,'priority'),p_due:time(f,'due_at'),p_key:id(f,'key')}));}
export async function advanceWorkOrder(f:FormData){return run('advance_work_order',()=>({p_id:id(f,'id'),p_version:Number(v(f,'version')),p_event:v(f,'event'),p_note:v(f,'note')}));}
