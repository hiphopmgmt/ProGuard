# Booking policy reconciliation — 2026-12-25

## Scope and baseline

- The exact development HEAD is e99cb26cacf4c061f88a5a46061a40f5fd5a5abe; legacy candidate HEAD is 50295e187cc792ac21ef195f83f32f9e8ae3a397.
- PR #5 is open, draft and not mergeable. Candidate is 151 commits ahead and 131 behind develop. Both histories are preserved; this isolated draft starts from develop, not a merge or force-push of PR #5.
- The prior candidate's approved human-confirmation contract (APPROVED-BUSINESS-DECISIONS.md) and owner-confirmed on-site Jet Ski Pix decision (COMMERCIAL-OWNER-CONFIRMATION.md) are the source of the targeted port. The complete original PRD has not been recovered. No new commercial data or permissions invented.
- Current develop already contains staff hold rescheduling (20261222030000), an Asaas sandbox evidence journal (20261222040000), and isolated booking/finance integration tests. Do not move legacy drafts into the migration directory or replace these forward implementations wholesale.

## Implemented / tested

Port the candidate booking package human-approval guard into the current develop baseline: payment evidence changes a valid hold to PENDING_PAYMENT, never CONFIRMED by itself. Human confirmation requires verified approval, valid allocation, nonexpired hold and verified payment or server-authorized pay-at-venue policy. An advance payment request requires valid allocation and is denied for on-site policy or existing verified payment. Inputs remain trusted internal facts; this is not a new authorization API.

Run `node --test packages/booking/booking.test.mjs`. Exact fetched develop code + expanded regression suite: 27 tests, 20 passed, 7 failed. Patched module + same suite: 27 passed, 0 failed, Node v24.24.0. Existing candidate 22 tests retained; 5 added. No live data, payment, customer message, provider call or SQL migration. Full workspace build/CI at the new revision pending at checkpoint creation. Existing develop and old candidate ERP validation runs were successful at their exact SHAs; those results do not certify this patch.

## Integration reconciliation backlog

18 paths changed on both histories since the common ancestor (this is an overlap inventory, not an assertion that every path has a textual conflict):

- apps/api/src/mary-release-check.mjs
- apps/api/src/mary-release-gates.mjs
- apps/api/src/mary-semantic.mjs
- apps/api/src/mary-whatsapp-audio.mjs
- apps/api/src/mary-worker.mjs
- apps/api/src/meta-communication.mjs
- apps/api/src/runtime-policy.mjs
- apps/api/src/runtime-worker.mjs
- apps/web/app/api/mary/route.ts
- apps/web/app/erp/autonomia-mary/actions.ts
- apps/web/app/erp/autonomia-mary/page.tsx
- apps/web/app/erp/layout.tsx
- apps/web/app/erp/shell.tsx
- apps/web/lib/mary-nautica.ts
- docs/mary-v1/readiness-audit.sql
- tests/mary-release-check.test.mjs
- tests/mary-release-gates.test.mjs
- tests/mary-semantic.test.mjs

Suggested sequence: compare exact current files and tests; prioritize semantic release gates, worker runtime and signed ingress; then ERP Mary route and nautical tools; then notification UI; audit any legacy SQL against newer applied definitions. Do not auto-merge or discard either history.

## Remaining P0

- The JavaScript state machine is a domain contract only. Actual staff confirmation, quote conversion, eligibility, immutable zero-deposit payment policy, due-on-service amount, resource allocation and approval must be implemented/verified transactionally in the current SQL and ERP pathways. No claim that these flags are derived server-side today.
- Do not change positive-deposit requirements, fake a receipt, publish catalog or create payment obligations before the on-site policy is properly represented. Confirm real availability and eligibility independently of the five historically registered Jet Ski resources; historical audit is not current live evidence.
- Reconcile Asaas adapters and ledger decisions with the newer sandbox journal; actual sandbox webhook, provider evidence and statement verification require approved isolated credentials and environment.
- Verify compound allocation atomicity, concurrent conflict behavior, explicit human approval and idempotent confirmation through database regression. The current isolated package tests are not RLS/SQL/browser/channel acceptance.
- Obtain fresh exact-SHA CI and preview if available, then a reviewed forward migration and independent release acceptance. Production state was not audited in this sprint. NO-GO for v1.0.
