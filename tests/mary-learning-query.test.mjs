import test from 'node:test';
import assert from 'node:assert/strict';
import {learningCommand,learningReply} from '../apps/web/lib/mary-learning-query.mjs';
const now=new Date('2026-12-11T18:20:00Z');
const report={days:7,as_of:now.toISOString(),topics:[{department:'Marina',topic:'boat',pending:1,cases:4},{department:'Marina',topic:'jetski',pending:3,cases:3}]};
test('learning report uses bounded explicit read-only commands',()=>{assert.deepEqual(learningCommand('Mary, lacunas de conhecimento | 15'),{days:15,valid:true});assert.equal(learningCommand('relatório de aprendizado | 31').valid,false);assert.equal(learningCommand('publique lacunas de conhecimento'),null);});
test('learning prioritizes unresolved demand and requires approved publication',()=>{const r=learningReply(report,7,now);assert.ok(r.indexOf('Jet ski')<r.indexOf('Passeios'));assert.match(r,/Nenhuma publicação executada/);});
test('rejects conflicting counts, duplicate groups, stale evidence, wrong window',()=>{assert.throws(()=>learningReply({...report,topics:[{...report.topics[0],pending:5}]},7,now));assert.throws(()=>learningReply({...report,topics:[report.topics[0],report.topics[0]]},7,now));assert.throws(()=>learningReply(report,7,new Date('2026-12-11T18:30:00Z')));assert.throws(()=>learningReply(report,30,now));});
