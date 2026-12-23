// Read-only evaluation of the sanitized readiness-audit.sql result.
// An absence of blockers is only eligibility for manual review, never GO.
const count=v=>Number.isSafeInteger(v)&&v>=0;
const boolean=v=>typeof v==='boolean';
export function evaluateRelease(e,now=new Date()){
 if(!e||!e.database||!e.catalog||!e.channels||!e.operations||typeof e.observed_at!=='string')throw Error('Invalid readiness evidence');
 const d=e.database,c=e.catalog,h=e.channels,o=e.operations;
 for(const k of ['context_migration','nautical_migration','repeat_history_migration','public_knowledge_enabled'])if(!boolean(d[k]))throw Error('Invalid database evidence');
 for(const k of ['services_total','resources_total','services_active','resources_active','services_active_priced','jetski_resources_active'])if(!count(c[k]))throw Error('Invalid catalog evidence');
 for(const k of ['whatsapp_enabled','instagram_enabled'])if(!boolean(h[k]))throw Error('Invalid channel evidence');
 for(const k of ['outbound_accepted','outbound_uncertain','outbound_delivered_or_read','audio_jobs_total','audio_jobs_transcribed'])if(!count(h[k]))throw Error('Invalid channel count');
 for(const k of ['memory_events','pending_handoffs','release_check_attestations'])if(!count(o[k]))throw Error('Invalid operations count');
 if(c.services_active>c.services_total||c.resources_active>c.resources_total||c.services_active_priced>c.services_active||c.jetski_resources_active>c.resources_active||h.audio_jobs_transcribed>h.audio_jobs_total)throw Error('Inconsistent evidence');
 const age=now.valueOf()-Date.parse(e.observed_at);if(!Number.isFinite(age)||age<-5000)throw Error('Invalid evidence time');
 const gates=[];
 const s=e.semantic;
 const elapsed=typeof s?.at==='string'?Date.parse(e.observed_at)-Date.parse(s.at):NaN;
 const gate=(id,pass,detail)=>gates.push({id,status:pass?'evidence_present':'blocked',detail});
 gate('fresh_audit',age<=300000,'Readiness evidence must be collected within five minutes.');
 gate('semantic_v3',elapsed>=0&&elapsed<=86400000&&s.total===6&&s.passed===6&&s.failed===0,'Latest semantic_v3 requires six passes within 24 hours of audit.');
 gate('context',d.context_migration,'Context migration present');
 gate('nautical',d.nautical_migration,'Bounded nautical migration present');
 gate('erp_integration',d.erp_integration===true,'CRM, language, reservation, sandbox evidence, shortcut and active handoff checks');
 gate('knowledge',d.public_knowledge_enabled,'Published public knowledge enabled');
 gate('catalog',c.services_active>0&&c.services_active_priced>0&&c.resources_active>0,'Active priced services and reservable resources');
 gate('jetski',c.jetski_resources_active>0,'Active jet ski resource');
 gate('whatsapp',h.whatsapp_enabled&&h.outbound_delivered_or_read>0&&h.outbound_uncertain===0,'Channel enabled and delivery evidence recorded, no uncertain send in audit');
 gate('instagram',h.instagram_enabled&&count(h.instagram_delivered_or_read)&&h.instagram_delivered_or_read>0&&h.instagram_uncertain===0,'Instagram enabled with matching receipts and no uncertain sends');
 gate('delivery_leases',h.expired_sends===0,'No expired or untracked sending leases');
 gate('audio',h.audio_jobs_transcribed>0,'Recorded successful transcription');
 gate('memory',o.memory_events>0,'Persistent customer memory evidence recorded');
 gate('handoff',o.pending_handoffs===0,'Pending handoffs require review');
 gate('attestation',o.release_check_attestations>0,'Release attestations present, not necessarily complete');
 return {observed_at:e.observed_at,status:gates.some(g=>g.status==='blocked')?'NO_GO':'REVIEW_REQUIRED',gates,notice:'No automatic production authorization. Exact-SHA CI, approved policies, provider E2E, concurrency, security, recovery and human signoff remain required.'};
}
