# Mary v1.0 — release closure evidence and go/no-go

Status: **NO-GO** for full v1.0. Release candidate is partial; no production promotion, payment, outbound message or permanent test fixture was created in this sprint. The original complete discovery archive is not recovered; see PRD-RECOVERY-AND-RELEASE-GAPS.md. Do not equate the present release candidate with full discovery acceptance.

## Consolidated implementation
- 20261211022327_nautical_mary_bounded_operations.sql and matching Mary ERP tool contract: fuel volume/percentage, capacity checks, four engine-hour fields, scheduling requests, protected fields, verified staff, replay protection.
- 20261211040826_mary_persistent_service_context.sql: recover same-thread context from prior contextual state and earlier public FAQ responses; bounded 30-day lookback; preserve service, date, duration, party; switch explicit service; clear stale date, scope and human takeover checks. Deterministic matching only, not arbitrary semantic dialogue or permanent customer preference extraction. Meta session limits remain separate.
- Combined PostgreSQL rollback execution of both migrations and the three regression scripts passed. Synthetic inbound cases exercised the actual database dispatch functions, not the external provider. No real data persisted. This is not a deployment or build result.
- Existing Jet Ski published knowledge: BRL 750/hour, one-hour minimum, motonauta license, Pix. No active transactional price or resource.

## Live-state audit (2026-12-11)
- WhatsApp mapped and outbound enabled; 25 inbound review_required and 19 outbound accepted. Provider acceptance is not proof of delivery/read. Instagram not active.
- 10 catalog services, zero active; five booking resources, zero active; no active priced service.
- Ten pending handoff cases; no audio job records; no customer memory event records; no release-check attestations.
- Both candidate migrations absent from active database at audit. Earlier definitive memory migration was blocked by tooling; do not bypass. Release must follow authorized deployment review.
- Vercel production has a READY deployment from develop; new release candidate build and browser acceptance not established.

## Required closure gates
| Gate | Evidence required | Status |
|---|---|---|
| Context | apply reviewed migration, repeat screenshot scenario live, restart/resume, multi-topic and correction cases | candidate rollback passed; not live |
| Memory intelligence | real retrieval of consented customer history, preferences and episodic facts with expiry/correction and isolation; flexible language, no invention | incomplete |
| Nautical | reviewed migrations and UI, actual WhatsApp operator role tests; docs upload/review, resource conflicts, garage, checklist, maintenance, incident and inventory coverage | partial |
| Catalog | approved resources and commercial terms, actual availability, cancellation rules | blocked on verified operational data |
| Reservations | atomic holds, composition, dates and capacity, payment confirmation, cancellation/rebooking, contention tests | incomplete |
| Payments | approved Pix account/gateway, verified payment event, duplicate protection and no fabricated settlement | incomplete |
| Omnichannel | real WhatsApp text/audio/media and delivery verification; Instagram authorization, opt-out and human handoff | partial |
| Voice | transcription E2E, native outbound audio and calls (if in approved v1 scope) | incomplete |
| Finance | verified role/MFA and department permissions, actual reports, approved write boundaries, reconciliation | incomplete |
| Privacy and security | cross-customer and staff authorization, retention/erasure, audit, private files, prompt injection, independent review | incomplete |
| Operations | scheduler, alert routing, handoff resolution, monitoring, rollback, backup recovery and incident runbook | incomplete |
| Build/release | CI passing on exact candidate SHA, migration drift check, preview build and browser acceptance, production smoke tests | pending |

## Release order
1. Review exact candidate and rerun regression suite against an isolated database. Compare migration history; keep both historical migrations and current source consistent.
2. Review protected fields and permissions with manager; apply through approved release mechanism only.
3. Validate existing customer journeys, no duplicate or unauthorized actions; avoid sending test messages to real customers.
4. Activate only verified catalog data, authorized payment configuration and booking resources; verify provider acceptance and delivery independently.
5. Record acceptance evidence for each gate. No claim of 100% until all v1 requirements and test evidence are available.

## Tests
- docs/mary-v1/context-regression.sql
- docs/nautical-mega-sprint/database-regression.sql
- docs/nautical-mega-sprint/whatsapp-integration-regression.sql

These scripts use synthetic fixtures and must be run in a rollback transaction in an authorized test environment. Existing production data must not be changed by test execution.
