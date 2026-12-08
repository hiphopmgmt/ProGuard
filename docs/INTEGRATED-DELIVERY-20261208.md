# Integrated delivery and release status — 2026-12-08

Status: development preview, not a 100% completion or production release. ERP and Mary are in staged implementation.

## Changes in this session
- 6f6701d: approved knowledge retrieval, scoped staff inbox and idempotent handoff to review queue. PostgreSQL lexical retrieval, not semantic RAG/GraphRAG.
- 657b4df: authenticated real-data CRM, tasks, finance drafts/obligations, knowledge and inbox pages; direct Supabase user-session access with RLS instead of requiring an unavailable separate NestJS host for these operations.
- 5c06e80: real reservation calendar/list, scoped resource lookup, temporary holds and dashboard. Calendar uses the reservation list, not the full intended interactive calendar design.
- 502bae7: service/resource/pricing management and publication gates. Real catalog data remains to be configured.
- 854959d: independently reviewed manual financial settlement requests, immutable cash movement records, partial balances, exact read-only Mary summaries. Does not initiate transfers, reconcile bank feeds or supply a complete accounting ledger.

- 2b3de59: staff-approved booking terms and receivable draft, confirmation after independent manual settlement, late-payment reconciliation branch, check-in/start/complete and manager cancellation controls. No payment gateway, automatic refund, or real commercial data.
- b33c31d: secret-free CI workflow with Node 22, pinned pnpm, root/web tests and both builds.

## Validation evidence
Four hosted SQL smoke suites passed with synthetic users/data and rollback:
1. Knowledge publication/retrieval, independent review, cross-department denial, inbound handoff idempotency.
2. Catalog creation, compatible resource and price publication gates, staff read and operator write denial.
3. Settlement submission/review replay, independent verification, no cash posting while pending, partial balance, oversettlement rejection, immutable movement and scoped access.
4. Booking commercial terms, unpaid confirmation denial, verified linked payment confirmation, replay, role-gated cancellation and check-in/start/complete. Late-payment reconciliation exists in code but was not independently smoke-tested.
Supabase: 28 tables, all RLS enabled; 17 INFO findings for intentionally private tables without client policies, no other findings returned. Only the 10 preexisting departments contain rows. No complete security, concurrency, load, actual MFA or browser acceptance test claimed.

## Deployment recovery
Vercel ignored builds by configuration. Changed build gate to permit only develop previews, root apps/web, Node 22, pnpm pinned to 10.15.1 via npx. Fixed npm registry ERR_INVALID_THIS from the prior pnpm invocation. Retained Vercel SSO protection. Configured preview-only Supabase public URL and publishable key, disabled external AI classifier. No production deployment or privileged key configured. Verified READY Next.js build of commit 502bae7 at https://proguard-mfvtprll4-hiphopmgmt.vercel.app. Financial commit 854959d and validation commit b33c31d reached READY. Protected preview of b33c31d: https://proguard-p30v17nio-hiphopmgmt.vercel.app. GitHub Actions run 48059506211 completed successfully, including root unit tests, web unit tests, NestJS build and Next.js build. Booking lifecycle commit 2b3de59 was subsequently pushed, with its own preview and CI run 48059980703; check their current status. The Vercel log confirms Next.js compilation/typecheck, but does not independently evidence all requested Node and NestJS checks; do not claim that they passed.

## Remaining release blockers
- No authorized administrative membership or real operational data; bootstrap and verify login and MFA with approved staff, set signup restrictions and retention.
- Original discovery and starter archive not completely recovered. Reconcile exact requirements before acceptance.
- Booking: staff-approved terms and independent manual-payment confirmation now exist, with lifecycle transitions and no automatic refunds; still missing composite/capacity reservations, waitlist, gateway verification, full quote and remainder billing, reschedule with preserved code aliases, complete cancellation/refund review, auto-expiry scheduling, maintenance/weather blocks, full interactive calendar, pricing policies and E2E.
- Finance: real receipt file storage and extraction, duplicate proof/reconciliation controls, bank/gateway settlement integration, accounting ledger, DRE, close, tax/compliance and actual executive metrics. Manual settlement is an independent staff attestation, not gateway confirmation; evidence reference only, no attached document validation. No real money was moved.
- Remaining business domain modules: sales, vessel/garage/care operations, restaurant, lodging, events/licensing, supplier procurement, inventory, HR, marketing, assets, maintenance, documents, accounting, BI and automation. Sidebar presence is not module completion.
- Mary: external AI provider not enabled; multimodal analysis, semantic RAG, conversation memory, identity binding, human routing, outbound delivery and end-to-end Meta integration remain. WhatsApp and Instagram webhooks are code-only, disabled; no official accounts or provider credentials configured.
- NestJS deployment, n8n automation, scheduled workers/outbox, monitoring, privacy, full tests and production release gate.

Technical choices are reversible: user-session Supabase data path for operational UI, manual independent settlement verification, explicit knowledge lookup, preview-only deployment and disabled external AI. No production, real messages or paid provisioning performed.
