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


export async function configureNotificationRoute(f:FormData){
 const {db,membership}=await access();
 const staff=String(f.get('staff')||''),dept=String(f.get('department')||''),kind=String(f.get('kind')||''),evidence=String(f.get('evidence')||'').trim(),operation=String(f.get('operation')||'');
 const rawMinutes=String(f.get('ack_minutes')||'');const minutes=rawMinutes===''?null:Number(rawMinutes);
 let ok=false;
 if((minutes===null||Number.isInteger(minutes)&&minutes>=5&&minutes<=25)&&membership?.role==='admin'&&uid(staff)&&uid(dept)&&/^[a-z_]{3,50}$/.test(kind)&&['enable','disable'].includes(operation)&&f.get('confirmed')==='yes'&&evidence.length>=3&&evidence.length<=400){
  const r=await db.rpc('mary_notification_route_set',{p_staff:staff,p_dept:dept,p_kind:kind,p_enabled:operation==='enable',p_evidence:evidence,p_ack_minutes:minutes});
  ok=!r.error&&r.data===true;
 }
 revalidatePath('/erp/autonomia-mary');redirect('/erp/autonomia-mary?'+(ok?'saved=1':'error=1'));
}
export async function acknowledgeNotification(f:FormData){
 const {db,membership}=await access();
 const id=String(f.get('job')||'');let ok=false;
 if(membership&&uid(id)){const r=await db.rpc('mary_notification_acknowledge',{p_job:id});ok=!r.error&&r.data===true;}
 revalidatePath('/erp/autonomia-mary');redirect('/erp/autonomia-mary?'+(ok?'saved=1':'error=1'));
}


export async function saveNotificationPreferences(f:FormData){
 const {db,membership}=await access();
 const mode=String(f.get('quiet_mode')||''),start=String(f.get('quiet_start')||''),end=String(f.get('quiet_end')||'');
 const time=(s:string)=>/^([01][0-9]|2[0-3]):[0-5][0-9]$/.test(s);
 let ok=false;
 if(membership&&(mode==='off'||mode==='on'&&time(start)&&time(end)&&start!==end)){
  const r=await db.rpc('mary_notification_preferences_set',{p_start:mode==='off'?null:start,p_end:mode==='off'?null:end});
  ok=!r.error&&r.data===true;
 }
 revalidatePath('/erp/autonomia-mary');redirect('/erp/autonomia-mary?'+(ok?'saved=1':'error=1'));
}


export async function configureOwnerNotice(f:FormData){
 const {db,membership}=await access();
 const vessel=String(f.get('vessel')||''),link=String(f.get('link')||''),kind=String(f.get('kind')||''),operation=String(f.get('operation')||''),evidence=String(f.get('evidence')||'').trim();
 let ok=false;
 if(membership?.role==='admin'&&uid(vessel)&&['enable','disable'].includes(operation)&&(operation==='disable'||uid(link))&&['nautical_launch_requested','nautical_preparing','nautical_ready','nautical_departed','nautical_ascent','nautical_returned'].includes(kind)&&evidence.length>=3&&evidence.length<=160&&f.get('confirmed')==='yes'){
  const r=await db.rpc('mary_owner_notice_route_set',{p_vessel:vessel,p_kind:kind,p_link:operation==='enable'?link:null,p_enabled:operation==='enable',p_evidence:evidence});
  ok=!r.error&&r.data===true;
 }
 revalidatePath('/erp/autonomia-mary');redirect('/erp/autonomia-mary?'+(ok?'saved=1':'error=1'));
}
