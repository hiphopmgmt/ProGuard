// Explicit staff acceptance evidence. Never infer an acceptance from a chat,
// never mark a booking confirmed, and never retry on a transport failure.
const uuid=v=>typeof v==='string'&&/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(v);
export function quoteAcceptanceCommand(message){
 const [head,...fields]=message.split('|').map(s=>s.trim());
 if(head.normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase()!=='registrar aceite de cotacao')return null;
 const valid=fields.length===3&&uuid(fields[0])&&fields[1].length>=3&&fields[1].length<=160&&!/[\x00-\x1f\x7f]/.test(fields[1])&&fields[2]==='CONFIRMO';
 return {valid,id:fields[0],evidence:fields[1]};
}
export async function acceptQuote(cmd,role,rpc,now=new Date()){
 if(!['admin','manager','operator'].includes(role))return {status:403,reply:'Seu perfil não possui acesso comercial.'};
 if(!cmd?.valid||!uuid(cmd.id)||typeof cmd.evidence!=='string'||cmd.evidence.length<3||cmd.evidence.length>160||/[\x00-\x1f\x7f]/.test(cmd.evidence))return {status:400,reply:'Registrar aceite de cotação | ID da cotação | referência do aceite real | CONFIRMO'};
 const r=await rpc('convert_mary_quote',{p_id:cmd.id,p_evidence:cmd.evidence});
 if(!r||!uuid(r.id)||!Number.isSafeInteger(r.version)||r.version<1||!['HELD','PENDING_PAYMENT','EXPIRED','CANCELLED','CONFIRMED','CHECKED_IN','IN_PROGRESS','COMPLETED','NO_SHOW','NEEDS_RECONCILIATION'].includes(r.status))throw Error('Booking result unavailable');
 if(['HELD','PENDING_PAYMENT'].includes(r.status)&&Number.isFinite(Date.parse(r.hold_expires_at))&&Date.parse(r.hold_expires_at)>now.valueOf())return {status:200,reply:'Aceite registrado · pré-reserva '+r.id+' · '+(r.status==='HELD'?'bloqueio temporário':'aguardando pagamento')+' até '+new Date(r.hold_expires_at).toLocaleString('pt-BR',{timeZone:'America/Fortaleza'})+'. A confirmação exige revisão humana e condições aplicáveis.'};
 return {status:200,reply:'Cotação já vinculada à reserva '+r.id+'. Estado registrado: '+r.status+'. Confira a situação atual no ERP; nenhuma nova confirmação foi executada.'};
}
