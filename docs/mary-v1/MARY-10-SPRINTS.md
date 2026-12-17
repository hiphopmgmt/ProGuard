# Mary delivery plan

Baseline 50295e18. Each sprint closes with reproducible evidence for the reviewed revision. Keep production changes, paid calls and customer sends subject to explicit approval.

| Sprint | Scope | Exit evidence |
| --- | --- | --- |
| 01 | Cognitive activation readiness | Isolated provider test passes 6/6, reviewed worker configuration and revision match, fresh certification recorded and approved controlled activation verified. |
| 02 | Conversation continuity | Verify 30-day expiry, 3-hour and 2-day follow-ups, reset, hash changes, lease expiry and sender/account/department isolation through claim and finish on an isolated database. |
| 03 | Durable memory and LGPD | Persist and retrieve approved preferences across sessions. Test correction, consent withdrawal, expiration, deletion and cross-customer denial. |
| 04 | CRM and identity | Verify sender ownership and permissions before reading vessels, history, negotiations and outstanding requests. Reject ambiguous matches and unauthorized access. |
| 05 | Language and knowledge | Evaluate Brazilian Portuguese multi-intent, ambiguity, injection, missing facts and changed prices. Require grounded answers or clarification and safe escalation. |
| 06 | ERP operations | Verify role-based service orders, fueling, maintenance, licensing and nautical requests with confirmation, audit, retry safety and human review. |
| 07 | Reservations | Test availability, approved prices, simultaneous allocation, cancellation and rescheduling. No double allocation or unconfirmed promise. |
| 08 | Payments | Test Asaas sandbox, on-site payment rules, duplicate notifications, reversal and reconciliation. Never infer payment from a booking. |
| 09 | Channels and handoff | Verify authorized WhatsApp and Instagram delivery, audio transcription, retries, uncertain sends, queue ownership and human takeover/resume in controlled accounts. |
| 10 | Release | Run full regression, RLS, concurrency, recovery and rollback drills. Review exact revision CI, signoffs and pilot metrics before staged expansion. |

## Sprint 01 execution

On 2026-12-17 UTC, the read-only proguard-dev audit returned NO_GO. Last semantic_v3 was 6/6 on December 11. Semantic jobs and memory events were zero. Pending handoffs were 22. Context, nautical, Instagram, audio and attestation checks also blocked. Railway worker deployment success alone does not identify the database or prove provider access.

Run node apps/api/src/mary-probe.mjs for offline configuration checks. For an approved provider test in a secure environment with the explicit model, key, privacy authorization and MARY_SEMANTIC_SMOKE=true, append --live. This makes six synthetic requests with provider storage disabled. It never starts the worker or persists certification. Keep the worker separate from this environment. Record revision, model, time and aggregate result. Verify the existing worker certification mechanism in isolation with customer traffic disconnected before activation. Do not insert a passing record manually.

Run readiness-audit.sql and feed its JSON to node apps/api/src/mary-release-check.mjs within five minutes. The proposed freshness policy requires the latest semantic_v3 record to pass 6/6 within 24 hours. This aggregate cannot identify a build. Verify revision separately. A failure blocks rollout. For an approved pilot, restore the prior worker revision and semantic flag on regression, then verify deterministic processing and reconcile pending leases before retry.

Coverage in tests/mary-probe.test.mjs, tests/mary-semantic.test.mjs and tests/mary-release*.test.mjs. Local suite passed 216 tests using simulated provider responses. Local configuration blocked on missing approval, key and model. Live verification and activation remain open.
