export const fields={language:'Idioma',format:'Formato de mensagem',treatment:'Tratamento',contact_time:'Horário de contato',vessel:'Embarcações e passeios',lodging:'Hospedagem',dining:'Alimentação',table:'Mesa',budget:'Faixa de orçamento',payment:'Forma de pagamento',occasion:'Ocasião',interest:'Interesses',objection:'Objeções / recusas',commitment:'Compromissos',accessibility:'Acomodação de acessibilidade',vip:'VIP'};
export const controlled={language:['pt-BR','en','es'],format:['text','audio'],treatment:['formal','neutral','informal'],vip:['yes','no']};
const labels={'pt-BR':'Português',en:'Inglês',es:'Espanhol',text:'Texto',audio:'Áudio',formal:'Formal',neutral:'Neutro',informal:'Informal',yes:'Sim',no:'Não'};
export const preferenceLabel=(field,value)=>Object.hasOwn(controlled,field)?labels[value]||'Não classificado':value;
export const identityLabels={unknown:'Não identificado',pending:'Aguardando verificação independente',verified:'Vínculo verificado',expired:'Verificação expirada',shared:'Canal compartilhado — personalização bloqueada'};
export const purposeLabels={personalization:'Personalização',service_updates:'Atualizações de serviço',marketing:'Marketing',accessibility:'Acessibilidade'};
export const consentLabels={granted:'Autorizado',denied:'Negado',revoked:'Revogado',expired:'Expirado',unknown:'Não registrado'};
export const privacyLabels={access:'Acesso',correction:'Correção',deletion:'Exclusão',anonymization:'Anonimização',restriction:'Restrição'};
const uuid=v=>typeof v==='string'&&/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(v);
export function customerCommand(message){const m=/^perfil do cliente\s+([a-f0-9-]{36})\s*$/i.exec(message.trim());return m&&uuid(m[1])?m[1]:null;}
export function customerReply(profile){
 if(!profile||typeof profile!=='object'||!profile.customer||!uuid(profile.customer.id)||typeof profile.customer.name!=='string'||!Number.isSafeInteger(profile.booking_count)||profile.booking_count<0||!Number.isSafeInteger(profile.completed_count)||profile.completed_count<0||profile.completed_count>profile.booking_count||!Array.isArray(profile.preferences)||!Array.isArray(profile.channels))throw Error('Invalid profile');
 const vip=profile.preferences.find(p=>p.field==='vip');
 const prefs=profile.preferences.filter(p=>['language','format','treatment'].includes(p.field)&&typeof p.value==='string').map(p=>fields[p.field]+': '+preferenceLabel(p.field,p.value));
 return 'Perfil do cliente · '+profile.customer.name.replace(/[\r\n]/g,' ')+'\n\nReservas registradas: '+profile.booking_count+'\nExperiências concluídas: '+profile.completed_count+'\nCanais verificados: '+profile.channels.length+'\nVIP: '+(vip&&['yes','no'].includes(vip.value)?preferenceLabel('vip',vip.value):'Não classificado')+(prefs.length?'\n\n'+prefs.join('\n'):'')+'\n\nFonte: CRM/ERP no seu escopo. Consulte o Customer 360° para histórico e consentimentos. Nenhuma informação foi enviada a canais externos.';
}
export function preferenceInput(field,value,days){
 if(!Object.hasOwn(fields,field)||!Number.isSafeInteger(days)||days<1||days>365||typeof value!=='string'||!value.trim()||value.trim().length>240||/[\u0000-\u001f\u007f]/.test(value))throw Error('Invalid preference');
 const clean=value.trim();if(Object.hasOwn(controlled,field)&&!controlled[field].includes(clean))throw Error('Invalid controlled value');return clean;
}
export function consentState(records,channel,purpose,now=new Date()){
 const row=records.find(r=>r.channel===channel&&r.purpose===purpose);
 if(!row||!Object.hasOwn(consentLabels,row.status))return 'unknown';
 if(row.status==='granted'&&(!row.expires_at||!Number.isFinite(Date.parse(row.expires_at))||Date.parse(row.expires_at)<=now.valueOf()))return 'expired';
 return row.status;
}
