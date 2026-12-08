import {createHmac,timingSafeEqual,createHash} from 'node:crypto';
const channels=['erp','whatsapp','instagram'];
const publicActions=['answer_review','booking_request','customer_support','human_handoff'];
export function verifyMetaSignature(raw,signature,secret){
 if(!Buffer.isBuffer(raw)||raw.length>1048576||typeof secret!=='string'||!secret||typeof signature!=='string'||!/^sha256=[a-f0-9]{64}$/i.test(signature))return false;
 const expected=createHmac('sha256',secret).update(raw).digest();
 return timingSafeEqual(expected,Buffer.from(signature.slice(7),'hex'));
}
export function envelopeMetadata(raw,signature,secret,expectedAccount){
 if(!verifyMetaSignature(raw,signature,secret))throw Error('Invalid signature');
 const payload=JSON.parse(raw.toString('utf8'));
 const channel=payload.object==='whatsapp_business_account'?'whatsapp':payload.object==='instagram'?'instagram':null;
 if(!channel||typeof expectedAccount!=='string'||!expectedAccount||!Array.isArray(payload.entry)||!payload.entry.length||payload.entry.some(e=>!e||e.id!==expectedAccount))throw Error('Invalid channel or account');
 return {channel,bodySha256:createHash('sha256').update(raw).digest('hex')};
}
// This is a proposal policy, not an execution authorizer. ERP data access must always use caller RLS.
export function maryActionPolicy(channel,action){
 if(!channels.includes(channel))throw Error('Invalid channel');
 if(publicActions.includes(action))return {mode:'review_required',execution:false};
 if(action==='financial_question'&&channel==='erp')return {mode:'finance_authorization_required',execution:false};
 return {mode:'blocked',execution:false};
}
export function maryStatusMessage(status){
 if(status==='approved')return '🟢 *Solicitação aprovada*\n\nA aprovação foi registrada. Nenhuma ação externa foi executada.';
 if(status==='pending')return '🟡 *Em análise*\n\nA solicitação precisa de revisão antes de prosseguir.';
 if(status==='rejected')return '🔴 *Solicitação não aprovada*\n\nNenhuma ação foi executada.';
 throw Error('Invalid status');
}
