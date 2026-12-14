import { startReminders } from './mary-reminders.mjs';
import { customerLocale, clarification } from './mary-language.mjs';

export const roles = {admin:'Administração',manager:'Gestão',operator:'Operação'};
export const tones = {warm:'Acolhedora', direct:'Objetiva', formal:'Formal'};
export const categories = {
 reminders:'Lembretes', operations:'Operações', documents:'Documentos',
 maintenance:'Manutenção', finance:'Financeiro', satisfaction:'Satisfação', commercial:'Comercial',
};
export const verbs = {
 take:'Assumir conversa', transfer:'Transferir', resolve:'Registrar resolução', resume:'Devolver à Mary',
 pause:'Pausar automações', unpause:'Retirar pausa geral', reminders_off:'Pausar lembretes',
 reminders_on:'Permitir lembretes', tone:'Ajustar tom', memory:'Editar memória',
 subscription:'Configurar avisos',
};
export const globalActions = new Set<Verb>(['pause','unpause','reminders_off','reminders_on','tone']);
export type Role = keyof typeof roles;
export type Verb = keyof typeof verbs;
export type Tone = keyof typeof tones;
export type Channel = 'whatsapp'|'instagram';
export type Category = keyof typeof categories;
export type Conversation = {
 id:string; at:string; channel:Channel; department:string; name:string|null; customer:string|null;
 state:'verified'|'unknown'|'shared'|'pending'|'expired'; urgent:boolean; cases:number;
 owner:string|null; intent:string; reason:string|null; topic:string|null; inbox:string|null;
};
export type PendingCase = {
 id:string; at:string; reason:string|null; intent:string; urgent:boolean; mine:boolean; pending:boolean;
};
export type Preference = {field:string; value:string; expires_at:string; confirmed_at:string};
export type Subscription = {
 categories:Category[]; expires_at:string|null; open_minute:number|null; close_minute:number|null;
 timezone:string|null; configured:boolean; verified:boolean; consented:boolean; marketing:boolean;
};
export type Detail = {
 id:string; version:string; team:{id:string;role:Role}[];actions:PendingCase[];
 messages:{id:string; at:string; side:'in'|'out';kind:string;body:string|null;status:string}[];
 preferences:Preference[];consents:{channel:string;purpose:string;status:string;expires_at:string|null}[];
 changes:{field:string|null;operation:string;created_at:string}[];subscription:Subscription|null;
};
export type Snapshot = {
 actor:string;role:Role;at:string;page:number;
 settings:{version:string;tone:Tone;paused:boolean;reminders:boolean};
 metrics:{threads:number;human:number;mine:number;urgent:number;waiting:number;modelCalls:number|null};
 queue:Conversation[];detail:Detail|null;
 trail:{verb:Verb;at:string;actor:string;thread:string|null;previous?:string|null;target?:string|null}[];
 knowledge:{id:string;title:string;answer:string;source:string;department:string;created_at:string;audience:string;status:string}[];
 health:null|{
   scheduled:number;overdue:number;queued:number;sending:number;uncertain:number;failed_24h:number;
   accepted_24h:number;delivered_24h:number;oldest_due_seconds:number|null;p95_accept_ms:number|null;
   reserved_minor_24h:number;enabled_accounts:number;
 };
};
export type Decision = {verb:Verb;request:string;version:string;input:Record<string,unknown>};
export type CenterRequest = {thread:string|null;page:number;decision?:Decision};
export type CenterResult = {
 data:Snapshot|null;problem?:string;
 launchNote?:string;
 mediaReviews?:{summary:string;clarification:string}[];
};
export type CenterAction = (request:CenterRequest)=>Promise<CenterResult>;

export function validCenterRequest(x:CenterRequest):boolean {
 const uuid=/^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i;
 if(!x||typeof x!=='object'||!Number.isSafeInteger(x.page)||x.page<0||x.page>1000000||
  !(x.thread===null||typeof x.thread==='string'&&uuid.test(x.thread)))return false;
 const d=x.decision;
 if(d===undefined)return true;
 return Boolean(d&&typeof d==='object'&&typeof d.verb==='string'&&Object.hasOwn(verbs,d.verb)
   &&(x.thread!==null||globalActions.has(d.verb))
   &&typeof d.request==='string'&&uuid.test(d.request)&&typeof d.version==='string'&&/^[0-9a-f]{1,64}$/i.test(d.version)
   &&d.input&&typeof d.input==='object'&&!Array.isArray(d.input)&&JSON.stringify(d.input).length<=4096);
}

const intents:Record<string,string>={
 human_handoff:'Pedido de atendimento',restricted:'Pedido sensível',booking:'Disponibilidade e reserva',
 unknown:'Pedido sem contexto',media:'Análise de mídia',customer_support:'Suporte ao cliente',
 human_owned:'Atendimento humano',greeting:'Saudação',
};
const topics:Record<string,string>={
 launch:'Descida de embarcação', ascent:'Subida de embarcação',maintenance:'Manutenção',
 jetski:'Passeio de jet ski',fuel:'Abastecimento',lodging:'Hospedagem',restaurant:'Restaurante',
 hours:'Horários de atendimento',events:'Evento',boat:'Passeio de lancha',owner_support:'Atendimento ao proprietário',
};
const signals:Record<string,string> = {
 center_safety:'Possível emergência',center_complaint:'Reclamação',center_human:'Pedido de atendente',
 center_confusion:'Dúvida recorrente',
};
export function subject(c:Pick<Conversation,'reason'|'intent'> & {topic?:string|null}) {
 return (c.reason && signals[c.reason]) || (c.topic && topics[c.topic]) || intents[c.intent] || 'Atendimento';
}
export function ref(id:string){return id.replaceAll('-','').slice(-6).toUpperCase()}
export function person(c:Conversation){return c.name || 'Contato '+ref(c.id)}
export function channel(c:Conversation){return c.channel==='whatsapp'?'WhatsApp':'Instagram'}
export function normalized(s:string){return s.normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase().trim()}
export function when(s:string, timeOnly=false) {
 return new Intl.DateTimeFormat('pt-BR',{timeZone:'America/Fortaleza',
   ...(timeOnly?{}:{day:'2-digit',month:'2-digit'}),hour:'2-digit',minute:'2-digit'}).format(new Date(s))
}
export function hour(m:number){
 return String(Math.floor(m/60)).padStart(2,'0')+':'+String(m%60).padStart(2,'0')
}
export function minute(value:string){
 if(!/^([01][0-9]|2[0-3]):[0-5][0-9]$|^24:00$/.test(value))throw Error('Use o formato 08:30.');
 const [h,m]=value.split(':').map(Number);
 return h*60+m;
}
export function teamLabel(actor:string, id:string){return actor===id?'Você':'Equipe · '+ref(id)}
export function ownerLabel(c:Conversation,a:string){
 return c.owner?c.owner===a?'Com você':'Em atendimento':c.cases?'Na fila':'Triagem';
}
export const scenarios = [
 'Quero solicitar uma descida','Pode enviar o Pix?', 'Gostaria de falar com um atendente','Quero reservar um jet ski',
];
/** A read-only rehearsal. It never fetches, saves or confirms business data. */
export function previewReply(question:string,tone:Tone) {
 const q=normalized(question);
 const handoff=/atendente|reclama|insatisfeit|socorro|urgente|emergencia|acidente|gerente|humano/.test(q);
 const locale=customerLocale(question);
 if(locale!=='pt-BR')return {handoff,reply:clarification(locale,handoff?'handoff':'general'),reminders:[],locale};
 const topic=/descer|descida|subida/.test(q)?'launch-menu':/pix|pendenc/.test(q)?'pix-offer':
    /jet[ -]?ski/.test(q)?'jet':/passeio|lancha|barco/.test(q)?'boats':'';
 const start=tone==='warm'?'Olá! 😊 Sou a Mary, assistente virtual. ':tone==='formal'?
  'Olá. Sou a Mary, assistente virtual da marina. ':'Sou a Mary, assistente virtual. ';
 const body=handoff?'Essa situação precisa de atendimento humano.':
  topic==='launch-menu'?'Posso conferir o seu cadastro? Preciso identificar a embarcação antes de solicitar a descida.':
  topic==='pix-offer'?'Para consultar o pagamento, preciso verificar sua identidade e os valores no financeiro.':
  topic?'Qual dia e horário você prefere para o passeio?':'Como posso ajudar?';
 return {handoff,reply:handoff?body:start+body,reminders:handoff?[]:startReminders(topic,0)?.messages??[],locale};
}
