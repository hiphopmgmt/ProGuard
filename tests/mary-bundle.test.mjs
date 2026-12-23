import test from 'node:test';
import assert from 'node:assert/strict';
import {runReadBundle,readBundle} from '../apps/web/lib/mary-core.mjs';
const now=new Date('2027-01-01T01:30:00Z');
test('combined reads use Monday in Fortaleza and only ERP counts',async()=>{
 const calls=[];
 const out=await runReadBundle('Mary, me mostre as reservas e as tarefas desta semana?', 'operator',async(name,args)=>{
  calls.push([name,args]);
  return name==='staff_booking_summary'?[{status:'CONFIRMED',booking_count:2}]:[{status:'open',task_count:3}];
 },now);
 assert.deepEqual(calls,[['staff_booking_summary',{p_from:'2026-12-28T03:00:00.000Z',p_to:'2027-01-04T03:00:00.000Z'}],
  ['mary_task_summary',{p_from:'2026-12-28',p_to:'2027-01-04'}]]);
 assert.match(out.reply,/Confirmadas: 2/);assert.match(out.reply,/Abertas: 3/);
});
test('calendar month rollover and leap year',async()=>{
 for(const [date,from,to] of [[now,'2027-01-01','2027-02-01'],[new Date('2024-01-31T12:00Z'),'2024-02-01','2024-03-01']]){
  let params;
  await runReadBundle('tarefas do próximo mês','manager',async(_,args)=>{params=args;return []},date);
  assert.deepEqual(params,{p_from:from,p_to:to});
 }
});
test('check every permission before reads and reject mixed periods',async()=>{
 const never=()=>assert.fail('unexpected query');
 assert.equal((await runReadBundle('reservas e contas aprovadas amanhã','operator',never)).status,403);
 for(const q of ['reservas hoje e tarefas amanhã','reservas este trimestre','tarefas e reservas de segunda','reservas e tarefas e clientes']){
  assert.match((await runReadBundle(q,'admin',never)).reply,/separe/);
 }
 assert.equal(readBundle('cancele reservas e tarefas'),null);
 assert.equal(readBundle('reservas hoje'),null);
});
