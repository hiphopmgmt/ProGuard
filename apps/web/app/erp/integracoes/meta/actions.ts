'use server';
import {access} from '../../../../lib/access';
import {revalidatePath} from 'next/cache';import {redirect} from 'next/navigation';
const v=(f:FormData,k:string)=>String(f.get(k)||'').trim();
function id(f:FormData,k:string){const s=v(f,k);if(!/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(s))throw Error('Invalid id');return s;}
function text(f:FormData,k:string,max=400){const s=v(f,k);if(s.length<3||s.length>max)throw Error('Invalid text');return s;}
async function ctx(){const c=await access();if(c.membership?.role!=='admin')throw Error('Access denied');return c;}
function finish(ok:boolean){revalidatePath('/erp/integracoes');revalidatePath('/erp/integracoes/meta');redirect('/erp/integracoes/meta?'+(ok?'saved=1':'error=1'));}
export async function registerAccount(f:FormData){let ok=false;try{const {db}=await ctx();const channel=v(f,'channel'),account=v(f,'account'),recipient=v(f,'recipient');if(!['whatsapp','instagram'].includes(channel)||!/^\d{1,32}$/.test(account)||!/^\d{1,32}$/.test(recipient))throw Error('Invalid account');const r=await db.rpc('admin_register_meta_account',{p_channel:channel,p_account:account,p_recipient:recipient,p_dept:id(f,'department'),p_evidence:text(f,'evidence')});ok=!r.error&&!!r.data;}catch{}finish(ok);}
export async function setAccount(f:FormData){let ok=false;try{const {db}=await ctx();const state=v(f,'state');if(!['disabled','ingress','outbound'].includes(state)||v(f,'confirmed')!=='yes')throw Error('Confirmation required');const r=await db.rpc('admin_set_meta_account',{p_id:id(f,'account_id'),p_ingress:state!=='disabled',p_outbound:state==='outbound',p_evidence:text(f,'evidence')});ok=!r.error&&r.data===true;}catch{}finish(ok);}
export async function registerAsset(f:FormData){let ok=false;try{const {db}=await ctx();const kind=v(f,'kind'),days=Number(v(f,'days'));if(!['template','image','audio','document','video'].includes(kind)||!Number.isSafeInteger(days)||days<1||days>30)throw Error('Invalid asset');const r=await db.rpc('admin_register_meta_asset',{p_account_id:id(f,'account_id'),p_kind:kind,p_ref:v(f,'provider_ref'),p_language:kind==='template'?v(f,'language'):null,p_label:text(f,'label',160),p_evidence:text(f,'evidence'),p_days:days});ok=!r.error&&!!r.data;}catch{}finish(ok);}
export async function setAsset(f:FormData){let ok=false;try{const {db}=await ctx();const state=v(f,'state');if(!['enable','disable'].includes(state)||v(f,'confirmed')!=='yes')throw Error('Confirmation required');const r=await db.rpc('admin_set_meta_asset',{p_id:id(f,'asset_id'),p_active:state==='enable'});ok=!r.error&&r.data===true;}catch{}finish(ok);}
export async function setAutoFAQ(f:FormData){let ok=false;try{const {db}=await ctx();const state=v(f,'state'),days=Number(v(f,'days'));if(!['enable','disable'].includes(state)||v(f,'confirmed')!=='yes'||!Number.isSafeInteger(days)||days<1||days>30)throw Error('Invalid policy');const r=await db.rpc('admin_set_mary_auto_faq',{p_account:id(f,'account_id'),p_knowledge:id(f,'knowledge_id'),p_enabled:state==='enable',p_evidence:text(f,'evidence'),p_days:days});ok=!r.error&&r.data===true;}catch{}finish(ok);}

export async function registerWhatsappGroup(f:FormData){let ok=false;try{const {db}=await ctx();const kind=v(f,'kind'),group=v(f,'group_ref');if(!['operations','customers'].includes(kind)||!/^\d{5,32}(@g\.us)?$/.test(group)||v(f,'confirmed')!=='yes')throw Error('Invalid group');const r=await db.rpc('admin_register_whatsapp_group',{p_account:id(f,'account_id'),p_group:group,p_kind:kind,p_active:v(f,'active')==='yes',p_evidence:text(f,'evidence')});ok=!r.error&&!!r.data;}catch{}finish(ok);}
export async function enablePilotFAQs(f:FormData){
 let ok=false;
 try{
  const {db}=await ctx();const days=Number(v(f,'days'));const ids=f.getAll('knowledge_ids').map(String);
  if(v(f,'confirmed')!=='yes'||!Number.isSafeInteger(days)||days<1||days>30||ids.length<1||ids.length>10||ids.some(s=>! /^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(s))||new Set(ids).size!==ids.length)throw Error('Invalid pilot authorization');
  const r=await db.rpc('admin_enable_mary_pilot_faqs',{p_account:id(f,'account_id'),p_knowledge_ids:ids,p_evidence:text(f,'evidence'),p_days:days});
  ok=!r.error&&r.data===ids.length;
 }catch{}
 finish(ok);
}
