import test from 'node:test';
import assert from 'node:assert/strict';
import {evaluateRelease} from '../apps/api/src/mary-release-gates.mjs';
const now=new Date('2026-12-11T18:20:00Z');
const e={observed_at:'2026-12-11T18:19:59Z',database:{context_migration:false,nautical_migration:false,repeat_history_migration:false,public_knowledge_enabled:true},catalog:{services_total:10,services_active:0,services_active_priced:0,resources_total:5,resources_active:0,jetski_resources_active:0},channels:{whatsapp_enabled:true,instagram_enabled:false,outbound_accepted:20,outbound_delivered_or_read:0,outbound_uncertain:0,audio_jobs_total:0,audio_jobs_transcribed:0},operations:{memory_events:0,pending_handoffs:10,release_check_attestations:0}};
test('accepted messages and an enabled channel do not prove delivery',()=>{const r=evaluateRelease(e,now);assert.equal(r.status,'NO_GO');assert.equal(r.gates.find(g=>g.id==='whatsapp').status,'blocked');assert.equal(r.gates.find(g=>g.id==='knowledge').status,'evidence_present');});
test('inconsistent audit and future timestamp fail closed',()=>{assert.throws(()=>evaluateRelease({...e,catalog:{...e.catalog,services_active:11}},now));assert.throws(()=>evaluateRelease({...e,observed_at:'2026-12-12T00:00:00Z'},now));});
test('positive evidence never grants automatic GO',()=>{const positive={semantic:{at:e.observed_at,total:6,passed:6,failed:0},...e,database:{...e.database,context_migration:true,nautical_migration:true,erp_integration:true},catalog:{...e.catalog,services_active:1,services_active_priced:1,resources_active:1,jetski_resources_active:1},channels:{...e.channels,instagram_enabled:true,instagram_delivered_or_read:1,instagram_uncertain:0,expired_sends:0,outbound_delivered_or_read:1,audio_jobs_total:1,audio_jobs_transcribed:1},operations:{memory_events:1,pending_handoffs:0,release_check_attestations:1}};assert.equal(evaluateRelease(positive,now).status,'REVIEW_REQUIRED');assert.equal(evaluateRelease(positive,new Date('2026-12-11T18:30:00Z')).status,'NO_GO');});
test('missing, stale, future, incomplete and failed certifications block release',()=>{
 const ok={at:e.observed_at,total:6,passed:6,failed:0};
 for(const semantic of [null,{}, {...ok,at:'2026-12-10T18:19:58Z'}, {...ok,at:now.toISOString()}, {...ok,total:5,passed:5}, {...ok,passed:5,failed:1}]){
  const result=evaluateRelease({...e,semantic},now);
  assert.equal(result.gates.find(g=>g.id==='semantic_v3').status,'blocked');
 }
});
test('Instagram requires receipts and both channels require reconciliation',()=>{
 for(const [channels,id] of [
  [{instagram_enabled:true},'instagram'],
  [{instagram_enabled:true,instagram_delivered_or_read:1,instagram_uncertain:1},'instagram'],
  [{expired_sends:1},'delivery_leases']
 ]){
  const r=evaluateRelease({...e,channels:{...e.channels,...channels}},now);
  assert.equal(r.gates.find(g=>g.id===id).status,'blocked');
 }
});
test('missing or partial ERP integration cannot clear release review',()=>{
 for(const erp_integration of [undefined,false,'true']){
  const r=evaluateRelease({...e,database:{...e.database,erp_integration}},now);
  assert.equal(r.gates.find(g=>g.id==='erp_integration').status,'blocked');
 }
});
