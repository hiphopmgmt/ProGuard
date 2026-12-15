'use server';
import {access} from '../../../lib/access';
import {redirect} from 'next/navigation';
import {revalidatePath} from 'next/cache';
const uid=(s:string)=>/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(s);
export async function enrollMaryContact(f:FormData){
 const {db,membership}=await access();
 const staff=String(f.get('staff')||''),thread=String(f.get('thread')||''),template=String(f.get('template')||''),consent=String(f.get('consent')||'').trim(),active=f.get('operation')==='enroll';
 let ok=false;
 if(membership?.role==='admin'&&uid(staff)&&f.get('confirmed')==='yes'&&(active?uid(thread)&&(!template||uid(template))&&consent.length>=3&&consent.length<=400:f.get('operation')==='revoke')){
  const r=await db.rpc('mary_proactive_enroll_access',{p_staff:staff,p_thread:active?thread:null,p_template:active&&template?template:null,p_consent:active?consent:'',p_active:active,p_ops_access:active&&f.get('ops_access')==='yes'});
  ok=!r.error&&r.data===true;
 }
 revalidatePath('/erp/autonomia-mary');redirect('/erp/autonomia-mary?'+(ok?'saved=1':'error=1'));
}
export async function registerAdminWhatsapp(f:FormData){
 const {db,membership}=await access();
 const staff=String(f.get('staff')||''),phone=String(f.get('phone')||'').replace(/\D/g,''),evidence=String(f.get('evidence')||'').trim();
 let ok=false;
 if(membership?.role==='admin'&&uid(staff)&&f.get('confirmed')==='yes'&&/^[0-9]{10,15}$/.test(phone)&&evidence.length>=3&&evidence.length<=400){
  const r=await db.rpc('admin_register_mary_admin_phone',{p_user:staff,p_phone:phone,p_evidence:evidence,p_active:f.get('active')==='yes'});
  ok=!r.error&&r.data===true;
 }
 revalidatePath('/erp/autonomia-mary');redirect('/erp/autonomia-mary?'+(ok?'saved=1':'error=1'));
}
