'use server';
import {inspectBytes} from '../../../lib/nautical-sheet.mjs';
import {access} from '../../../lib/access';
import {revalidatePath} from 'next/cache';
import {normalizeCategory,normalizeKind,parseChecklist,parseSnapshot,type CareSnapshot,type Checklist} from './care-model';
const uuid = (value: string) => /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value);
type Fail = {ok:false; message:string};
type Ok = {ok:true; replayed:boolean};
export type CareRead = {ok:true; data:CareSnapshot} | Fail;
export type CareWrite = Ok | Fail;
export type CareChecklist = {ok:true; data:Checklist} | Fail;
function mapError(error: {code?: string; message?: string} | null, fallback: string) {
 const code = error?.code || '';
 const message = error?.message || '';
 const text = code+' '+message;
 if (/Reference conflict|23505/i.test(text)) return 'Esta confirmação já foi usada com outros dados. Atualize a tela e tente de novo. Nada foi gravado.';
 if (/Version conflict/i.test(text)) return 'O registro mudou. Atualize e repita a operação. Nada foi gravado.';
 if (/Rate limit/i.test(text)) return 'Muitas operações seguidas. Espere um minuto e reenvie a mesma confirmação. Nada foi gravado.';
 if (/Engine test confirmation required/i.test(text)) return 'O giro do motor exige confirmação explícita. Nada foi gravado.';
 if (/Evidence required/i.test(text)) return 'Descreva a evidência do giro, de 3 a 500 caracteres. Nada foi gravado.';
 if (/One nautical change per vessel/i.test(text)) return 'Conclua um giro ou um abastecimento por embarcação de cada vez. Nada foi gravado.';
 if (/Assignee ineligible/i.test(text)) return 'Esse colaborador não pode receber serviço nestas embarcações. Nada foi gravado.';
 if (/Duplicate vessel/i.test(text)) return 'Há embarcação repetida na seleção. Nada foi gravado.';
 if (/Department mismatch/i.test(text)) return 'O departamento de uma embarcação mudou. Atualize a seleção. Nada foi gravado.';
 if (/Catalog access denied/i.test(text)) return 'Cancelar a ordem de serviço exige um gestor do departamento. Nada foi gravado.';
 if (/Work description required/i.test(text)) return 'Descreva o serviço com pelo menos 2 caracteres. Nada foi gravado.';
 if (/Invalid schedule/i.test(text)) return 'Confira data e prazo. O agendamento fica entre agora e um ano. Nada foi gravado.';
 if (/Inspection photo rejected/i.test(text)) return 'Use uma foto JPEG ou PNG de até 350 KB. Nada foi gravado.';
 if (/Batch limit/i.test(text)) return 'Selecione no máximo 20 embarcações. Nada foi gravado.';
 if (/Invalid transition/i.test(text)) return 'A etapa não permite essa ação. Nada foi gravado.';
 if (/Access denied|42501/i.test(text)) return 'Sem permissão para uma ou mais embarcações. Nada foi gravado.';
 if (/22023|Invalid care request/i.test(text)) return 'Confira os dados informados. Nada foi gravado.';
 return fallback;
}
async function session() {
 const {db,membership} = await access();
 if (!membership || !['admin','manager','operator'].includes(membership.role)) return {db,ok:false as const};
 return {db,ok:true as const};
}
function timestamp(value: string) {
 if (!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/.test(value)) throw Error('Horário inválido. Use data e hora.');
 const date = new Date(value+':00-03:00');
 if (!Number.isFinite(date.valueOf()) || new Date(date.valueOf()-10800000).toISOString().slice(0,16) !== value) throw Error('Horário inválido. Use data e hora.');
 const when = date.getTime();
 if (when < Date.now()-5*60*1000 || when > Date.now()+366*24*60*60*1000) throw Error('Confira data e prazo. O agendamento fica entre agora e um ano.');
 return date.toISOString();
}
function cleanNote(value: string, max: number) {
 const note = value.replace(/\r\n/g,'\n').trim();
 if (note.length > max) throw Error('O texto passa de '+max+' caracteres.');
 if (/[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]/.test(note)) throw Error('O texto tem caracteres inválidos.');
 return note;
}
function rpcBody(data: unknown) {
 if (!data || typeof data !== 'object') return null;
 return data as {count?: unknown; replayed?: unknown; id?: unknown};
}
export async function garageCareRead(vessels: {id:string;department_id:string}[]): Promise<CareRead> {
 try {
  const gate = await session();
  if (!gate.ok) return {ok:false, message:'Acesso restrito.'};
  const ids = [...new Set(vessels.map(vessel => vessel.id))];
  if (!ids.length || ids.length > 20 || ids.some(id => !uuid(id))) return {ok:false, message:'Seleção inválida.'};
  const result = await gate.db.rpc('garage_care_read', {p_vessels:ids});
  const data = parseSnapshot(result.data);
  if (result.error || !data) return {ok:false, message:mapError(result.error, 'Não foi possível carregar os cuidados.')};
  return {ok:true, data};
 } catch (error) {
  return {ok:false, message:error instanceof Error ? error.message : 'Não foi possível carregar os cuidados.'};
 }
}
export async function garageCareSchedule(input: {
 key:string; kind:string; vessels:{id:string;department_id:string}[]; scheduled_for:string; due_at:string;
 assignee_id:string; note:string; priority:string; title:string; category:string;
}): Promise<CareWrite> {
 try {
  const gate = await session();
  if (!gate.ok) return {ok:false, message:'Acesso restrito.'};
  const kind = normalizeKind(input.kind);
  if (!kind || !uuid(input.key)) throw Error('Confira o tipo e a confirmação.');
  if (!input.vessels.length || input.vessels.length > 20) throw Error('Selecione no máximo 20 embarcações.');
  const seen = new Set<string>();
  const vessels = input.vessels.map(vessel => {
   if (!uuid(vessel.id) || !uuid(vessel.department_id) || seen.has(vessel.id)) throw Error('Há embarcação repetida ou sem identificação.');
   seen.add(vessel.id);
   return {id:vessel.id, department_id:vessel.department_id};
  });
  const scheduled = timestamp(input.scheduled_for);
  const due = input.due_at ? timestamp(input.due_at) : null;
  if (due && Date.parse(due) < Date.parse(scheduled)) throw Error('O prazo não pode ser anterior ao agendamento.');
  const note = cleanNote(input.note, 1000);
  if (kind === 'work' && note.length < 2) throw Error('Descreva o serviço com pelo menos 2 caracteres.');
  const priority = input.priority || 'normal';
  if (!['low','normal','high','critical'].includes(priority)) throw Error('Prioridade inválida.');
  const title = cleanNote(input.title, 160);
  const category = input.category ? normalizeCategory(input.category) : null;
  if (input.category && !category) throw Error('Categoria de inspeção inválida.');
  if (category && kind !== 'inspection') throw Error('A categoria vale só para inspeção.');
  if (input.assignee_id && !uuid(input.assignee_id)) throw Error('Responsável inválido.');
  const payload = {
   kind, vessels, scheduled_for:scheduled, due_at:due, assignee_id:input.assignee_id || null,
   note, priority, title:title || null, category
  };
  const result = await gate.db.rpc('garage_care_schedule', {p_key:input.key, p_data:payload});
  const row = rpcBody(result.data);
  if (result.error || !row || typeof row.count !== 'number' || row.count < 1) {
   return {ok:false, message:mapError(result.error, 'Não foi possível agendar. Nada foi gravado.')};
  }
  revalidatePath('/erp/garagem');
  revalidatePath('/erp/embarcacoes');
  return {ok:true, replayed:row.replayed === true};
 } catch (error) {
  return {ok:false, message:error instanceof Error ? error.message : 'Não foi possível agendar. Nada foi gravado.'};
 }
}
export async function garageCareAssign(input: {key:string; assignee_id:string; jobs:{id:string;version:number}[]}): Promise<CareWrite> {
 try {
  const gate = await session();
  if (!gate.ok) return {ok:false, message:'Acesso restrito.'};
  if (!uuid(input.key) || !uuid(input.assignee_id) || !input.jobs.length || input.jobs.length > 20) throw Error('Confira o responsável e os itens marcados.');
  const seen = new Set<string>();
  const jobs = input.jobs.map(job => {
   if (!uuid(job.id) || !Number.isSafeInteger(job.version) || job.version < 1 || seen.has(job.id)) throw Error('Item inválido na atribuição.');
   seen.add(job.id);
   return {id:job.id, version:job.version};
  });
  const result = await gate.db.rpc('garage_care_assign', {p_key:input.key, p_data:{assignee_id:input.assignee_id, jobs}});
  const row = rpcBody(result.data);
  if (result.error || !row || typeof row.count !== 'number' || row.count < 1) {
   return {ok:false, message:mapError(result.error, 'Não foi possível atribuir. Nada foi gravado.')};
  }
  revalidatePath('/erp/garagem');
  return {ok:true, replayed:row.replayed === true};
 } catch (error) {
  return {ok:false, message:error instanceof Error ? error.message : 'Não foi possível atribuir. Nada foi gravado.'};
 }
}
export async function garageCareTransition(input: {
 key:string; event:'start'|'complete'|'cancel'; note:string; confirmed:boolean;
 jobs:{id:string;version:number;vessel_version:number}[];
}): Promise<CareWrite> {
 try {
  const gate = await session();
  if (!gate.ok) return {ok:false, message:'Acesso restrito.'};
  if (!uuid(input.key) || !['start','complete','cancel'].includes(input.event) || !input.jobs.length || input.jobs.length > 20) throw Error('Confira a ação e os itens marcados.');
  const note = cleanNote(input.note, 1000);
  const seen = new Set<string>();
  const jobs = input.jobs.map(job => {
   if (!uuid(job.id) || !Number.isSafeInteger(job.version) || job.version < 1 || !Number.isSafeInteger(job.vessel_version) || job.vessel_version < 1 || seen.has(job.id)) throw Error('Item inválido na atualização.');
   seen.add(job.id);
   return {id:job.id, version:job.version, vessel_version:job.vessel_version};
  });
  const result = await gate.db.rpc('garage_care_transition', {p_key:input.key, p_data:{event:input.event, note, confirmed:input.confirmed === true, jobs}});
  const row = rpcBody(result.data);
  if (result.error || !row || typeof row.count !== 'number' || row.count < 1) {
   return {ok:false, message:mapError(result.error, 'Não foi possível atualizar. Nada foi gravado.')};
  }
  revalidatePath('/erp/garagem');
  revalidatePath('/erp/embarcacoes');
  revalidatePath('/erp/tarefas');
  return {ok:true, replayed:row.replayed === true};
 } catch (error) {
  return {ok:false, message:error instanceof Error ? error.message : 'Não foi possível atualizar. Nada foi gravado.'};
 }
}
export async function garageInspectionSave(input: {key:string; vessel_id:string; category:string; observation:string; mime:string; base64:string}): Promise<CareWrite> {
 try {
  const gate = await session();
  if (!gate.ok) return {ok:false, message:'Acesso restrito.'};
  const category = normalizeCategory(input.category);
  if (!uuid(input.key) || !uuid(input.vessel_id) || !category) throw Error('Confira a embarcação e a categoria.');
  const observation = cleanNote(input.observation, 500);
  if (input.mime !== 'image/jpeg' && input.mime !== 'image/png') throw Error('Use uma foto JPEG ou PNG de até 350 KB.');
  if (typeof input.base64 !== 'string' || input.base64.length < 16 || input.base64.length > 480000) throw Error('Use uma foto JPEG ou PNG de até 350 KB.');
  const bytes = Buffer.from(input.base64, 'base64');
  const scan = inspectBytes(bytes);
  if (bytes.length < 16 || bytes.length > 350000 || !scan.ok || (input.mime === 'image/jpeg' && scan.kind !== 'jpeg') || (input.mime === 'image/png' && scan.kind !== 'png')) {
   return {ok:false, message:'Use uma foto JPEG ou PNG de até 350 KB. Nada foi gravado.'};
  }
  const result = await gate.db.rpc('garage_inspection_save', {
   p_key:input.key, p_vessel:input.vessel_id, p_category:category, p_observation:observation, p_mime:input.mime, p_base64:bytes.toString('base64')
  });
  const row = rpcBody(result.data);
  const id = row?.id;
  if (result.error || !row || typeof id !== 'string' || !uuid(id)) return {ok:false, message:mapError(result.error, 'Não foi possível salvar a inspeção. Nada foi gravado.')};
  revalidatePath('/erp/garagem');
  return {ok:true, replayed:row.replayed === true};
 } catch (error) {
  return {ok:false, message:error instanceof Error ? error.message : 'Não foi possível salvar a inspeção. Nada foi gravado.'};
 }
}
export async function garageCareChecklist(vessels: {id:string}[]): Promise<CareChecklist> {
 try {
  const gate = await session();
  if (!gate.ok) return {ok:false, message:'Acesso restrito.'};
  const ids = [...new Set(vessels.map(vessel => vessel.id))];
  if (!ids.length || ids.length > 20 || ids.some(id => !uuid(id))) return {ok:false, message:'Seleção inválida.'};
  const result = await gate.db.rpc('garage_care_checklist', {p_vessels:ids});
  const data = parseChecklist(result.data);
  if (result.error || !data) return {ok:false, message:mapError(result.error, 'Não foi possível exportar a lista.')};
  return {ok:true, data};
 } catch (error) {
  return {ok:false, message:error instanceof Error ? error.message : 'Não foi possível exportar a lista.'};
 }
}
