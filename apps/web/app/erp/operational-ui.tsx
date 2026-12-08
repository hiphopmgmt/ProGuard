import {access} from '../../lib/access';
export type Department={id:string;name:string};
export async function scopedDepartments(db:Awaited<ReturnType<typeof access>>['db'],membership:{department_id:string|null;role:string}):Promise<Department[]>{const r=await db.from('departments').select('id,name').order('name');if(r.error)throw Error('Departments unavailable');return r.data?.length?r.data:membership.role==='finance'&&membership.department_id?[{id:membership.department_id,name:'Seu departamento'}]:[];}
export function Departments({rows}:{rows:Department[]}){return <label>Departamento<select name="department_id" required defaultValue=""><option value="" disabled>Selecionar</option>{rows.map(d=><option value={d.id} key={d.id}>{d.name}</option>)}</select></label>}
export function Result({status}:{status:{saved?:string;error?:string}}){return <>{status.saved&&<p role="status">Alteração registrada.</p>}{status.error&&<p role="alert">Não foi possível registrar a alteração. Verifique os dados, permissões e estado do registro.</p>}</>}
export const money=(minor:number|string)=>{const n=Number(minor);return Number.isSafeInteger(n)?(n/100).toLocaleString('pt-BR',{style:'currency',currency:'BRL'}):'Valor indisponível';};
export const displayTime=(s:string|null)=>s?new Date(s).toLocaleString('pt-BR',{timeZone:'America/Fortaleza'}):'—';
