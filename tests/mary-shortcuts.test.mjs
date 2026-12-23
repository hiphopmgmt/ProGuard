import test from 'node:test';
import assert from 'node:assert/strict';
import {runShortcut} from '../apps/web/lib/mary-core.mjs';

test('personal shortcuts store only the authorized intent and period, then query current data',async()=>{
 let count=0;
 const rpc=async(name,args)=>{
  if(name==='mary_task_summary')return [{task_count:++count,status:'open'}];
  assert.equal(name,'mary_read_shortcut');
  if(args.p_action==='save'){
   assert.deepEqual(args,{p_action:'save',p_label:'rotina',p_intent:'tasks',p_period:'today'});
   return true;
  }
  return {intent:'tasks',period:'today'};
 };
 assert.match(await runShortcut('Ensinar atalho | Rotina | tarefas hoje','operator',rpc),/salvo/);
 assert.match(await runShortcut('Atalho | rotina','operator',rpc),/Abertas: 1/);
 assert.match(await runShortcut('Atalho | rotina','operator',rpc),/Abertas: 2/);
});
test('shortcuts cannot store writes, access finance after downgrade or execute arbitrary tools',async()=>{
 for(const target of ['pague 10','contas aprovadas hoje','criar cliente | nome','tarefas e reservas']){
  await runShortcut('ensinar atalho | teste | '+target,'operator',()=>assert.fail());
 }
 for(const intent of ['obligations','create_booking_hold','knowledge']){
  await assert.rejects(runShortcut('atalho | rotina','operator',async()=>({intent,period:'today'})));
 }
});
