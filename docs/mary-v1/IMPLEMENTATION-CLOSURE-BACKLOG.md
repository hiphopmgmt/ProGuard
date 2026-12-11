# Mary v1.0 — implementation closure backlog

Owner direction (2026-12-11): lift the feature freeze as a development sequencing restriction. Parallel implementation of remaining discovery scope is permitted. Existing production release, privacy, security, financial approval, provider and commercial data gates remain unchanged. Do not circumvent a tool security restriction.

## Evidence from this sprint
- Added isolated Sandbox charge ledger, persistent event inbox, lease claim/finish, event replay check and sticky review in supabase/drafts/asaas-sandbox-ledger.sql. No runtime grants; draft only.
- Added parameterized repository and transport-neutral charge/event coordinator in apps/api/src/asaas-sandbox-coordinator.mjs; webhook acknowledgement follows successful durable enqueue.
- PostgreSQL rollback regressions passed, including preliminary PAYMENT_CONFIRMED observation followed by PAYMENT_RECEIVED evidence, invalid amount, conflicting replay, lost lease and no retry of uncertain charge creation. No real data persisted.
- Seven coordinator tests passed in CI at fe36a340. Subsequent observation correction (7fbd389) passed SQL regression; final CI/build pending at time of this record.
- No Sandbox connection or public endpoint, actual charge, customer communication, live financial settlement or production release occurred.

## Closure matrix (all P0 unless noted)
| # | Workstream | Acceptance evidence / current state |
|---|---|---|
| 1 | Memory contextual | Apply reviewed migration, live 3h34 follow-up, interruption/resume, ambiguity, corrections and isolation. Candidate tested, not active. |
| 2 | Persistent customer memory | Consent at retrieval AND send, revocation, expiry, preference and episode storage, verified identity; private-history automatic replies disabled pending review. |
| 3 | Knowledge/RAG | Approved source ingestion, hybrid retrieval, conflict and freshness policy, citations internally, HITL when unknown; public KB enabled, broader scope unverified. |
| 4 | Catalog | Verified fleet, capacity, schedule, resources, rates, cancellation and per-service payment policies; 0/10 services and 0/5 resources active. |
| 5 | Booking | Atomic resource holds, compound bookings, capacity, late-payment reconciliation, cancellation/rescheduling, authorized human confirmation; partial. |
| 6 | Asaas | Isolated ledger/adapter/coordinator tested; approve dedicated Sandbox role, migrate, configure separate credentials, expose authenticated webhook, worker, provider E2E, reconciliation. No live activation. |
| 7 | Finance | Scoped authorized reports, records and cash closing, MFA, segregation, exact ledger reconciliation, audit; partial. |
| 8 | Nautical movement | Apply reviewed migration; conflict-free launch/haul-out and physical operator confirmation, fuel/hours and audit; candidate tested. |
| 9 | Nautical garage/maintenance | Berth compatibility, work orders, care, maintenance, inventory, checklists, safety blocks and incident workflows; incomplete acceptance. |
| 10 | Documents/media | Private upload, attachment review, OCR extraction, expiry, versioning, legal-field validation; incomplete. |
| 11 | WhatsApp | Verify real delivery/read, media, text, consent, session limits, failures and retries; enabled, 20 accepted, 0 delivered/read in audit. |
| 12 | Audio | Transcription configuration and queue, native replies, voice identity and calls if approved; 0 recorded jobs. |
| 13 | Instagram | Authorize account, verify direct messages and channel isolation; inactive. |
| 14 | CRM/sales | Verified lead profile, scoring, follow-up, objection and preference handling; partial. |
| 15 | HITL/learning | Route 10 pending handoffs to accountable staff, approved knowledge updates and feedback; do not auto-close without evidence. |
| 16 | Proactive intelligence | Scheduler, service/maintenance alerts, opt-outs and message windows; incomplete acceptance. |
| 17 | Security/privacy | RBAC/RLS, MFA, retention, consent, audit, prompt injection, concurrency, secrets, independent review. |
| 18 | ERP UX | Wire approved workflows, loading/errors, responsive views, no mock actions; browser acceptance pending. |
| 19 | Release | Migration drift, exact-SHA CI and Vercel preview, Railway worker and browser smoke tests, rollback and backups, production authorization. |
| 20 | Final PRD traceability | Recover full original discovery; reconcile every criterion and record acceptance. No unsupported 100% declaration. |

Latest live audit (2026-12-11 12:16 UTC): no contextual/nautical/episodic migrations active, 0 customer memory events, 0 release attestations. None of these facts is changed by a preview build.
