'use server';
import {access} from '../../lib/access';
import {redirect} from 'next/navigation';
import {revalidatePath} from 'next/cache';
const val=(f:FormData,k:string)=>String(f.get(k)||'').trim();
function id(f:FormData,k:string){const v=val(f,k);if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(v))throw Error('Invalid identifier');return v;}
function num(f:FormData,k:string,min=1,max=1000000){const v=val(f,k);if(!/^\d{1,9}$/.test(v)||Number(v)<min||Number(v)>max)throw Error('Invalid quantity');return Number(v);}
function txt(f:FormData,k:string,max=500){const v=val(f,k);if(v.length<2||v.length>max)throw Error('Invalid text');return v;}
function money(f:FormData){const v=val(f,'unit_price').replace(',','.');if(!/^\d{1,10}(\.\d{1,2})?$/.test(v))throw Error('Invalid price');const [a,b='']=v.split('.');const n=Number(a)*100+Number(b.padEnd(2,'0'));if(!Number.isSafeInteger(n)||n<1||n>1000000000000)throw Error('Invalid price');return n;}
async function run(f:FormData,path:string,rpc:string,params:()=>Record<string,unknown>,roles:string[]){const {db,membership}=await access();let ok=false;try{if(!membership||!roles.includes(membership.role))throw Error('Access denied');const r=await db.rpc(rpc,params());ok=!r.error&&!!r.data;}catch{}revalidatePath(path);redirect(path+'?'+(ok?'saved=1':'error=1'));}
const managers=['admin','manager'];
export async function supplierAction(f:FormData){return run(f,'/erp/fornecedores','procurement_master',()=>val(f,'operation')==='supplier_active'?{p_operation:'supplier_active',p_data:{id:id(f,'id'),active:val(f,'active')==='true'}}:{p_operation:'supplier',p_data:{department_id:id(f,'department_id'),name:txt(f,'name',160),tax_id:val(f,'tax_id').replace(/[.\-/\s]/g,''),contact:val(f,'contact').slice(0,254)}},managers);}
export async function itemAction(f:FormData){return run(f,'/erp/estoque','procurement_master',()=>val(f,'operation')==='item_minimum'?{p_operation:'item_minimum',p_data:{id:id(f,'id'),minimum_stock:num(f,'minimum_stock',0,100000000)}}:{p_operation:'item',p_data:{department_id:id(f,'department_id'),name:txt(f,'name',160),sku:txt(f,'sku',40),unit:val(f,'unit'),minimum_stock:num(f,'minimum_stock',0,100000000)}},managers);}
export async function purchaseAction(f:FormData){return run(f,'/erp/compras','request_purchase',()=>({p_supplier:id(f,'supplier_id'),p_item:id(f,'item_id'),p_quantity:num(f,'quantity'),p_unit_minor:money(f),p_key:id(f,'key')}),['admin','manager','operator']);}
export async function purchaseReview(f:FormData){return run(f,'/erp/compras','review_purchase',()=>({p_id:id(f,'id'),p_decision:val(f,'decision'),p_reason:txt(f,'reason')}),managers);}
export async function purchaseReceipt(f:FormData){return run(f,'/erp/compras','receive_purchase',()=>({p_id:id(f,'id'),p_quantity:num(f,'quantity'),p_reference:txt(f,'reference'),p_key:id(f,'key')}),managers);}
export async function inventoryMovement(f:FormData){return run(f,'/erp/estoque','move_inventory',()=>({p_item:id(f,'item_id'),p_kind:val(f,'kind'),p_quantity:num(f,'quantity'),p_reference:txt(f,'reference'),p_key:id(f,'key')}),managers);}
