'use server';
import {access} from '../../../../lib/access';
import {parseLocal,intBetween} from '../../../../lib/mary-sales.mjs';
import {revalidatePath} from 'next/cache';import {redirect} from 'next/navigation';
const val=(f:FormData,k:string)=>String(f.get(k)||'').trim();
const uuid=(v:string)=>/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(v);
function id(f:FormData,k:string){const v=val(f,k);if(!uuid(v))throw Error('Invalid id');return v;}
function date(f:FormData,k:string){const v=parseLocal(val(f,k));if(!v)throw Error('Invalid date');return v;}
function text(f:FormData,k:string,max:number){const v=val(f,k);if(v.length<3||v.length>max)throw Error('Invalid text');return v;}
async function context(manager=false){const c=await access();if(!c.membership||!(manager?['admin','manager']:['admin','manager','operator']).includes(c.membership.role))throw Error('Access denied');return c;}
function finish(ok:boolean,policy=false){revalidatePath('/erp/reservas');revalidatePath('/erp/reservas/comercial');revalidatePath('/erp/catalogo');redirect('/erp/reservas/comercial?'+(ok?'saved=1':'error=1')+(policy?'#politicas':''));}
export async function savePolicy(f:FormData){let ok=false;try{const {db}=await context(true);const r=await db.rpc('manage_mary_sales_policy',{p_service:id(f,'service'),p_enabled:val(f,'enabled')==='yes',p_deposit:intBetween(val(f,'deposit'),1,10000),p_party:intBetween(val(f,'max_party'),1,500),p_step:intBetween(val(f,'step'),1,1440),p_max:intBetween(val(f,'max_minutes'),1,43200),p_horizon:intBetween(val(f,'horizon'),1,365),p_quote:intBetween(val(f,'quote_minutes'),5,120),p_terms:text(f,'terms',400)});ok=!r.error&&!!r.data;}catch{}finish(ok,true);}
export async function createQuote(f:FormData){let ok=false;try{const {db}=await context();const thread=val(f,'thread');if(thread&&!uuid(thread))throw Error('Invalid thread');const r=await db.rpc('create_mary_quote',{p_customer:id(f,'customer'),p_service:id(f,'service'),p_resource:id(f,'resource'),p_start:date(f,'start'),p_end:date(f,'end'),p_party:intBetween(val(f,'party'),1,500),p_thread:thread||null,p_key:id(f,'key')});ok=!r.error&&!!r.data;}catch{}finish(ok);}
export async function convertQuote(f:FormData){let ok=false;try{const {db}=await context();if(val(f,'confirmed')!=='yes')throw Error('Acceptance required');const r=await db.rpc('convert_mary_quote',{p_id:id(f,'quote'),p_evidence:text(f,'evidence',160)});ok=!r.error&&!!r.data;}catch{}finish(ok);}
export async function approveQuoteTerms(f:FormData){let ok=false;try{const {db}=await context(true);const r=await db.rpc('approve_mary_quote_terms',{p_id:id(f,'quote')});ok=!r.error&&!!r.data;}catch{}finish(ok);}
export async function withdrawQuote(f:FormData){let ok=false;try{const {db}=await context();const r=await db.rpc('withdraw_mary_quote',{p_id:id(f,'quote')});ok=!r.error&&r.data===true;}catch{}finish(ok);}
