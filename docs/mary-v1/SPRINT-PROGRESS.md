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
| M10–M25 | Open | Carry forward existing work without treating it as accepted |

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
