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

### Additional local implementation scope

| Sprint | Scope | Evidence |
| --- | --- | --- |
| 11 | ERP language | Shared periods, civil weeks and months, mixed access denial |
| 12 | Supervised personalization | Private read shortcuts, explicit correction and removal |
| 13 | Answer and action verification | Ambiguous sources, operation previews, endpoint and regression tests |

## Sprint 01 execution

On 2026-12-17 UTC, the read-only proguard-dev audit returned NO_GO. Last semantic_v3 was 6/6 on December 11. Semantic jobs and memory events were zero. Pending handoffs were 22. Context, nautical, Instagram, audio and attestation checks also blocked. Railway worker deployment success alone does not identify the database or prove provider access.

Run node apps/api/src/mary-probe.mjs for offline configuration checks. For an approved provider test in a secure environment with the explicit model, key, privacy authorization and MARY_SEMANTIC_SMOKE=true, append --live. This makes six synthetic requests with provider storage disabled. It never starts the worker or persists certification. Keep the worker separate from this environment. Record revision, model, time and aggregate result. Verify the existing worker certification mechanism in isolation with customer traffic disconnected before activation. Do not insert a passing record manually.

Run readiness-audit.sql and feed its JSON to node apps/api/src/mary-release-check.mjs within five minutes. The proposed freshness policy requires the latest semantic_v3 record to pass 6/6 within 24 hours. This aggregate cannot identify a build. Verify revision separately. A failure blocks rollout. For an approved pilot, restore the prior worker revision and semantic flag on regression, then verify deterministic processing and reconcile pending leases before retry.

Coverage in tests/mary-probe.test.mjs, tests/mary-semantic.test.mjs and tests/mary-release*.test.mjs. Local suite passed 216 tests using simulated provider responses. Local configuration blocked on missing approval, key and model. Live verification and activation remain open.

## Grounded customer turns, 2026-12-21

The baseline is ProGuard develop c26bb9f. In a read-only aggregate check of proguard-dev, all 30 inbound messages over the previous 24 hours were associated with active staff contacts. The existing semantic privacy filter excludes those contacts. Zero semantic jobs does not establish a provider outage. Do not send staff history to the model. Verify the provider separately with synthetic non-staff data.

| Sprint | Evidence | Limits |
| --- | --- | --- |
| 02, 04 | The migration isolates semantic history by department and group. A service menu stores a service code, fleet fingerprint and event time. Confirmations expire after 15 minutes. | No new long-term memory. Existing privacy restrictions remain. |
| 05 | tests/mary-semantic.test.mjs covers wrong topics, price and capacity evidence, missing context, unrelated answers and availability. | The provider is simulated. Unknown topics can require human review. |
| 06 | tests/mary-erp-integration.test.mjs applies all migrations and runs tests/integration/mary-erp.sql with synthetic owners. It exercises fuel, service menus, scheduled descent, named vessels, expired ownership, repeated requests, missing staff and semantic routing. | PGlite stubs managed Auth and Storage. This does not certify RLS, live delivery or concurrent traffic. |
| 07 | The lodging reply uses the current enabled knowledge entry. A scheduled descent is labelled as planned. | It does not reserve rental inventory or authorize payments. |

Run pnpm test, node --test apps/web/tests/*.test.mjs and pnpm --filter @proguard/api build. Before rollout capture pg_get_functiondef for each replaced signature in 20261221210000_mary_grounding.sql. Verify with an isolated Supabase project and approved synthetic provider probe. Require release signoff before applying the migration and shipping the worker. For rollback pause processing, restore saved definitions and previous worker, keep additive columns and audit records, then reconcile pending requests before resuming. Never replay a channel message to undo a service.

## Sprint 02 — public inquiry continuity

Migration 20261221220000 follows 20261221210000. The migration keeps the most recent public booking subject, date, party and duration available for follow-ups within 30 days of the last contextual turn. Past dates are discarded. This is a lookup limit, not a data deletion job. Older owner commands cannot be resumed through this extension. The 15-minute service selection and confirmation limit remains in force. “Começar de novo” starts a fresh topic and preserves existing orders and audit records.

The semantic claim sends at most eight recent text or transcribed turns within 24 hours. A reset or unsafe text bounds history. The new digest covers identity, input, bounded history and enabled facts. Finish rejects a changed snapshot, expired lease, reset, or replay. Changes to unrelated facts may also invalidate a plan. The existing deterministic dispatcher can still handle the current message. No new model, worker flags, outbound permission or provider calls are required.

Run `node --test tests/mary-erp-integration.test.mjs`. The disposable database applies every migration and rolls back each fixture. `tests/integration/mary-continuity.sql` covers three-hour and two-day follow-ups, spoken quantities, expired dates, 30-day cutoff, resets, sender/account/department/group separation, price changes, lease timeout, replay and dispatcher precedence. PGlite does not exercise live PostgREST, delivery, concurrent workers or managed Auth.

For a controlled release, drain leased work first. Save the previous definitions of mary_contextual_turn, mary_semantic_claim, mary_semantic_finish and mary_semantic_render. To roll back, pause the worker, restore those definitions, leave additive columns and helpers intact, reconcile pending leases and resume. Never rerun processed requests.

## Sprint 03 — durable preferences and consent

Migration 20261221230000 follows Sprint 02. It reuses the existing Customer 360 preference, consent, verification, audit and privacy workflows. Staff confirm, correct and remove preferences in the customer profile. The CRM shows the eligible WhatsApp treatment for each verified link. Controlled values use localized options. No automatic extraction or new retention period is introduced.

The WhatsApp candidate reads the current treatment for a private greeting or thanks. It checks the verified identity, department, account, channel-specific grant, validity windows, privacy holds and event time. A new grant cannot personalize prior messages. Controlled language and format remain available to the team. No preference payload is sent to a model. The default response stays in the draft. The existing outbound eligibility check re-evaluates the candidate before dispatch and cancels mismatched queued bodies. This does not recall a message already handed to a provider.

Run `node --test tests/mary-erp-integration.test.mjs` to exercise `tests/integration/mary-memory.sql` after all migrations. The isolated test covers two independently verified sessions, a second customer in the same department, a denied department, grant authority, channel separation, correction, expiration, field removal, shared identity, withdrawal after queueing, cancellation audit and a deletion request. Deletion requests suspend personalization and preserve review records. They do not automatically erase a customer or complete a legal request.

For an approved rollout, capture the previous definitions of mary_personalization, mary_customer_360 and mary_public_candidate, drain pending work, apply the migration and deploy the CRM. Roll back by pausing dispatch, restoring the previous definitions and CRM, then reconciling pending messages before resuming. Keep the consent and audit records. Live channel, concurrent withdrawal and authenticated browser acceptance remain separate checks.

## Sprint 04 — verified customer reads

Migration 20261221235900 follows Sprint 03. The private WhatsApp dispatcher accepts direct questions about registered vessels, prior contacts and completed bookings, upcoming confirmed reservations, active offers from this conversation, and open garage jobs and handoffs. It returns at most five entries per query in Fortaleza time. Negotiation visibility is limited to customer-facing offers. Internal opportunity stages, staff notes, financial estimates and other conversations are excluded. These reads do not create an order, confirm a booking or authorize a payment.

The CRM checks use the exact sender, provider account, recipient, department, verified link and event time. A name or phone match cannot establish identity. A shared or missing link gets a generic verification instruction. A change of identity breaks model history and invalidates pending service confirmations. Recognized CRM queries stay out of the model. The outbound candidate checks the original link again and recomputes the summary. A queued reply is ineligible if the link is revoked or the answer changes. Delivery already in progress cannot be recalled.

Run `node --test tests/mary-erp-integration.test.mjs` for the migration chain and isolated fixtures. The Sprint 04 fixture in `tests/integration/mary-crm.sql` exercises the dispatcher, history and quote scoping, two customers with identical names, a shared channel, wrong thread, group denial, cross-department filtering, stale offers, revocation before dispatch, a re-linked number and expired credentials. Auth and storage are simulated. Live provider verification, concurrent dispatch and managed database access tests remain release checks.

Before an approved rollout, pause processing, drain pending owner messages and save the prior candidate, history projection, safe-text predicate and dispatcher entry point. Existing private drafts without link evidence are intentionally ineligible. Apply the migration transactionally. For rollback, restore the previous definitions including mary_contextual_turn from mary_service_turn_v3, leave additive evidence columns intact and reconcile the queue before resuming.

## Sprint 05 — grounded multi-intent replies

Migration 20261222010000 follows Sprint 04. Local Portuguese routing checks public questions against the enabled knowledge registry. It combines up to four supported topics, returns only supported attributes, requests clarification for ambiguous choices and routes missing facts to the existing review queue. An availability question cannot establish a booking. Detected compound operations and conditional orders stop before the service router. The worker rejects recognized rule overrides and cuts history at unsafe messages. Contextual replies derived from public facts carry a digest of the relevant entries. The existing queue and dispatch eligibility checks invalidate changed replies.

Run `node --test tests/mary-semantic.test.mjs tests/mary-probe.test.mjs tests/mary-erp-integration.test.mjs`. The isolated language fixture covers multi-topic requests, partial information, ambiguity, attempted instruction overrides, compound commands, price changes and withdrawal after queueing. These are bounded patterns, not proof of coverage for arbitrary phrasing. Provider responses are simulated. Actual channel delivery, model quality and concurrent update tests remain release checks.

Before approved rollout, pause processing, reconcile pending replies and save mary_contextual_turn, mary_public_candidate and mary_semantic_safe_text. Apply the migration and deploy the matching worker. Roll back by restoring those three definitions and the prior worker, preserving additive columns for audit. Do not replay prior service requests.

## Sprint 06 · ERP operations

Migration 20261222020000 routes detected corrections, constrained service orders and superseded requests to review before the service router. Named licensing requests require staff verification and never enroll the sender. Explicit direct orders still count as requests, and the low-fuel offer still requires assent. No new staff privileges or automatic work approval.

Run `node --test tests/mary-erp-integration.test.mjs`. The ERP fixture exercises authorization with and without MFA, work-order audit and changed retries, stale requests, fuel assent, vessel selection, maintenance, descent and licensing review. Live staff handoff and the pilot service actor configuration remain deployment checks. To revert, restore mary_contextual_turn from 20261222010000 after pausing the worker. Preserve recorded jobs and events.

## Sprint 07 · Reservations

Migration 20261222030000 adds a staff-only move from the reservations page. Only an unpriced, unexpired HELD booking with a single active allocation can move. Converted quotes, approved terms and confirmed bookings stay outside this action. The resource and duration stay fixed. The deadline cannot increase. Changes of Fortaleza date rotate the current code. The original slot survives conflicts. A stale version fails without emitting another event.

Run `node --test tests/mary-erp-integration.test.mjs` for buffer conflicts, retries, cancellation, expiry preservation and terms. Separate local PostgreSQL 17 check on a disposable migrated database used two authenticated transactions with distinct keys for one resource and slot. Session B blocked until A committed, then received 23P01. One blocking allocation remained. Repeat this race before release with the target database settings. No production booking or price was used.

Deploy SQL before web. Revert the UI and revoke execution on both reschedule_booking_hold functions from authenticated to disable. Preserve allocation, code and audit history. The chat has no automatic rescheduling authority.

## Sprint 08 · Payment evidence and reconciliation

Migration 20261222040000 and POST /v1/webhooks/asaas/sandbox add an optional sandbox evidence journal. Stripe remains unchanged. Only a sandbox GET supplies the payment reference, current status and gross amount. The synthetic payment's externalReference must equal a sandbox BRL receivable UUID. Finance readers can inspect proguard_private.asaas_sandbox_events under existing department permissions. Each row describes one observation. A matching amount is for review only. Reversal signals require manual investigation, including partial refunds and disputes. Never sum event rows as receipts. No sandbox event changes ledger balances or bookings.

Keep disabled outside an approved isolated sandbox. Apply SQL first. Configure ASAAS_SANDBOX_ENABLED and ASAAS_SANDBOX_APPROVED as true only in that environment. Supply ASAAS_SANDBOX_API_KEY, ASAAS_SANDBOX_WEBHOOK_TOKEN (32–255 printable non-space ASCII characters), ASAAS_SANDBOX_SUPABASE_URL and ASAAS_SANDBOX_SUPABASE_KEY via the secret store. Use a dedicated sandbox database. Keep tokens out of chat and logs. Subscribe to the event names in the migration. Missing evidence or an unknown obligation causes a retryable failure. Disable both flags and unsubscribe to roll back, retaining the journal.

Run `node --test tests/asaas-sandbox.test.mjs tests/mary-erp-integration.test.mjs`. Synthetic tests include mismatched values, duplicate event IDs, reversal detection, independent on-site cash verification, booking confirmation and independent bank matching. The authenticated ERP uses the existing settlement rules. There is no new permission to accept a promise to pay. Real Asaas sandbox credentials were unavailable. Provider delivery, sandbox refund behavior and actual statement matching still need validation before any release. No live charge, automated refund or accounting reversal was enabled.

## Sprint 09 · Human control and channel recovery

Migration 20261222050000 prevents resume while any case is owned. Resolution and release still require explicit resume. Set MARY_TRANSCRIPTION_MODEL before enabling audio. Without it no lease is claimed. The isolated channel fixture covers both channels, wrong leases, rate limits, uncertain sends and takeover. Audio uses simulated provider responses and checks integrity before transcription. Real controlled-account tests remain open. Revert the worker and disable mary_guard_resume only after reconciling owned cases.

## Sprint 10 · Release evidence

The sanitized readiness audit now checks matched receipts from active accounts for both channels, uncertain Instagram deliveries and expired send leases. Old snapshots cannot clear the new checks. Run the release tests and the migrated database fixture including RLS with a missing subject. A disposable PostgreSQL 17 cluster reproduced competing authenticated holds (one 23P01), template-clone recovery, transactional rollback and RLS denial. This is a local clone drill only. Production backup restoration, remote CI for the release revision, approvals and pilot evidence remain open. Keep rollout blocked. Roll back evaluator and audit SQL together.

## Sprint 11 · Combined ERP reads (additional scope)

The authenticated ERP chat accepts up to three supported summaries with a common period, including Monday-based weeks and calendar months in Fortaleza. It clears ambiguous context, validates the complete permission set before reads and routes only to the existing summaries. Test with tests/mary-bundle.test.mjs. Restore the previous web revision to revert. This does not add new write authority.

## Sprint 12 · Personal shortcuts (additional scope)

Migration 20261222060000 adds user-scoped, explicit shortcuts for standard read summaries. Use “atalhos” for help. A save stores a hashed label, intent and relative period. Replacement and deletion are explicit. A replay cannot alter an existing definition. Only the current authenticated user can retrieve the shortcut and the query is reauthorized on every use. No raw answers are learned. Tests cover cross-user isolation, access downgrade, MFA, invalid operations, correction and deletion. Restore the previous web build and revoke authenticated execution on both mary_read_shortcut functions to disable.

## Sprint 13 · Answer and action verification (additional scope)

The internal ERP route now previews planner-generated changes. Staff must inspect and submit a complete typed command for normal validation. Ambiguous knowledge results list titles and sources for clarification. Unsupported filters and mixed periods cannot authorize a generic report through the tested paths. Restore the previous web revision to revert these routing changes.

Run `bash tests/run-isolated-postgres.sh` with PostgreSQL binaries, psql and a non-root user. PG_BINDIR can specify a local server installation. Use a disposable runner. The script starts a separate Unix-socket cluster for legacy tests. Run `node --test apps/web/tests/*.test.mjs` separately. Local results were 250 and 50 passing respectively, zero failures or skips. API and web builds and type checks passed. The chat route test uses a synthetic authenticated session and mock RPCs. Migrated PostgreSQL fixtures test the domain functions separately. On PostgreSQL 17 a local pg_dump archive was restored into a separate database and retained the single active allocation. The channel and shortcut fixtures passed on that restore.

Release remains blocked. The local offline semantic probe found no explicit model, credential or privacy approval. The original discovery archive, provider pilot, live audio, WhatsApp and Instagram receipt evidence, Asaas sandbox verification, remote revision CI, restore against target infrastructure and signoffs remain outstanding. Do not enable providers or deploy from these results alone.

## Post-sprint pilot reconciliation · 2026-12-23 UTC

Read-only checks found Railway mary-worker and mary-api running develop c26bb9f. Supabase proguard-dev recorded 111 migrations through 20261221034500. The recorded history includes eight versions absent locally (20261209075929, 20261209080552, 20261213221225, 20261213221228, 20261213221230, 20261213221233, 20261213221235, 20261220185858). Retain those definitions in the target. Review differences including knowledge self-review, staff chat retention and review workflows before any migration-history repair. This repo alone does not reproduce every pilot permission.

Five later files through 20261221194000 lack corresponding version records. The observed PG17 definitions already matched the resulting 20 routines and four constraints checked by pilot-preflight.sql. The comparison includes two baseline dependencies. The read-only comparison is a drift diagnostic, not proof of full schema equality, data safety or authorization to mark migrations applied. Re-run it immediately before an approved pilot change. Any discrepancy requires a new comparison. Never blindly push the entire local history.

Migration 20261223160000 limits authenticated nautical edits with source mary to the single field supported by the staff chat. Technical patches also require a single field. The existing action retains authorization, replay, version, domain and audit checks. The source label does not grant any privilege. Other ERP screens keep their existing rights. Reverting this change requires restoring nautical_action from 20261220200000 and the matching previous audit and evaluator. Do not undo already recorded vessel events.

Two local PG17 baselines were tested, one built from the repo through 20261221194000 and one replaying the eight additional historical schema changes as well. No customer data was copied. Point MARY_DISPOSABLE_PG_SOCKET and MARY_REHEARSAL_DATABASE (prefix mary_rehearsal) at a disconnected local clone, then run bash tests/rehearse-mary-upgrade.sh. It checks the baseline, applies the eleven migrations from 20261221210000 through 20261223160000 inside a transaction and rolls back. Both drills passed. A separate committed local replay preserved a synthetic service and pending handoff. All ten SQL integration fixtures passed on a separate upgraded database. Before a real cutover, verify backup restoration, reconcile the eight extra and five unrecorded versions, isolate channel workers, check pending cases and obtain release approval. The rollback drill does not reverse external delivery or committed production changes.

On the development snapshot, 90 WhatsApp accepted sends had matched delivery or read events, with zero uncertain sends. Instagram was disabled. No audio transcription, memory event or release attestation was recorded. There were 35 pending cases. The latest semantic certification dated December 11 had expired. The evaluator returned NO_GO. Re-run readiness-audit.sql after approved changes. Release review requires fresh evidence.
