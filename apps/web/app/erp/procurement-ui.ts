import {access} from '../../lib/access';
import {scopedDepartments} from './operational-ui';
export async function procurementContext(){const c=await access();const m=c.membership;if(!m||!['admin','manager','operator','finance'].includes(m.role))return null;const manage=['admin','manager'].includes(m.role);const depts=manage?await scopedDepartments(c.db,m):[];return {...c,membership:m,manage,depts};}
export type Supplier={id:string;department_id:string;name:string;tax_id:string|null;contact:string|null;active:boolean};
export type Item={id:string;department_id:string;sku:string;name:string;unit:string;minimum_stock:number;stock:number;active:boolean};
export type Order={id:string;supplier_id:string;item_id:string;quantity:number;unit_minor:number;total_minor:number;received_quantity:number;status:string;created_by:string};
export const statusLabels:Record<string,string>={pending:'Pendente',approved:'Aprovado',partially_received:'Recebimento parcial',received:'Recebido',rejected:'Rejeitado',cancelled:'Cancelado'};
export const movementLabels:Record<string,string>={opening:'Saldo inicial',issue:'Saída',adjustment_in:'Ajuste de entrada',adjustment_out:'Ajuste de saída',purchase_receipt:'Recebimento de compra'};
export type Status={saved?:string;error?:string};
