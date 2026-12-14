'use server';
import {access} from '../../../../lib/access';
import {revalidatePath} from 'next/cache';
const val=(f:FormData,k:string)=>String(f.get(k)??'').trim();
const opt=(f:FormData,k:string)=>val(f,k)||null;
const uid=(s:string)=>/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(s);
export async function insightAction(f:FormData):Promise<{ok:boolean;message:string}>{
 try{
 const {db,membership}=await access();if(!membership)return {ok:false,message:'Acesso restrito.'};
 const op=val(f,'operation');let r;
 if(op==='pilot'){
  if(!uid(val(f,'department'))||!uid(val(f,'key')))throw Error('Referência inválida.');
  r=await db.rpc('nautical_pilot_create',{p_department:val(f,'department'),p_name:val(f,'name'),p_role:val(f,'role'),p_key:val(f,'key')});
 }else if(op==='credential'){
  const p=val(f,'pilot'),version=Number(val(f,'version'));if(!uid(p)||!Number.isSafeInteger(version)||version<0)throw Error('Referência inválida.');
  r=await db.rpc('nautical_credential_save',{p_pilot:p,p_kind:val(f,'kind'),p_category:val(f,'category'),p_number:opt(f,'number'),p_issuer:opt(f,'issuer'),p_issue:opt(f,'issue'),p_expiry:opt(f,'expiry'),p_status:val(f,'expiry_status'),p_evidence:val(f,'evidence'),p_version:version});
 }else if(op==='assign'){
  if(!uid(val(f,'vessel'))||!uid(val(f,'pilot')))throw Error('Referência inválida.');
  r=await db.rpc('nautical_assign_pilot',{p_vessel:val(f,'vessel'),p_pilot:val(f,'pilot'),p_version:Number(val(f,'version'))});
 }else throw Error('Operação não permitida.');
 if(r.error||!r.data)return {ok:false,message:'Registro não confirmado. Confira permissões, dados e versão atual.'};
 revalidatePath('/erp/embarcacoes');revalidatePath('/erp/embarcacoes/insights');return {ok:true,message:'Registro confirmado.'};
 }catch{return {ok:false,message:'Não foi possível concluir. Confira os dados.'};}
}
