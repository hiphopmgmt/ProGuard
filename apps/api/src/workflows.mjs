import {isUuid} from './validation.mjs';
function object(input,keys){if(!input||typeof input!=='object'||Array.isArray(input)||Object.keys(input).some(k=>!keys.includes(k)))throw Error('Invalid payload');return input;}
function uuid(v){if(!isUuid(v))throw Error('Invalid UUID');return v;}
function text(v,max){if(typeof v!=='string'||!v.trim()||v.trim().length>max)throw Error('Invalid text');return v.trim();}
function one(v,values){if(!values.includes(v))throw Error('Invalid value');return v;}
function integer(v,min,max){if(!Number.isSafeInteger(v)||v<min||v>max)throw Error('Invalid integer');return v;}
function instant(v){if(typeof v!=='string'||!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$/.test(v)||!Number.isFinite(Date.parse(v))||new Date(v).toISOString()!==v)throw Error('Invalid timestamp');return v;}
function date(v){if(typeof v!=='string'||!/^\d{4}-\d{2}-\d{2}$/.test(v))throw Error('Invalid date');instant(v+'T00:00:00.000Z');return v;}
export function validateWorkflow(kind,input){
 switch(kind){
 case 'note':{const o=object(input,['customer_id','body']);return {customer_id:uuid(o.customer_id),body:text(o.body,4000)};}
 case 'task':{const o=object(input,['department_id','title','description','due_at']);return {department_id:uuid(o.department_id),title:text(o.title,200),description:o.description==null?null:text(o.description,4000),due_at:o.due_at==null?null:instant(o.due_at)};}
 case 'task_status':{const o=object(input,['status']);return {status:one(o.status,['open','in_progress','done','cancelled'])};}
 case 'finance':{const o=object(input,['department_id','direction','amount_minor','description','due_date','document_sha256']);if(o.document_sha256!=null&&(typeof o.document_sha256!=='string'||!(/^[a-f0-9]{64}$/).test(o.document_sha256)))throw Error('Invalid hash');return {department_id:uuid(o.department_id),direction:one(o.direction,['payable','receivable']),amount_minor:integer(o.amount_minor,1,1000000000000),description:text(o.description,500),due_date:o.due_date==null?null:date(o.due_date),document_sha256:o.document_sha256??null};}
 case 'review':{const o=object(input,['department_id','channel','action_type','summary']);return {department_id:uuid(o.department_id),channel:one(o.channel,['erp','whatsapp','instagram']),action_type:one(o.action_type,['answer_review','booking_request','financial_question','customer_support','human_handoff']),summary:text(o.summary,2000)};}
 case 'finance_decision':{const o=object(input,['decision','reason']);return {p_decision:one(o.decision,['approved','rejected']),p_reason:text(o.reason,1000)};}
 case 'review_decision':{const o=object(input,['status']);return {status:one(o.status,['approved','rejected'])};}
 case 'hold':{const o=object(input,['customer_id','service_id','resource_id','start','end','idempotency_key']);const s=instant(o.start),e=instant(o.end);if(e<=s||Date.parse(e)-Date.parse(s)>365*86400000||typeof o.idempotency_key!=='string'||!(/^[A-Za-z0-9_-]{16,100}$/).test(o.idempotency_key))throw Error('Invalid hold');return {p_customer:uuid(o.customer_id),p_service:uuid(o.service_id),p_resource:uuid(o.resource_id),p_start:s,p_end:e,p_key:o.idempotency_key};}
 case 'release':{const o=object(input,['version']);return {p_version:integer(o.version,1,Number.MAX_SAFE_INTEGER)};}
 case 'period':{const o=object(input,['from','to']);const s=instant(o.from),e=instant(o.to);if(e<=s||Date.parse(e)-Date.parse(s)>366*86400000)throw Error('Invalid period');return {p_from:s,p_to:e};}
 case 'date_period':{const o=object(input,['from','to']);const s=date(o.from),e=date(o.to);if(e<=s||Date.parse(e)-Date.parse(s)>366*86400000)throw Error('Invalid period');return {p_from:s,p_to:e};}
 default:throw Error('Unknown workflow');
 }
}
