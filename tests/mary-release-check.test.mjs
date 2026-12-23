import test from 'node:test';
import assert from 'node:assert/strict';
import {releaseCheck} from '../apps/api/src/mary-release-check.mjs';
const now=new Date('2026-12-11T18:20:00Z');
const evidence={observed_at:now.toISOString(),database:{context_migration:false,nautical_migration:false,repeat_history_migration:false,public_knowledge_enabled:true},catalog:{services_total:10,resources_total:5,services_active:0,services_active_priced:0,resources_active:0,jetski_resources_active:0},channels:{whatsapp_enabled:true,instagram_enabled:false,outbound_accepted:20,outbound_delivered_or_read:0,outbound_uncertain:0,audio_jobs_total:0,audio_jobs_transcribed:0},operations:{memory_events:0,pending_handoffs:10,release_check_attestations:0}};
test('readiness SQL result is accepted and no-go has nonzero exit code',()=>{const r=releaseCheck(JSON.stringify([{readiness_evidence:evidence}]),now);assert.equal(r.exitCode,2);assert.equal(r.result.status,'NO_GO');assert.equal(r.result.gates.find(g=>g.id==='context').status,'blocked');});
test('malformed, oversized and future evidence fail closed',()=>{for(const value of ['{}','[]','not json','x'.repeat(65537),JSON.stringify({...evidence,observed_at:'2027-01-01T00:00:00Z'})])assert.throws(()=>releaseCheck(value,now));});
test('positive evidence is still manual review, never go',()=>{const e={...evidence,semantic:{at:evidence.observed_at,total:6,passed:6,failed:0},database:{...evidence.database,context_migration:true,nautical_migration:true,erp_integration:true},catalog:{...evidence.catalog,services_active:1,services_active_priced:1,resources_active:1,jetski_resources_active:1},channels:{...evidence.channels,instagram_enabled:true,instagram_delivered_or_read:1,instagram_uncertain:0,expired_sends:0,outbound_delivered_or_read:1,audio_jobs_total:1,audio_jobs_transcribed:1},operations:{memory_events:1,pending_handoffs:0,release_check_attestations:1}};const r=releaseCheck(JSON.stringify(e),now);assert.equal(r.exitCode,0);assert.equal(r.result.status,'REVIEW_REQUIRED');});


test('CLI exits nonzero on missing evidence and on an actual no-go audit file',async()=>{
 const {spawnSync}=await import('node:child_process');
 const {mkdtempSync,writeFileSync,rmSync}=await import('node:fs');
 const {tmpdir}=await import('node:os');const {join}=await import('node:path');const {fileURLToPath}=await import('node:url');
 const script=fileURLToPath(new URL('../apps/api/src/mary-release-check.mjs',import.meta.url));
 const dir=mkdtempSync(join(tmpdir(),'mary-release-'));
 try{
  const file=join(dir,'evidence.json');
  writeFileSync(file,JSON.stringify({...evidence,observed_at:new Date().toISOString()}));
  const blocked=spawnSync(process.execPath,[script,file],{encoding:'utf8',timeout:10000});
  assert.equal(blocked.status,2);assert.equal(JSON.parse(blocked.stdout).status,'NO_GO');
  const missing=spawnSync(process.execPath,[script],{encoding:'utf8',timeout:10000});
  assert.equal(missing.status,1);assert.match(missing.stderr,/No release authorization/);
 }finally{rmSync(dir,{recursive:true,force:true});}
});
