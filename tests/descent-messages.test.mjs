import test from 'node:test';
import assert from 'node:assert/strict';
import {descentCompletedMessage,descentPixMessage,descentRequestMessage} from '../apps/web/lib/descent-messages.mjs';

const trip={vessel:'Sea-Doo GTI',requester:'Carlos',date:'20/12',requestedAt:'14:10',waterAt:'15:00',fuelPercent:75};

test('descent request without a balance uses the approved card',()=>{
  assert.equal(descentRequestMessage({...trip,pendingMinor:0}),[
    '🟢 *DESCIDA SOLICITADA*',
    '',
    '🚤 *Embarcação:* Sea-Doo GTI',
    '👤 *Solicitante:* Carlos',
    '',
    '📅 *Data:* 20/12',
    '🕒 *Pedido às:* 14:10',
    '🌊 *Na água às:* 15:00',
    '⛽ *Gasolina:* Quase cheio',
    '',
    'A equipe já pode separar a embarcação e confirmar a descida.'
  ].join('\n'));
});

test('pending descent keeps the Pix code in a separate message',()=>{
  const notice=descentRequestMessage({...trip,pendingMinor:48000,pixReady:true});
  assert.match(notice,/🟡 \*DESCIDA SOLICITADA\*/);
  assert.match(notice,/💳 \*Pendência financeira:\* R\$ 480,00/);
  assert.match(notice,/A descida foi solicitada\. Estamos aguardando o pagamento para concluí-la\./);
  assert.match(notice,/Use o código Pix abaixo, copie e cole no aplicativo do seu banco\./);
  assert.doesNotMatch(notice,/000201/);
  assert.equal(descentPixMessage('  000201PIXCODE  '),'000201PIXCODE');
  assert.equal(descentPixMessage(''),null);
});

test('pending descent without a stored Pix code points to the marina office',()=>{
  const notice=descentRequestMessage({...trip,pendingMinor:48000,pixReady:false});
  assert.match(notice,/Procure nosso escritório dentro da Marina para efetuar o pagamento\./);
  assert.doesNotMatch(notice,/código Pix abaixo/);
});

test('completed descent uses the approved card',()=>{
  assert.equal(descentCompletedMessage(trip),[
    '🟢 *DESCIDA CONCLUÍDA*',
    '',
    '🚤 *Embarcação:* Sea-Doo GTI',
    '👤 *Solicitante:* Carlos',
    '',
    '📅 *Data:* 20/12',
    '🌊 *Na água às:* 15:00',
    '⛽ *Gasolina:* Quase cheio',
    '',
    'A embarcação já está na água. A vaga continua reservada até a subida.'
  ].join('\n'));
});
