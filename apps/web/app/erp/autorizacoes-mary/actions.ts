'use server';
import {access} from '../../../lib/access';
import {redirect} from 'next/navigation';
import {revalidatePath} from 'next/cache';
export async function decideMaryAction(f:FormData){
 const {db,membership}=await access();let state='denied';
 const id=String(f.get('id')||''),fingerprint=String(f.get('fingerprint')||''),decision=String(f.get('decision')||''),note=String(f.get('note')||'').trim();
 if(membership?.role==='admin'&&/^[0-9a-f-]{36}$/i.test(id)&&/^[0-9a-f]{64}$/.test(fingerprint)&&['approve','reject'].includes(decision)&&note.length>=3&&note.length<=500&&f.get('confirmed')==='yes'){
  const r=await db.rpc('mary_decide_action',{p_id:id,p_fingerprint:fingerprint,p_decision:decision,p_note:note});
  state=!r.error&&['executed','rejected','failed','expired'].includes(r.data?.state)?r.data.state:'denied';
 }
 revalidatePath('/erp/autorizacoes-mary');redirect('/erp/autorizacoes-mary?status='+state);
}
