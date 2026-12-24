'use server';

import {revalidatePath} from 'next/cache';
import {access} from '../../../lib/access';

export type Customer={id:string;name:string};
export type Rental={
  id:string;customer:string|null;name:string;starts:string;ends:string;closed:string|null;
  notes:string;amount:number|null;billed:boolean;status:string|null;payments:{date:string;amount:number}[];
};
export type Locker={number:number;revision:string;rentals:Rental[]};
export type Inventory={manage:boolean;finance:boolean;today:string;boxes:Locker[]};
export type Change={number:number;revision:string}&(
  {action:'bill'|'close'}|{action:'save';customer:string;starts:string;ends:string;notes:string;amount:number|null}
);

export async function lockers(change?:Change):Promise<{data?:Inventory;error?:string}>{
  const {db,membership}=await access();
  const denied='Sem permissão para esta operação.';
  if(!membership)return {error:denied};
  const {data,error}=await db.rpc('garage_lockers',{p_change:change??null});
  if(error||data?.boxes?.length!==5){
    const messages:Record<string,string>={
      '42501':denied,'40001':'Outra pessoa alterou este box. Feche e atualize o mapa.',
      '23505':'Locação ou cobrança já registrada. Atualize o mapa.',
      '23514':'Confira o período e o valor. Contratos enviados ao financeiro têm datas e valores fixos.'
    };
    return {error:messages[error?.code??'']??'Não foi possível consultar ou atualizar os boxes. Tente novamente.'};
  }
  if(change?.action==='bill')revalidatePath('/erp/financeiro');
  return {data};
}

export async function findRenters(query:string):Promise<Customer[]>{
  const {db,membership}=await access();
  if(!membership||!['admin','manager'].includes(membership.role)||query.trim().length<2)return [];
  const term=query.trim().slice(0,100).replace(/[\\%_]/g,'');
  if(term.length<2)return [];
  const {data,error}=await db.from('customers').select('id,name').is('archived_at',null)
    .ilike('name','%'+term+'%').order('name').limit(12);
  if(error)throw Error('Customer lookup unavailable');
  return data??[];
}
