# Backend and Mary execution report — 2026-12-08

Development only; ten implementation increments landed on develop. This is not full ERP acceptance or production readiness.

| Increment | Commit | Implemented |
|---|---|---|
| 1 | 92dd65c | CRM notes, department tasks, finance draft intake, Mary review records |
| 2 | 35b9e5d | Transactional booking holds, cancellation, event/outbox, idempotency |
| 3 | 5f8a1a8 | Booking calendar, expiry batch, scoped finance summary, independent Mary review |
| 4 | 4d12d80 | NestJS workflow endpoints, strict input validation, Mary safety policy |
| 5 | 4e969fb | Scoped active service catalog, exclusive resource candidates, booking aggregates |
| 6 | 25718d4 | Authenticated deterministic Mary ERP read endpoint |
| 7 | 6d572ff | ERP chat wired to the read endpoint; attachments disabled for this mode |
| 8 | eb17d01 | Private Meta account mapping and idempotent inbound event queue |
| 9 | 85bf160 | Signed WhatsApp/Instagram webhook handlers, disabled by default |
| 10 | 5d2ce7f | Independent finance review and immutable approved obligations (not settlement) |

Six new hosted migrations applied to proguard-dev, versions mirrored in Git. Total 22 tables, all RLS enabled, all operational tables empty following rollback of synthetic fixtures. Supabase security advisor: 14 INFO private tables without client policies; no warning/error returned at inspection. Private tables have no client grants; targeted functions enforce access. This is not a full security audit.

Four SQL transactional smoke suites passed: CRM/tasks/review, holds and overlap/replay/release, finance MFA/dedup; catalog/calendar/aggregate, cross-department/private access, independent review, expiry; Meta service-only ingress/account mapping/replay; independent finance review, MFA, idempotency and immutable obligations. Fixtures rolled back. No parallel transaction/load test performed.

14 Node tests passed on copied source and tests, with Git blob SHA matching for workflow validator, Mary policy, ERP read logic, Meta ingress parser and three test files. Final workflow validator blob 6819e763527ea1086ffafbdceb9d86a357fb8ec2. Not full monorepo build, HTTP end-to-end or authenticated browser acceptance. Vercel previews for the last commits were CANCELED; no active deployment of this revision. No paid provisioning, real message, payment, or production release.

Open gates: complete missing full discovery/starter reconciliation; real admin bootstrap and MFA login; approved catalog/prices/capacity/composite booking/payment confirmation and reconciliation; remaining department/corporate ERP workflows (inventory, procurement, accounting, HR, assets, etc.); financial extraction/storage, accounting ledger and bank/gateway integrations; configured job scheduler/outbox consumer; full AI model and orchestration, knowledge base, speech/media processing, channel identity mapping, human escalation routing and outbound delivery; retention/privacy/security review; configure Meta accounts/credentials only with approval; build/typecheck/HTTP/browser/concurrency/security acceptance and preview. The Mary internal feature currently accepts a narrow deterministic set of read-only commands. External financial questions are intentionally blocked until trusted identity binding. Approval does not send messages or execute payments.

Technical defaults chosen: 15-minute booking hold capped by service start, candidate exclusive resources only, strict departmental access and independent financial approvals, inbound Meta disabled by default. These are reversible development choices and require business validation before live use.

Meta reference: https://developers.facebook.com/docs/graph-api/webhooks/getting-started/ and https://developers.facebook.com/docs/graph-api/webhooks/reference/instagram/
