# Persistent sprint checkpoint · 2026-12-13

Resume on codex/proguard-functional-demo. Read AGENTS.md, docs/ERP-FIRST.md,
[the board](MEGA-SPRINT.md), [business decisions](APPROVED-BUSINESS-DECISIONS.md),
[release evidence](TWELVE-GATE-CLOSURE.md) and [demo handoff](../DEMO-CODEX-HANDOFF.md).
Verify git status and compare HEAD with origin before editing. Start M01 and M02.
Reconcile Discovery and starter scope, flag missing inputs, then capture fresh
isolated ERP/browser baselines. Use the dependency order in the board.
Update this file after each change with task ID, evidence, commit, blockers
and next action. Keep external acceptance separate from implementation.

## Baseline at 13382e9 plus migration alignment
- proguard-dev only. Applied 20261213221225 chat scope, 221228 video review,
  221230 reschedule review, 221233 durable chats and 221235 launch selection.
  File versions now follow the Supabase ledger. Do not replay the original
  placeholder versions. Restored two historical SQL files from the ledger
  (20261209075929 and 20261209080552) without executing them again.
- Verified 87 matching version IDs, composite actor/thread key, both staff
  tables with RLS, launch fields and RPC presence. Full schema equivalence,
  authenticated access tests and restore rehearsal remain open under M03/M04.
- Local Node tests passed 283/283. PGlite integration scripts mary-local.mjs
  and mary-launch.mjs passed after renaming. Repeat builds and browser tests
  in the target workspace. CI skipped for this checkpoint to avoid usage.
- Production release blocked. No permission for further remote changes,
  paid services, real messages, charges or deployments from this checkpoint.
  Browser demo payment and reminder state remains simulated.

## Task log
| Task | Status | Next action |
|---|---|---|
| M01 | Local accepted | Compare the original Discovery and starter when available |
| M02 | Local accepted | Repeat browser and regression checks when new flows land |
| M03 | Local accepted | Recheck identity and access contracts as each new command lands |
| M04 | Local accepted | Rehearse forward replay and recovery for subsequent migrations |
| M05 | Local accepted | Obtain approved resource identities, live capacity, staffing and service terms before activation |
| M06 | Local accepted | Extend the audited command contract to new operational flows |
| M07 | Local accepted | Validate identity and consent with an approved channel before activation |
| M08 | Local accepted | Exercise the staff workflow with approved users during staging acceptance |
| M09 | Local accepted | Wire scheduled dispatch and test provider operations in Sprint 03 |
| M10 | Local accepted | Verify the signed webhook, delivery receipts and recovery with an authorized test account |
| M11 | Local accepted | Extend the verified launch intake to reviewed operations during Sprint 04 |
| M12 | Local accepted | Verify deployment of local decoders and the media notice before a controlled channel test |
| M13 | Local accepted | Verify provider timing and add financial reminders after Pix integration |
| M14 | Local accepted | Confirm fleet, launch window and physical operating evidence in staging |
| M15 | Local accepted | Publish real terms, tariffs, resources and approved staffing before use |
| M16 | Local accepted | Approve the customer disclosure scope and authenticate approved receivable bindings |
| M17 | Local accepted | Provision isolated Asaas Sandbox and verify approved webhook and payments |
| M18 | Local accepted | Verify provider timing for delay, due date, document and maintenance notices in a controlled channel |
| M19 | Local accepted | Verify controlled access and browser voice availability during staging |
| M20 | Local accepted | Verify catalog prices, stock and consent with approved commercial data before exposure |
| M21 | Local accepted | Repeat the ledger reconciliation on an approved staging copy. Bulk export stays closed |
| M22 | Local accepted | Authorize and validate a separate Instagram test account |
| M23 | Local accepted | Connect an approved dated marine source before any live advice |
| M24 | Local partial | Production load and accessibility remain open. SQL and race suites were re-run on this branch |
| M25 | Local decision no_go | Independent acceptance and the twelve external gates remain open |

### Execution · first checkpoint

M01 source inventory and traceability are recorded in [SPRINT-SCOPE.md](SPRINT-SCOPE.md). M02 baseline f5d2829 passed 283 tests, two builds, two type checks and four Chromium sizes including blocked egress and explicit reset.

### Sprint 01 acceptance · 2026-12-14

Sprint 01 is closed for the local development scope. The board has five locally
accepted items out of 25. The original Discovery and commercial activation
remain gates for external acceptance. The prior work on later sprints remains
available in the branch and worktree. Resume at Sprint 02 only.

| Item | Acceptance evidence |
|---|---|
| M01 | The source reconciliation in SPRINT-SCOPE.md records known requirements and missing materials. |
| M02 | Browser smoke passed at 1440, 390, 768 and 320 px on the initial build. Authenticated operator browser checks against real PostgREST and disposable PostgreSQL at the Sprint 01 migration boundary verified department-scoped CRM data, Mary history and access revocation. Auth responses were synthetic. A clean source snapshot at d2db846 passed 285 Node tests. |
| M03 | The PostgreSQL identity regression and role matrix in data-rehearsal.md verified staff scope, MFA, owner rights, explicit vessel delegation and revocation. |
| M04 | PostgreSQL 17.12 replayed 88 migrations. Backup restoration, rollback and restart passed against both the 87-migration baseline and the 88-migration candidate. Local security advisors reported no warnings. |
| M05 | The catalog inventory below records approved facts and operational gaps. Regression sprint-01-catalog.sql confirms the ERP refuses an inactive offer, routes missing policy to review and finds no candidate without available inventory. No real fixture was created. |

| Commercial scope | Recorded approval | Pending operational evidence |
|---|---|---|
| Jet ski | Five units, BRL 750/h, 60-minute minimum, Pix on site, motonauta license and human confirmation | Official resource identities, current availability and staffing, review and activation of service terms, including cancellation and changes |
| Valentina and Viva a Vida | BRL 1,700 and BRL 2,400 respectively for six hours | Resource identity and capacity, staffing, availability and financial, cancellation and change terms |
| Pérola do Bonfim and Jean Mermoz | BRL 4,000 each for six hours | Resource identity and capacity, staffing, availability and financial, cancellation and change terms |
| Refúgio, lodging, Laté 28, events and storage | Existing drafts in the repository | Applicable commercial terms, resource and capacity evidence, availability, staffing and authorized publication |

Commercial reference source is [COMMERCIAL-OWNER-CONFIRMATION.md](COMMERCIAL-OWNER-CONFIRMATION.md).
The previously recorded generic resource labels and historical database
observations require current operational confirmation. The proposed ten-minute
launch expiry is an example pending business approval. The catalog readiness
and on-site payment implementation belongs to the later booking sprint.
No migrations were applied remotely in the Sprint 01 acceptance pass.

### Sprint 02 acceptance · 2026-12-14

Sprint 02 is closed locally. Nine of 25 board items have local acceptance.
The next sprint starts at M10. Hosted verification and production activation
remain separate acceptance steps.

| Item | Local evidence |
|---|---|
| M06 | Existing staff ERP commands now emit a redacted outbox event in the same transaction as the write and audit. A restart followed by an identical retry returned the original receipt, with one version advance and one outbox record. A stale version was rejected. |
| M07 | Verified, active, opted-in thread identity gates long-term preferences. PostgreSQL preserved a 31-day-old synthetic preference across restart and a second verified conversation. The suite tested correction, consent withdrawal, shared identity exclusion and erasure of preference values. ERP records retain their separate privacy workflow. |
| M08 | Staff can open the Central Mary from Inbox, assume or transfer conversations, resolve cases and resume. Managers and administrators can review scoped health data. SQL tested escalations, replay and privileged controls. A browser with synthetic Auth used real Next, PostgREST and PostgreSQL to run operator take and resume. |
| M09 | The central panel reports redacted delivery counts, delay, reserved cost and uncertain outcomes. The database rejected zero budget and overspend, cancelled queued automatic replies on pause, and preserved uncertain transport results. Existing transport tests cover timeouts, rate limits and no blind retry. |

Clean staged snapshot replayed 94 migrations, passed 285 Node tests, API and
web builds, the Mary Center and Sprint 02 SQL suites, and the browser test.
Supabase security advisors reported no warnings on the disposable schema.
Migrations 20261214040000 and 20261214040100 supply the database contracts
needed by the center. Durable scheduling and provider dispatch remain part
of Sprint 03. Synthetic fixtures did not issue a provider request, payment
or remote migration.

### Sprint 03 acceptance · 2026-12-14

| Item | Local evidence |
|---|---|
| M10 | Signed Meta intake, account-scoped deduplication, delivery receipts and transport failures were exercised using synthetic events, PostgreSQL and HTTP doubles. An ambiguous send preserves its recorded attempt and requires review. |
| M11 | The real inbound processor consumed a launch request, date, initial time, fuel preference and corrected time. The staff inbox shows the single evolving draft. Explicit cancellation removed the draft without creating an operation. |
| M12 | Existing local audio transcription and the new consent-bound review queue cover local image OCR, video frames and speech, PDF extraction and minimized location/contact metadata. Native decoders ran against synthetic PNG, PDF and MP4 fixtures. Review text remains staff evidence. Opt-in media capture requires the WhatsApp personalization notice version mary-media-review-v1, with consent dated before the message. The worker prunes expired rows and revocation removes current review details. |
| M13 | PostgreSQL schedules 5, 20 and 60 minutes from a verified delivered prompt. Tests covered restart, concurrent claims, reply cancellation, takeover, short launch expiry and skipped missed intervals. The worker rechecks eligibility before reserving a single attempt. Reminders start with approved launch and tour questions and require the separate MARY_REMINDER_DELIVERY_ENABLED flag. Financial prompts wait for the Sprint 04 charge lifecycle. |

Replay with PG_BIN set to a local PostgreSQL 17 installation. Run
tests/integration/sprint-03.mjs, tests/integration/launch-fragments.sql and
tests/integration/mary-center.sql using the disposable harness documented in
data-rehearsal.md. The local snapshot replayed 96 migrations. The web and API
builds and the authenticated ERP browser regression passed. The Meta provider,
deployed workers and scheduled timing in production still require an approved
test account and external acceptance. A reply cannot retract an attempt the
provider already received. Once an attempt is reserved, an interrupted worker
holds a lost result for reconciliation instead of sending again.

### Sprint 04 acceptance · 2026-12-14

| Item | Evidence |
|---|---|
| M14 | Verified owner or delegate selection, finance clearance and a current review precede a staff launch request. PostgreSQL exercised replay, cross-owner denial, one task, preparation, fuel completion, readiness guard, departure, lifting and return. |
| M15 | Published terms and staffed capacity gate proposals. PostgreSQL exercised a concurrent collision, hold, MFA manager confirmation with Pix on site, same-terms atomic reschedule and a draft receivable after logged service completion. Accepted bookings with advance payment retain the verified-payment confirmation path. Changes requiring financial review keep the existing reservation intact and create a review task. |
| M16 | Financial scope is bound to verified customer and department. The disposable ledger test checks unassigned debt, independent assignment review, partial payment, disclosure and a dispute blocking clearance. |
| M17 | The Pix workspace handles individual and consolidated requests, independent approval and reconciliation. Mocked Asaas tested code retrieval with matching allocations and exact BRL amounts. Synthetic ledger tests exercised pending receipts and independent verification. Only the no-login sandbox role may call the fixed-mode transport entry point. No runtime provider login, account mapping, or external callback was provisioned. |

Routes include /erp/embarcacoes/solicitacoes, /erp/reservas/politicas-mary,
/erp/reservas/comercial and /erp/financeiro/pix. Replay the Sprint 04 SQL and
concurrency tests on PostgreSQL 17 using data-rehearsal.md. The staged snapshot
replayed 104 migrations, both app builds passed, and the local Supabase security
advisor reported no warnings. No production credentials, payments, external
messages or hosted schema changes were used. The next planned slice starts at M18.

### Sprint 05 checkpoint · 2026-12-14

The queue now reads committed nautical, booking completion, Pix settlement and
approved commercial events. It revalidates the current revision, verified
identity, consent, local sending window and budget. The worker requires
MARY_COMMITTED_UPDATES_ENABLED=true independently from reminder delivery.
No send is enabled by the migration. Commercial tests covered no-consent
denial, one reviewed follow-up, separate Instagram identity, claim and delivery
finalization with a synthetic provider ID, and cancellation after revocation.
Nautical tests covered a current return event and suppression of stale readiness.

The staff center adds tone, subscriptions, preference corrections, knowledge,
audit and a simulator with local-device voice and pt-BR/en/es fallback. The
browser simulator was exercised at 320, 390, 768 and 1440 px. The ERP also adds
a scoped contact update with a version check and one receipt under retry.

The 106-migration disposable replay passed the new commercial, nautical and
Mary Center suites. The 296 Node tests and both builds passed. Legacy
notification acceptance still requires verified staff and consent fixtures
for the historical operator flow. The remaining M18, M20 and M21 requirements
stay open. No remote migration, real message or external cost was incurred.


### Sprint 05 continuation · 2026-12-14

The sales workspace reports conversion by department and opportunity creation
window. Its rate uses closed opportunities as the denominator. Staff can
restore a retired knowledge version as a draft with independent review before
publication. The database acceptance suite verifies department scope, legacy
opportunities, restore idempotency and self-review denial. The WhatsApp suite
covers combined tours and hours and verified staff launch intake.

The Cursor handoff and pinned dependency lockfile are in the branch. Both apps
build from a clean frozen install. All 108 migrations replay in a disposable
PostgreSQL 17 instance. The live WhatsApp database ledger had 87 matching
versions. The 21 unapplied versions require an isolated remote rehearsal before
any approved rollout. Sprint 05 remains open on M18, M20 and M21.

### Sprint 05 close · 2026-12-14

M18, M20 and M21 are locally accepted. Migration 20261214223000 adds reviewed
subject bindings for documents and maintenance. A notice is queued only when
one current WhatsApp subscription matches the verified customer. Zero or
several recipients raise an error and write no outbox row. Customer text does
not include document references or amounts. Due dates also require the existing
live disclosure flag.

The disposable suite covered an on-time departure refusal, a delay that became
stale after the cycle version changed, consent revocation (`consent`), expiry
of the verified link (`identity`), and staff takeover (`handoff`). Document
notice with two subscribed threads was refused. Maintenance and due-date
notices were queued only after independent review.

Approved complementary offers keep the published rate. Exposure rechecks that
the price row is still current, stock is at least one when an item is linked,
and marketing consent is granted. A changed rate, empty stock, revoked consent,
self-approval and a second request for the same quote were refused. Replay of
the same request key returned the original exposure. No discount field exists.

Management reconciliation for Marina returned 6000 from 10000 revenue and 4000
direct cost. Eventos returned 2000. An administrator across both departments
returned 8000, matching `staff_finance_classifications`. Marina finance could
not read Eventos, and an operator could not read totals. `mary_request_management_export`
returns `bulk_export_not_authorized` for finance and operator and writes a
denial audit row. It does not return obligation lines.

`tests/integration/sprint-05-close.sql` passed on PostgreSQL 17.12 together
with `sprint-05-sales.sql` and `commercial-followup.sql`. The candidate replay
is 109 migrations. None of them were applied to the WhatsApp database.

### Sprint 06 local slice · 2026-12-14

M23 is locally accepted on synthetic readings. Migration 20261214233000 stores
weather, wind, tide and alerts with a source and a validity window of at most
six hours. An operator cannot publish a reading. The recorder cannot review
their own row. Customer text is one of two fixed sentences. It never includes
the staff summary and it never tells the customer to depart. A fresh alert, or
any missing or expired kind, returns the refusal sentence. A stale wind
reading suppressed advice that had already been allowed.

Demand forecasts stay disabled below four Monday weeks. With four weeks the
holdout is the newest week and the baseline is the rounded mean of the earlier
weeks. In the fixture that mean was 10. The snapshot stays pending until a
different person in the same department approves it. A later week makes the
approved snapshot stale and clears the advice. The recommendation text says
it is not a crew or price decision. `promotion` is false on every forecast
response. Another department cannot review or read the Marina result.

M24 evidence is partial and was re-executed on the 110-migration candidate.
Case G is `tests/integration/sprint-06.sql`: roles, an Instagram thread in
another department, stale marine data, no leak and no automatic promotion.
The same replay passed `db-identity`, `mary-center`, `launch-fragments`,
`mary-whatsapp-two-requests`, `sprint-04`, `sprint-04-fleet`,
`finance-ledger`, `commercial-followup`, `sprint-05-sales` and
`sprint-05-close`. `sprint-02.mjs`, `sprint-03.mjs` and `sprint-04-race.mjs`
passed. `sprint-06-concurrency.mjs` sent two marine inserts for the same
observation and two forecast builds: one marine row and one snapshot
remained, and promotion stayed false. That is a local race check, not a
production load test and not a latency target. An accessibility audit was
not run. An empty marine table returns the refusal sentence.
`db-recovery.mjs` passed: rollback, restart and restore, 87 baseline
migrations and 110 candidate migrations. `sprint-01-catalog.sql` still fails
on the Sprint 05 boundary as well: after a policy with no operating terms
the calculator returns `manual_review` / `operating_terms_missing`, which is
the contract in migration 20261214020300. That file was not rewritten here.

M25 records the release function `mary_release_decision`. For any signed-in
staff member it returns `decision=no_go`, `promotion=false` and
`reason=external_acceptance_open`. There is no parameter that flips it.
Anonymous callers receive null. Independent human acceptance was not obtained.
The twelve-gate audit of 2026-12-11 is not a fresh recount. Live Meta, Asaas
and Instagram accounts, approved fleet and tariffs, disclosure sign-off, real
handoffs, and applying the 23 unapplied migrations to proguard-dev stay for
a later sprint. Production activation remains blocked.
