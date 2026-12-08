export const staffRoles={operator:'Operador',manager:'Gestor',finance:'Financeiro',admin:'Administrador'};
export function staffState(m){if(!m)return 'new';if(!['operator','manager','finance'].includes(m.role)||!uuid(m.department_id)||typeof m.active!=='boolean')throw Error('Invalid membership');return m.role+':'+m.department_id+':'+String(m.active);}
export const uuid=v=>typeof v==='string'&&/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(v);
export function cents(v){if(typeof v!=='string'||!/^\d{1,10}(?:[.,]\d{1,2})?$/.test(v.trim()))throw Error('Invalid amount');const [a,b='']=v.trim().replace(',','.').split('.');const n=BigInt(a)*100n+BigInt((b+'00').slice(0,2));if(n<1n||n>1000000000000n)throw Error('Amount outside range');return n.toString();}
export function dateOnly(v){if(typeof v!=='string'||!/^\d{4}-\d{2}-\d{2}$/.test(v)||!Number.isFinite(Date.parse(v))||new Date(v).toISOString().slice(0,10)!==v)throw Error('Invalid date');return v;}
export function matchingMovements(line,movements){return movements.filter(m=>m.department_id===line.department_id&&m.direction===line.direction&&m.amount_minor===line.amount_minor&&m.settlement_date===line.posted_on);}
export function checkoutMode(v){if(v!=='test'&&v!=='live')throw Error('Explicit mode required');return v==='live';}
