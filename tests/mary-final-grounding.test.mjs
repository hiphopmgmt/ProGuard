import test from 'node:test';
import assert from 'node:assert/strict';
import {knowledgeReply,localDecision,executeCore} from '../apps/web/lib/mary-core.mjs';

test('ambiguous internal knowledge never silently chooses a policy',async()=>{
 const rows=[{title:'Marina',answer:'Texto A',source_reference:'A1'},{title:'Garagem',answer:'Texto B',source_reference:'B1'}];
 const reply=knowledgeReply(rows);
 assert.match(reply,/Marina · A1/);assert.match(reply,/Garagem · B1/);
 assert.doesNotMatch(reply,/Texto [AB]/);
 assert.equal((await executeCore({intent:'knowledge',period:'today'},'manager','base de conhecimento: regras',async()=>rows)).reply,reply);
 assert.throws(()=>knowledgeReply([{...rows[0],source_reference:' '}]));
 assert.match(knowledgeReply([rows[0],rows[0]]),/Texto A/);
});

test('unsupported filters never silently return a general summary',async()=>{
 for(const q of ['Quantas reservas hoje e amanhã?','Quais são as tarefas da semana passada?', 'Quantas reservas por cliente?','Quais são as minhas tarefas abertas?','Quantas reservas confirmadas hoje?']){
  const p=localDecision(q);
  assert.equal(p.intent,'none',q);
  await executeCore(p,'operator',q,()=>assert.fail('unexpected ERP read'));
 }
});
