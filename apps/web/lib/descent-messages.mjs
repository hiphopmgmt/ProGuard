const FUEL=[
  {value:0,label:'Sem combustível'},
  {value:25,label:'Reserva'},
  {value:50,label:'Meio tanque'},
  {value:75,label:'Quase cheio'},
  {value:100,label:'Cheio'}
];

export function descentFuelLabel(percent){
  if(percent==null||percent==='')return 'não informado';
  const n=Number(percent);
  if(!Number.isFinite(n))return 'não informado';
  return FUEL.reduce((best,stop)=>Math.abs(stop.value-n)<Math.abs(best.value-n)?stop:best).label;
}

export function descentMoney(minor){
  const cents=Number(minor);
  if(!Number.isSafeInteger(cents)||cents<0)return 'R$ 0,00';
  const whole=Math.floor(cents/100);
  const frac=String(cents%100).padStart(2,'0');
  return 'R$ '+whole+','+frac;
}

function clean(value,fallback){
  const text=String(value??'').replace(/[\u0000-\u001f\u007f]/g,'').replace(/[*_~`]/g,'').replace(/\s+/g,' ').trim();
  return text||fallback;
}

export function descentRequestMessage(input){
  const pending=Number(input.pendingMinor)>0;
  const lines=[
    (pending?'🟡':'🟢')+' *DESCIDA SOLICITADA*',
    '',
    '🚤 *Embarcação:* '+clean(input.vessel,'Embarcação'),
    '👤 *Solicitante:* '+clean(input.requester,'Cliente'),
    '',
    '📅 *Data:* '+clean(input.date,'a confirmar'),
    '🕒 *Pedido às:* '+clean(input.requestedAt,'a confirmar'),
    '🌊 *Na água às:* '+clean(input.waterAt,'a confirmar'),
    '⛽ *Gasolina:* '+descentFuelLabel(input.fuelPercent)
  ];
  if(!pending){
    lines.push('','A equipe já pode separar a embarcação e confirmar a descida.');
    return lines.join('\n');
  }
  lines.push(
    '',
    '💳 *Pendência financeira:* '+descentMoney(input.pendingMinor),
    '',
    'A descida foi solicitada. Estamos aguardando o pagamento para concluí-la.',
    '',
    input.pixReady
      ? 'Use o código Pix abaixo, copie e cole no aplicativo do seu banco. Caso prefira efetuar o pagamento de outra forma, procure nosso escritório dentro da Marina.'
      : 'Procure nosso escritório dentro da Marina para efetuar o pagamento.'
  );
  return lines.join('\n');
}

export function descentCompletedMessage(input){
  return [
    '🟢 *DESCIDA CONCLUÍDA*',
    '',
    '🚤 *Embarcação:* '+clean(input.vessel,'Embarcação'),
    '👤 *Solicitante:* '+clean(input.requester,'Cliente'),
    '',
    '📅 *Data:* '+clean(input.date,'a confirmar'),
    '🌊 *Na água às:* '+clean(input.waterAt,'a confirmar'),
    '⛽ *Gasolina:* '+descentFuelLabel(input.fuelPercent),
    '',
    'A embarcação já está na água. A vaga continua reservada até a subida.'
  ].join('\n');
}

export function descentPixMessage(code){
  const text=String(code??'').trim();
  return text||null;
}
