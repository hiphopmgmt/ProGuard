# Twelve-gate release closure — 2026-12-11

Status: NO_GO. Do not represent preliminary evidence as full production acceptance.

## Verified operational evidence
- Supabase read-only audit at 2026-12-11 18:48 UTC: 23 accepted WhatsApp messages, all 23 have provider_status delivered and exact matching delivery receipt (channel, account, recipient, provider ID, sender); zero uncertain WhatsApp sends. The previous audit incorrectly queried the internal processing status. The audit has been corrected and rerun. Raw delivery-event count is not unique delivered messages.
- Railway mary-api and mary-worker are online, one running replica each, no recent failures, current deployment commit 8fdef2c32b95cbe48bbeb52198e88d6e6b3d0bb7 (develop). No runtime modification performed.
- Audio-related variable names exist on the worker (including provider credentials and enable flag); values redacted, no proof of valid credentials. One audio inbound with media reference reached review_required; no audio jobs or verified transcriptions.
- Two more recent develop migrations, 20261211184041 and 20261211184122, are already registered on the database; they replace mary_contextual_turn with a 2-hour lookup. Older persistent-context migration has not been applied. Forward reconciliation draft at supabase/drafts/mary-context-forward-reconciliation.sql combines 30-day scoped memory, reset/correction/greeting logic with operational intent priority and fuel-price follow-up. Combined rollback regression executed successfully on current database, including both prior nautical tests and four context/greeting/forward test scripts. No persistent changes. Draft is not a migration; requires reviewed forward migration ordering, not applying old SQL over current deployment.
- Security advisors returned INFO RLS enabled without policy and WARN leaked password protection disabled; review intentional private-table restrictions, and verify availability of password protection before enabling. No security settings changed.

| Gate | Status | Concrete completion requirement |
|---|---|---|
| fresh_audit | evidence_present | Re-run corrected read-only query at final review |
| context | blocked | Reviewed forward migration, approved application and verified live continuity/greeting |
| nautical | blocked | Reviewed bounded operations migration, authorized application and operational acceptance |
| knowledge | evidence_present | Published public KB enabled; full knowledge completeness is separate acceptance |
| catalog | blocked | Actual service rates, capacities, approved terms and resources; 0/10 active and 0/5 resources |
| jetski | blocked | Actual resource count/IDs, availability and approved terms; published R$750/h is not inventory |
| whatsapp | evidence_present | Verified delivery receipts, no uncertainty; broader E2E remains separate |
| instagram | blocked | Authorized account and channel credentials, webhook subscription and real test |
| audio | blocked | Authorized new test voice message, validate queue/transcription, native reply/calls separate scope |
| memory | blocked | Verified identity/consent, persistent write/read and revocation tests; no fabricated events |
| handoff | blocked | 10 pending cases (8 unknown, 1 booking, 1 media); assigned humans review and resolve with actual evidence |
| attestation | blocked | Independent documented acceptance after actual E2E; no false attestation |

The original gate model is preliminary only: 3/12 signals present at the audit instant, nine blocked. Asaas sandbox runtime, full PRD traceability and integrated WhatsApp operational tools remain release dependencies outside these 12 signals. Never enable the provider, activate imaginary inventory, close actual handoffs without evidence, fabricate memory or release attestations, or bypass a blocked migration to change a metric.
