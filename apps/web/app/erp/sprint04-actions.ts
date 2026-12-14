'use server';
import {access} from '../../lib/access';
import {parseLocal} from '../../lib/mary-sales.mjs';
import {redirect} from 'next/navigation';
import {revalidatePath} from 'next/cache';

const operations={
 launch:['vessel_id','thread_id','inbox_id','reviewed_inbox','version','planned_departure','planned_return','occupancy','responsible','destination','fuel','fuel_liters','confirmed'],
 fuel:['vessel_id','version','cycle_id','evidence','meter_liters','confirmed'],
 confirm_onsite:['id','version','evidence','valid_through','confirmed'],
 reschedule:['id','version','start'],
 reschedule_onsite:['id','version','start','reason','confirmed'],
 onsite_collection:['id','version'],
 cancel:['id','version','reason'],
 policy:['service_id','version','payment_method','deposit_bps','max_party','duration_step','max_minutes','horizon_days','quote_minutes','cancellation_minutes','reschedule_minutes','terms_reference','confirmed'],
 shift:['service_id','version','resource_id','starts_at','ends_at','capacity','staffing_ref','confirmed'],
 revoke_shift:['service_id','version','shift_id','confirmed'],
 disable_policy:['service_id','version','confirmed'],
};
const localDates=new Set(['planned_departure','planned_return','start','starts_at','ends_at']);
const value=(form:FormData,key:string)=>String(form.get(key)??'').trim();
export async function runStaffOperation(form:FormData){
 const action=value(form,'action') as keyof typeof operations;
 const route=action==='launch'||action==='fuel'?'/erp/embarcacoes/solicitacoes':
   ['policy','shift','revoke_shift','disable_policy'].includes(action)?'/erp/reservas/politicas-mary':'/erp/reservas/comercial';
 const {db,membership}=await access();
 if(!membership||!Object.hasOwn(operations,action))redirect(route+'?result=error');
 const payload:Record<string,unknown>={};
 for(const field of operations[action]){
   const input=value(form,field);
   if(field==='confirmed')payload[field]=input==='on';
   else if(localDates.has(field))payload[field]=parseLocal(input);
   else if(input)payload[field]=input;
 }
 if(action==='policy'&&payload.payment_method==='pix_onsite')payload.deposit_bps='0';
 const {data,error}=await db.rpc('mary_staff_operation',{p_action:action,p_data:payload,p_key:value(form,'key')});
 revalidatePath(route);
 redirect(route+'?result='+(error||!data?'error':'saved'));
}

export async function runPixOperation(form:FormData){
 const {db,membership}=await access();
 const route='/erp/financeiro/pix';
 const customer=value(form,'customer');
 const link=route+(customer?'?customer='+encodeURIComponent(customer)+'&':'?');
 if(!membership||!['admin','finance'].includes(membership.role))redirect(link+'result=error');
 const approve=value(form,'decision')==='approve';
 const target=value(form,'id');
 const op=value(form,'action');
 const args={
   assign:['mary_receivable_link',{p_customer:customer,p_obligation:target,p_evidence:value(form,'evidence')}],
   verify:['mary_receivable_review',{p_link:target,p_approve:approve}],
   request:['mary_pix_request',{p_customer:customer,p_obligation:target||null,p_due:value(form,'due'),p_key:value(form,'key')}],
   review:['mary_pix_review',{p_charge:target,p_approve:approve}],
   submit:['mary_pix_submit',{p_charge:target}],
   reconcile:['mary_pix_reconcile',{p_charge:target,p_approve:approve,p_note:value(form,'note')}],
 } as const;
 if(!Object.hasOwn(args,op))redirect(link+'result=error');
 const [rpc,parameters]=args[op as keyof typeof args];
 const {data,error}=await db.rpc(rpc,parameters);
 revalidatePath(route);
 redirect(link+'result='+(error||!data?'error':'saved'));
}
