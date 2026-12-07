'use server';
import {api} from '../../../lib/api';import {access} from '../../../lib/access';import {revalidatePath} from 'next/cache';import {redirect} from 'next/navigation';
function payload(f:FormData){return {name:String(f.get('name')||''),email:String(f.get('email')||''),phone:String(f.get('phone')||''),department_id:String(f.get('department_id')||'')};}
export async function saveCustomer(f:FormData){await access();const id=String(f.get('id')||'');let ok=false;try{await api(id?'customers/'+encodeURIComponent(id):'customers',{method:id?'PATCH':'POST',body:JSON.stringify(payload(f))});ok=true;}catch{}revalidatePath('/erp/crm');redirect('/erp/crm?'+(ok?'saved=1':'error=1'));}
export async function archiveCustomer(f:FormData){await access();let ok=false;try{await api('customers/'+encodeURIComponent(String(f.get('id')||''))+'/archive',{method:'POST'});ok=true;}catch{}revalidatePath('/erp/crm');redirect('/erp/crm?'+(ok?'saved=1':'error=1'));}
