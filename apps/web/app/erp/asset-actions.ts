'use server';
import {access} from '../../lib/access';import {redirect} from 'next/navigation';import {revalidatePath} from 'next/cache';
const v=(f:FormData,k:string)=>String(f.get(k)||'').trim();
function id(f:FormData,k:string){const s=v(f,k);if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(s))throw Error('Invalid id');return s;}
function text(f:FormData,k:string,max=160){const s=v(f,k);if(s.length<2||s.length>max)throw Error('Invalid text');return s;}
function time(f:FormData,k:string){const s=v(f,k);if(!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/.test(s))throw Error('Invalid date');const d=new Date(s+':00-03:00');if(!Number.isFinite(d.valueOf())||new Date(d.valueOf()-10800000).toISOString().slice(0,16)!==s)throw Error('Invalid date');return d.toISOString();}
async function run(path:string,rpc:string,args:()=>Record<string,unknown>){const {db,membership}=await access();let ok=false;try{if(!membership||!['admin','manager'].includes(membership.role))throw Error('Denied');const r=await db.rpc(rpc,args());ok=!r.error&&!!r.data;}catch{}revalidatePath(path);redirect(path+'?'+(ok?'saved=1':'error=1'));}
export async function registerAsset(f:FormData){return run('/erp/patrimonio','register_asset',()=>({p_dept:id(f,'department_id'),p_code:text(f,'code',40),p_name:text(f,'name'),p_category:v(f,'category'),p_resource:v(f,'resource_id')?id(f,'resource_id'):null}));}
export async function scheduleMaintenance(f:FormData){return run('/erp/manutencao','schedule_maintenance',()=>({p_asset:id(f,'asset_id'),p_title:text(f,'title'),p_kind:v(f,'kind'),p_priority:v(f,'priority'),p_start:time(f,'start'),p_end:time(f,'end'),p_key:id(f,'key')}));}
export async function advanceMaintenance(f:FormData){return run('/erp/manutencao','advance_maintenance',()=>({p_id:id(f,'id'),p_event:v(f,'event'),p_note:text(f,'note',1000)}));}
