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
  files:{id:string;filename:string;kind:string}[]|null;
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
      '23514':'Versão desatualizada. Atualize o mapa antes de mover.',
      '40001':'A embarcação mudou. Atualize o mapa e confira a vaga.',
      '02000':'A vaga não existe mais. Atualize o mapa.',
      '22023':'Confira o tipo, as medidas, o reboque e os limites cadastrados da vaga.'
    };
    return {ok:false,message:messages[error?.code??'']??'Alteração não confirmada. Atualize o mapa e tente novamente.'};
  }
  revalidatePath('/erp/garagem');
  revalidatePath('/erp/embarcacoes');
  return {ok:true,message:'rules' in change?'Configuração salva.':'Vaga atualizada.'};
}

export type Statement = {today:string;entries:{id:string;description:string;direction:'receivable'|'payable';amount:number;due:string|null;payments:{date:string;amount:number}[]}[]};
export async function vesselStatement(id:string):Promise<Statement|null>{
  const {db,membership}=await access();
  if(!membership || !/^[a-f0-9-]{36}$/i.test(id))return null;
  const {data,error}=await db.rpc('vessel_statement',{p_vessel:id});
  if(error)throw Error('Statement unavailable');
  return data;
}
