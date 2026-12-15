export const GARAGE_CARE_KINDS = [
 'washing','polishing','battery','cover','hull','rinse','engine','inspection','maintenance','work','fuel'
] as const;
export type GarageCareKind = typeof GARAGE_CARE_KINDS[number];
export const GARAGE_INSPECTION_CATEGORIES = [
 'intake','pre_departure','return','maintenance','washing','damage'
] as const;
export type GarageInspectionCategory = typeof GARAGE_INSPECTION_CATEGORIES[number];
export const KIND_LABELS: Record<GarageCareKind,string> = {
 washing:'Lavagem',polishing:'Polimento',battery:'Bateria',cover:'Capa',hull:'Casco',rinse:'Enxágue pós-passeio',
 engine:'Giro do motor',inspection:'Inspeção',maintenance:'Manutenção',work:'Serviço',fuel:'Abastecimento'
};
export const CATEGORY_LABELS: Record<GarageInspectionCategory,string> = {
 intake:'Entrada',pre_departure:'Pré-saída',return:'Retorno',maintenance:'Manutenção',washing:'Lavagem',damage:'Avaria'
};
export const STATUS_LABELS = {
 scheduled:'Agendado',assigned:'Atribuído',in_progress:'Em andamento',completed:'Concluído',cancelled:'Cancelado'
} as const;
export type CareStatus = keyof typeof STATUS_LABELS;
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export function normalizeKind(value: string | undefined): GarageCareKind | null {
 if (!value) return null;
 for (const kind of GARAGE_CARE_KINDS) if (kind === value) return kind;
 return null;
}
export function normalizeCategory(value: string | undefined): GarageInspectionCategory | null {
 if (!value) return null;
 for (const category of GARAGE_INSPECTION_CATEGORIES) if (category === value) return category;
 return null;
}
export function validateVessels(vessels: {id:string;name:string;department_id:string}[]) {
 if (!vessels.length) return {ok:false as const, message:'Selecione ao menos uma embarcação.'};
 if (vessels.length > 20) return {ok:false as const, message:'Selecione no máximo 20 embarcações.'};
 const ids = new Set<string>();
 for (const vessel of vessels) {
  if (!uuid.test(vessel.id) || !uuid.test(vessel.department_id) || !vessel.name.trim()) return {ok:false as const, message:'Há embarcação sem identificação válida.'};
  if (ids.has(vessel.id)) return {ok:false as const, message:'Há embarcação repetida na seleção.'};
  ids.add(vessel.id);
 }
 return {ok:true as const, count:vessels.length};
}
export function staffForVessels<T extends {role:string;department_id:string|null}>(staff: T[], departments: string[]) {
 const unique = [...new Set(departments.filter(Boolean))];
 if (!unique.length) return [];
 return staff.filter(person => person.role === 'admin' || unique.every(id => id === person.department_id));
}
export function careCounts(jobs: {kind:string;status:string;due_at:string|null}[], now = Date.now()) {
 let pending = 0, maintenance = 0, overdue = 0;
 for (const job of jobs) {
  if (job.status !== 'scheduled' && job.status !== 'assigned' && job.status !== 'in_progress') continue;
  const due = job.due_at ? Date.parse(job.due_at) : Number.NaN;
  const late = Number.isFinite(due) && due < now;
  if (job.kind === 'maintenance') maintenance += 1;
  else if (!late) pending += 1;
  if (late) overdue += 1;
 }
 return {pending, maintenance, overdue};
}
export type CareVessel = {id:string;name:string;department_id:string;version:number};
export type CareStaff = {id:string;role:string;department_id:string|null;label:string};
export type CareJob = {
 id:string;vessel_id:string;vessel_name:string;department_id:string;kind:GarageCareKind;status:CareStatus;
 title:string;note:string;scheduled_for:string;due_at:string|null;assignee_id:string|null;priority:string;
 version:number;category:GarageInspectionCategory|null;work_order_id:string|null;task_id:string|null;
};
export type CareEvent = {id:string;job_id:string;vessel_id:string;event:string;note:string;actor_id:string;assignee_id:string|null;created_at:string};
export type CareInspection = {id:string;vessel_id:string;category:GarageInspectionCategory;observation:string;author_id:string;recorded_at:string};
export type CareSnapshot = {
 self:string;requested:number;authorized:number;jobs_truncated:boolean;
 vessels:CareVessel[];jobs:CareJob[];events:CareEvent[];inspections:CareInspection[];staff:CareStaff[];
};
export type ChecklistItem = {
 vessel_id:string;vessel_name:string;kind:GarageCareKind;title:string;status:CareStatus;scheduled_for:string;
 due_at:string|null;assignee_email:string|null;priority:string;note:string;overdue:boolean;
};
export type Checklist = {generated_at:string;requested:number;authorized:number;items:ChecklistItem[]};
function text(value: unknown) {return typeof value === 'string' ? value : null;}
function whole(value: unknown) {
 const n = typeof value === 'number' ? value : typeof value === 'string' && /^\d+$/.test(value) ? Number(value) : Number.NaN;
 return Number.isSafeInteger(n) ? n : null;
}
function flag(value: unknown) {return value === true;}
export function parseSnapshot(data: unknown): CareSnapshot | null {
 if (!data || typeof data !== 'object') return null;
 const row = data as Record<string, unknown>;
 const self = text(row.self), requested = whole(row.requested), authorized = whole(row.authorized);
 if (!self || !uuid.test(self) || requested == null || authorized == null || !Array.isArray(row.vessels) || !Array.isArray(row.jobs) || !Array.isArray(row.events) || !Array.isArray(row.inspections) || !Array.isArray(row.staff)) return null;
 const vessels: CareVessel[] = [];
 for (const item of row.vessels) {
  if (!item || typeof item !== 'object') return null;
  const vessel = item as Record<string, unknown>;
  const id = text(vessel.id), name = text(vessel.name), department_id = text(vessel.department_id), version = whole(vessel.version);
  if (!id || !uuid.test(id) || !name || !department_id || !uuid.test(department_id) || version == null) return null;
  vessels.push({id, name, department_id, version});
 }
 const jobs: CareJob[] = [];
 for (const item of row.jobs) {
  if (!item || typeof item !== 'object') return null;
  const job = item as Record<string, unknown>;
  const kind = normalizeKind(text(job.kind) || undefined);
  const status = text(job.status);
  if (!kind || !status || !(status in STATUS_LABELS)) return null;
  const id = text(job.id), vessel_id = text(job.vessel_id), vessel_name = text(job.vessel_name), department_id = text(job.department_id);
  const title = text(job.title), note = text(job.note), scheduled_for = text(job.scheduled_for), version = whole(job.version), priority = text(job.priority);
  if (!id || !uuid.test(id) || !vessel_id || !uuid.test(vessel_id) || !vessel_name || !department_id || !uuid.test(department_id) || !title || note == null || !scheduled_for || version == null || !priority) return null;
  const category = text(job.category);
  jobs.push({
   id, vessel_id, vessel_name, department_id, kind, status: status as CareStatus, title, note, scheduled_for,
   due_at: text(job.due_at), assignee_id: text(job.assignee_id), priority, version,
   category: category ? normalizeCategory(category) : null, work_order_id: text(job.work_order_id), task_id: text(job.task_id)
  });
 }
 const events: CareEvent[] = [];
 for (const item of row.events) {
  if (!item || typeof item !== 'object') return null;
  const event = item as Record<string, unknown>;
  const id = text(event.id), job_id = text(event.job_id), vessel_id = text(event.vessel_id), name = text(event.event), note = text(event.note), actor_id = text(event.actor_id), created_at = text(event.created_at);
  if (!id || !job_id || !vessel_id || !name || note == null || !actor_id || !created_at) return null;
  events.push({id, job_id, vessel_id, event: name, note, actor_id, assignee_id: text(event.assignee_id), created_at});
 }
 const inspections: CareInspection[] = [];
 for (const item of row.inspections) {
  if (!item || typeof item !== 'object') return null;
  const inspection = item as Record<string, unknown>;
  const category = normalizeCategory(text(inspection.category) || undefined);
  const id = text(inspection.id), vessel_id = text(inspection.vessel_id), observation = text(inspection.observation), author_id = text(inspection.author_id), recorded_at = text(inspection.recorded_at);
  if (!category || !id || !vessel_id || observation == null || !author_id || !recorded_at) return null;
  inspections.push({id, vessel_id, category, observation, author_id, recorded_at});
 }
 const staff: CareStaff[] = [];
 for (const item of row.staff) {
  if (!item || typeof item !== 'object') return null;
  const person = item as Record<string, unknown>;
  const id = text(person.id), role = text(person.role), label = text(person.label);
  const department = person.department_id == null ? null : text(person.department_id);
  if (!id || !uuid.test(id) || !role || !label || (department != null && !uuid.test(department))) return null;
  staff.push({id, role, department_id: department, label});
 }
 return {self, requested, authorized, jobs_truncated: flag(row.jobs_truncated), vessels, jobs, events, inspections, staff};
}
export function parseChecklist(data: unknown): Checklist | null {
 if (!data || typeof data !== 'object') return null;
 const row = data as Record<string, unknown>;
 const generated_at = text(row.generated_at), requested = whole(row.requested), authorized = whole(row.authorized);
 if (!generated_at || requested == null || authorized == null || !Array.isArray(row.items)) return null;
 const items: ChecklistItem[] = [];
 for (const item of row.items) {
  if (!item || typeof item !== 'object') return null;
  const entry = item as Record<string, unknown>;
  const kind = normalizeKind(text(entry.kind) || undefined);
  const status = text(entry.status);
  if (!kind || !status || !(status in STATUS_LABELS)) return null;
  const vessel_id = text(entry.vessel_id), vessel_name = text(entry.vessel_name), title = text(entry.title), scheduled_for = text(entry.scheduled_for), priority = text(entry.priority), note = text(entry.note);
  if (!vessel_id || !vessel_name || !title || !scheduled_for || !priority || note == null || typeof entry.overdue !== 'boolean') return null;
  items.push({
   vessel_id, vessel_name, kind, title, status: status as CareStatus, scheduled_for, due_at: text(entry.due_at),
   assignee_email: text(entry.assignee_email), priority, note, overdue: entry.overdue
  });
 }
 return {generated_at, requested, authorized, items};
}
function stamp(value: string) {
 const date = new Date(value);
 return Number.isNaN(date.getTime()) ? value : date.toLocaleString('pt-BR', {timeZone:'America/Fortaleza', day:'2-digit', month:'2-digit', hour:'2-digit', minute:'2-digit'});
}
export function formatChecklist(list: Checklist) {
 const when = new Date(list.generated_at);
 const generated = Number.isNaN(when.getTime()) ? list.generated_at : when.toLocaleString('pt-BR', {timeZone:'America/Fortaleza', day:'2-digit', month:'2-digit', year:'numeric', hour:'2-digit', minute:'2-digit'});
 const lines = ['Lista autorizada da garagem', 'Gerada em '+generated+' (Fortaleza)', 'Embarcações autorizadas: '+list.authorized+' de '+list.requested, ''];
 if (list.authorized < list.requested) lines.push('As embarcações sem autorização não entram nesta lista.', '');
 if (!list.items.length) lines.push('Nenhum item aberto nas embarcações autorizadas.');
 for (const item of list.items) {
  lines.push((item.overdue ? '[atrasado] ' : '[ ] ')+KIND_LABELS[item.kind]+' · '+item.vessel_name+' · '+STATUS_LABELS[item.status]+' · '+stamp(item.scheduled_for)+(item.assignee_email ? ' · '+item.assignee_email : ' · Sem responsável')+(item.overdue ? ' · Atrasado' : ''));
 }
 return lines.join('\n');
}
export function previewSchedule(count: number, kind: GarageCareKind) {
 const noun = count === 1 ? 'embarcação receberá' : 'embarcações receberão';
 return count+' '+noun+' '+KIND_LABELS[kind]+'.';
}
