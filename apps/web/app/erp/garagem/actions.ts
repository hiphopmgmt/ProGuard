'use server';

import {revalidatePath} from 'next/cache';
import {access} from '../../../lib/access';
import type {Rules} from './data';

export type Detail={
  id:string; version:number; owner_id:string; department:string;
  technical_profile:Record<string,string|number>; notes:string; capacity:number|null;
  fuel_liters:number|null; last_launch:string|null; last_ascent:string|null;
  engine_interval_days:number|null; fuel_warning_percent:number|null;
  responsible:string|null; occupancy:number|null; destination:string|null;
  actual_departure:string|null; actual_return:string|null;
  files:{id:string;filename:string;kind:string}[];
  history:{operation:string;next_stage:string|null;evidence:string;created_at:string}[];
};

export async function garageDetail(id:string):Promise<Detail|null>{
  const {db,membership}=await access();
  if(!membership || membership.role==='finance')return null;
  const {data,error}=await db.rpc('garage_detail',{p_vessel:id});
  return !error && data?.id===id ? data : null;
}

export async function saveSpace(change:{code:string;key:string} & ({rules:Rules}|{vessel:string;version:number})){
  const {db,membership}=await access();
  const denied={ok:false,message:'Sem permissão para esta operação.'};
  if(!membership || membership.role==='finance' || ('rules' in change && membership.role==='operator'))return denied;
  const args={p_code:change.code,p_key:change.key};
  const {data,error}='rules' in change
    ? await db.rpc('garage_configure',{...args,p_rules:change.rules})
    : await db.rpc('garage_move',{...args,p_vessel:change.vessel,p_version:change.version});
  if(error?.code==='42501')return denied;
  if(error || data!==true){
    const messages:Record<string,string>={
      '23505':'Vaga já ocupada ou operação duplicada.',
      '23514':'Confira os limites da vaga, o tipo, o reboque e as medidas da ficha.',
      '40001':'A embarcação mudou. Atualize o mapa e confira a vaga.',
      '22023':'Confira os dados informados e a vaga de destino.'
    };
    return {ok:false,message:messages[error?.code??'']??'Alteração não confirmada. Atualize o mapa e tente novamente.'};
  }
  revalidatePath('/erp/garagem');
  revalidatePath('/erp/embarcacoes');
  return {ok:true,message:'rules' in change?'Configuração salva.':'Vaga atualizada.'};
}
