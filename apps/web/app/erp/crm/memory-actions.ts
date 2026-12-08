'use server';
import {access} from '../../../lib/access';
import {revalidatePath} from 'next/cache';import {redirect} from 'next/navigation';
import {preferenceInput} from '../../../lib/mary-customer.mjs';
const val=(f:FormData,k:string)=>String(f.get(k)||'').trim();
const uuid=(v:string)=>/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(v);
function id(f:FormData,k:string){const v=val(f,k);if(!uuid(v))throw Error('Invalid id');return v;}
function evidence(f:FormData){const v=val(f,'evidence');if(v.length<3||v.length>160)throw Error('Invalid evidence');return v;}
async function ctx(){const c=await access();if(!c.membership||!['admin','manager','operator'].includes(c.membership.role))throw Error('Access denied');return c;}
function finish(path:string,ok:boolean){revalidatePath(path);revalidatePath('/erp/inbox');redirect(path+'?'+(ok?'saved=1':'error=1'));}
function profilePath(f:FormData){const v=val(f,'customer');return uuid(v)?'/erp/crm/'+v:'/erp/crm';}
export async function saveMemory(f:FormData){let ok=false;try{const {db}=await ctx();const customer=id(f,'customer'),field=val(f,'field'),days=Number(val(f,'days')||90);const value=val(f,'operation')==='remove'?null:preferenceInput(field,val(f,'value'),days);const r=await db.rpc('mary_memory_write',{p_customer:customer,p_field:field,p_value:value,p_evidence:evidence(f),p_days:days});ok=!r.error&&r.data===true;}catch{}finish(profilePath(f),ok);}
export async function saveConsent(f:FormData){let ok=false;try{const {db}=await ctx();const r=await db.rpc('mary_consent_write',{p_customer:id(f,'customer'),p_channel:val(f,'channel'),p_purpose:val(f,'purpose'),p_status:val(f,'status'),p_evidence:evidence(f),p_version:val(f,'notice_version'),p_source:val(f,'source'),p_days:Number(val(f,'days')||90)});ok=!r.error&&r.data===true;}catch{}finish(profilePath(f),ok);}
export async function requestPrivacy(f:FormData){let ok=false;try{const {db}=await ctx();const r=await db.rpc('mary_privacy_request',{p_customer:id(f,'customer'),p_kind:val(f,'kind'),p_evidence:evidence(f)});ok=!r.error&&!!r.data;}catch{}finish(profilePath(f),ok);}
export async function reviewPrivacy(f:FormData){let ok=false;try{const {db}=await ctx();const r=await db.rpc('mary_review_privacy',{p_id:id(f,'request')});ok=!r.error&&r.data===true;}catch{}finish(profilePath(f),ok);}
export async function saveNote(f:FormData){let ok=false;try{const {db}=await ctx();const body=val(f,'body');if(!body||body.length>4000)throw Error('Invalid note');const r=await db.from('crm_notes').insert({customer_id:id(f,'customer'),body}).select('id').single();ok=!r.error&&!!r.data;}catch{}finish(profilePath(f),ok);}
export async function linkIdentity(f:FormData){let ok=false;const thread=val(f,'thread');try{const {db}=await ctx();const action=val(f,'action');const customer=['propose','verify','reject'].includes(action)?id(f,'customer'):null;const r=await db.rpc('mary_link_customer',{p_thread:id(f,'thread'),p_customer:customer,p_action:action,p_evidence:evidence(f)});ok=!r.error&&!!r.data;}catch{}finish(uuid(thread)?'/erp/inbox/identity/'+thread:'/erp/inbox',ok);}
