import test from 'node:test';import assert from 'node:assert/strict';
import {initialDemo,demoAction} from '../apps/web/app/demo/demo-domain.mjs';
test('demo booking five resources, approval and no duplicate allocation',()=>{let s=initialDemo();const a={type:'book',client:'c1',date:'2027-01-10',slot:'09:00'};for(let i=0;i<5;i++)s=demoAction(s,a);assert.equal(new Set(s.bookings.map(b=>b.resource)).size,5);assert.throws(()=>demoAction(s,a),/ocupados/);s=demoAction(s,{type:'confirm',id:s.bookings[0].id});assert.equal(s.bookings[0].status,'Confirmada');assert.equal(s.bookings[0].payment,'Pix no local');assert.equal(s.records.length,2);s=demoAction(s,{type:'cancel',id:s.bookings[0].id});assert.equal(demoAction(s,a).bookings.at(-1).resource,1);});
test('nautical stage produces task and notice; task completion separate',()=>{let s=demoAction(initialDemo(),{type:'advance',id:'v1'});assert.equal(s.fleet[0].stage,'Descida solicitada');assert.equal(s.tasks.length,1);assert.equal(s.notices.length,1);s=demoAction(s,{type:'task',id:s.tasks[0].id});assert.equal(s.tasks[0].done,true);assert.equal(s.fleet[0].stage,'Descida solicitada');});
test('Mary local context and explicit reset',()=>{let s=demoAction(initialDemo(),{type:'chat',message:'Boa tarde, Valentina'});assert.match(s.chat.at(-1).text,/Boa tarde!/);s=demoAction(s,{type:'chat',message:'Valores?'});assert.match(s.chat.at(-1).text,/1\.700/);s=demoAction(s,{type:'chat',message:'Outro assunto'});assert.equal(s.subject,null);});
test('isolated finance update and reset',()=>{let s=demoAction(initialDemo(),{type:'finance',label:'Demo',amount:123});assert.equal(s.records.length,3);assert.equal(demoAction(s,{type:'reset'}).records.length,2);assert.throws(()=>demoAction(s,{type:'finance',label:'Demo',amount:1.5}));});

test('new CRM client, independent time slots and final booking decisions', () => {
  let s = demoAction(initialDemo(), {type:'client', name:' Teste '});
  const request = {type:'book', client:s.clients.at(-1).id, date:'2027-02-28', slot:'09:00'};
  assert.throws(() => demoAction(s,{...request,date:'2027-02-29'}));
  s = demoAction(demoAction(s, request), {...request, slot:'10:00'});
  assert.deepEqual(s.bookings.map(b=>b.resource), [1,1]);
  const id = s.bookings[0].id;
  s = demoAction(s,{type:'confirm',id});
  assert.throws(()=>demoAction(s,{type:'confirm',id}));
  s = demoAction(s,{type:'cancel',id});
  assert.throws(()=>demoAction(s,{type:'confirm',id}));
  assert.deepEqual(s.records,initialDemo().records);
});

test('fleet return and notices remain local and reset together', () => {
  let s = initialDemo();
  const advance = {type:'advance',id:'v1'};
  for(let i=0;i<6;i++) s=demoAction(s,advance);
  assert.equal(s.fleet[0].stage,'Retornada');
  assert.throws(()=>demoAction(s,advance));
  assert.equal(s.tasks.length,1);
  assert.equal(s.notices.length,6);
  assert.ok(s.notices.every(n=>n.detail.includes('gerente e operador')));
  s=demoAction(s,{type:'read',id:s.notices[0].id});
  assert.equal(s.notices.filter(n=>n.read).length,1);
  assert.deepEqual(demoAction(s,{type:'reset'}),initialDemo());
});

test('Mary reflects expenses and clears pricing context',()=>{
  let s=demoAction(initialDemo(),{type:'finance',label:'Teste',amount:-5050});
  const ask=message=>{s=demoAction(s,{type:'chat',message});return s.chat.at(-1).text};
  assert.match(ask('Saldo?'),/1\.899,50/);
  ask('Jet ski');
  assert.match(ask('Valores?'),/750,00/);
  ask('Outro assunto');
  assert.doesNotMatch(ask('Valores?'),/750,00/);
});
