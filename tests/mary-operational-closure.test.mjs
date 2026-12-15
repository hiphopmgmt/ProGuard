import test from 'node:test';
import assert from 'node:assert/strict';
import {operationsCommand,runOperationsCommand,workOrderArgs,knowledgeQueries,knowledgeReply,documentSummary,checklistText} from '../apps/web/lib/mary-operational-closure.mjs';
const id='7d4d4272-a44d-48b3-a465-ef66080bf71b',dept='d16c1a38-cf0d-4b30-9fb5-1d5a6b3a6c7d',actor='8a1fd8d2-f21a-4d2d-ade4-805712138ed1';
const now=new Date('2026-12-11T12:00:00Z');
const asset={id,department_id:dept,category:'vessel',status:'active'};
const cmd=s=>operationsCommand(s);
const run=(s,repo,role='operator')=>runOperationsCommand(cmd(s),role,actor,repo,now);
test('exact command parsing and role gates',async()=>{
 assert.equal(cmd('Mary, manutenções pendentes').intent,'maintenance');assert.equal(cmd('delete manutenção'),null);
 assert.equal((await run('Manutenções pendentes',{},'finance')).status,403);
 assert.equal((await run('Documentos a vencer',{},'operator')).status,403);
});
test('maintenance pending and overdue derived from real rows, not assumed',async()=>{
 const r=await run('Manutenções pendentes',{maintenance:async()=>[{id,title:'Revisão de motor',status:'planned',priority:'normal',planned_end:'2026-12-10T12:00:00Z'}]});
 assert.match(r.reply,/Atrasada/);assert.match(r.reply,/Revisão de motor/);
 await assert.rejects(run('Manutenções pendentes',{maintenance:async()=>[{id,status:'completed'}]}));
});
test('care request uses existing asset and deterministic idempotency key',async()=>{
 const c=cmd('Zeladoria náutica | '+id+' | lavagem | Limpar casco | tarefa-1');
 const a=workOrderArgs(c,asset,actor),b=workOrderArgs(c,asset,actor);
 assert.deepEqual(a,b);assert.equal(a.p_asset,id);assert.equal(a.p_dept,dept);assert.equal(a.p_priority,'normal');
 let called=0;const r=await run('Zeladoria náutica | '+id+' | lavagem | Limpar casco | tarefa-1',{asset:async()=>asset,workOrder:async args=>{called++;assert.deepEqual(args,a);return id;}});
 assert.equal(called,1);assert.match(r.reply,/execução ainda precisa/);
});
test('retired, non-vessel and missing asset cannot create work orders',async()=>{
 const s='Zeladoria náutica | '+id+' | lavagem | Limpar casco | tarefa-1';
 for(const a of [null,{...asset,status:'retired'},{...asset,category:'vehicle'}]){
  assert.ok((await run(s,{asset:async()=>a,workOrder:()=>assert.fail('write called')})).status>=400);
 }
});
test('incident becomes work order only; critical is not an automatic release',async()=>{
 const r=await run('Registrar avaria náutica | '+id+' | critical | Casco avariado | incidente-1',{asset:async()=>asset,workOrder:async a=>{assert.equal(a.p_priority,'critical');assert.match(a.p_description,/não verificada/);return id;}});
 assert.match(r.reply,/interrompa a operação/);assert.match(r.reply,/Nenhum bloqueio ou liberação/);
 await assert.rejects(run('Registrar avaria náutica | '+id+' | high | Casco avariado | incidente-1',{asset:async()=>asset,workOrder:async()=>null}));
});
test('garage uses future local interval and verified garage service only',async()=>{
 const s='Vagas náuticas | '+id+' | 2026-12-12T09:00 | 2026-12-12T10:00';
 const r=await run(s,{garageService:async()=>({id,kind:'garagem',name:'Guarda'}),garageCandidates:async(i,start,end)=>{assert.equal(i,id);assert.equal(start,'2026-12-12T12:00:00.000Z');assert.equal(end,'2026-12-12T13:00:00.000Z');return [{id,name:'Vaga 1'}];}});
 assert.match(r.reply,/Vaga 1/);assert.match(r.reply,/Nenhuma vaga foi reservada/);
 assert.equal((await run(s,{garageService:async()=>({id,kind:'lancha'}),garageCandidates:()=>assert.fail('query called')})).status,404);
 assert.equal((await run('Vagas náuticas | '+id+' | 2026-02-30T09:00 | 2026-12-12T10:00',{})).status,400);
});
test('checklists explicitly require observed evidence and no completed claims',()=>{
 assert.match(checklistText('checklist'),/Nenhum item marcado/);assert.match(checklistText('checklist_return'),/avarias/);
});
test('document date horizon and severity, only approved records',async()=>{
 const rows=[{id,title:'Certificado',status:'approved',expires_on:'2026-12-11'}];
 const r=await run('Documentos a vencer | 30',{documents:async cutoff=>{assert.equal(cutoff,'2027-01-10');return rows;}},'manager');
 assert.match(r.reply,/Vence hoje/);assert.match(r.reply,/não comprova regularidade/);
 assert.throws(()=>documentSummary([{...rows[0],status:'draft'}],'2026-12-11',30));
 assert.throws(()=>documentSummary([{...rows[0],expires_on:'2027-03-01'}],'2026-12-11',30));
});
test('knowledge expands only known aliases, deduplicates and preserves approved sources',async()=>{
 assert.deepEqual(knowledgeQueries('Qual preço de moto aquática?'),['Qual preço de moto aquática?','jet ski']);
 const k={id,title:'Moto aquática',answer:'Informação aprovada',source_reference:'Política 1'};
 const r=await run('Pesquisar conhecimento | moto aquática',{knowledge:async()=>[k]});
 assert.equal((r.reply.match(/Fonte: Política 1/g)||[]).length,1);
 assert.match(knowledgeReply([k],'restaurante'),/Não encontrei/);
 assert.throws(()=>knowledgeReply([k,{...k,answer:'Divergente'}],'moto'));
});

test('reported inspection stores all six outcomes and critical failures are not releases',async()=>{
 const command='Registrar checklist náutico | '+id+' | descida | ok,ok,falha,ok,nao_aplicavel,ok | Motor com ruído | inspeção-1';
 const r=await run(command,{asset:async()=>asset,workOrder:async a=>{assert.equal(a.p_priority,'critical');assert.match(a.p_description,/3\. .*falha/);assert.match(a.p_description,/5\. .*nao_aplicavel/);return id;}});
 assert.match(r.reply,/Interrompa a operação/);assert.match(r.reply,/Nenhuma liberação/);
 assert.equal((await run(command.replace('ok,ok,falha,ok,nao_aplicavel,ok','ok,ok'),{asset:async()=>asset,workOrder:()=>assert.fail('write called')})).status,400);
});
test('document renewal creates a scoped work order, never changes validity',async()=>{
 const c='Solicitar renovação documental | '+id+' | Obter nova via | doc-1';
 const d={id,department_id:dept,title:'Certificado',expires_on:'2026-12-20',status:'approved'};
 assert.equal((await run(c,{},'operator')).status,403);
 const r=await run(c,{document:async()=>d,workOrder:async a=>{assert.equal(a.p_dept,dept);assert.match(a.p_description,/2026-12-20/);return id;}},'manager');
 assert.match(r.reply,/permanecem inalterados/);
 assert.equal((await run(c,{document:async()=>({...d,status:'draft'}),workOrder:()=>assert.fail('write called')},'manager')).status,404);
});
test('known alias can retrieve a relevant source with different wording',()=>{
 const k={id,title:'Jet ski',answer:'Condições de aluguel',source_reference:'Política'};
 assert.match(knowledgeReply([k],'moto aquática'),/Jet ski/);
});
