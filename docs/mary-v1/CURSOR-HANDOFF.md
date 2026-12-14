# ProGuard and Mary AI · Cursor handoff

Open the workspace root of hiphopmgmt/ProGuard on branch
codex/proguard-functional-demo. Read AGENTS.md, ../ERP-FIRST.md,
../DEMO-CODEX-HANDOFF.md, MEGA-SPRINT.md, SPRINT-PROGRESS.md and
APPROVED-BUSINESS-DECISIONS.md before editing. The latest commit on the
branch is the source of truth for this handoff.

## Start locally

Use Node 22 or newer and pnpm 10.15.1. Build with the committed lockfile.

```sh
git clone --branch codex/proguard-functional-demo https://github.com/hiphopmgmt/ProGuard.git
cd ProGuard
corepack enable
pnpm install --frozen-lockfile
MARY_OPENAI_BUILD_PROBE=false pnpm --filter @proguard/web dev
```

Open http://localhost:3000/demo for the isolated browser simulation.
The full authenticated ERP uses a separate local or explicitly designated
staging Supabase instance. See apps/web/.env.example and apps/api/.env.example.
Never put server keys in NEXT_PUBLIC variables, fixtures, prompts or Git.
The API uses the existing development script and its own environment.
Do not use a real provider to test a code change. Leave outbound, charges,
cloud transcription, semantic provider and deployment switches disabled.
See ../DEMO-CODEX-HANDOFF.md for the no-egress static preview and browser suite.

## Verify migrations and builds

```sh
node --test tests/*.test.mjs packages/booking/*.test.mjs apps/web/tests/*.test.mjs
MARY_OPENAI_BUILD_PROBE=false pnpm --filter @proguard/web build
pnpm --filter @proguard/api build
node tests/integration/db-run.mjs tests/integration/db-identity.sql tests/integration/mary-center.sql tests/integration/launch-fragments.sql tests/integration/mary-whatsapp-two-requests.sql tests/integration/sprint-04.sql tests/integration/sprint-04-fleet.sql tests/integration/finance-ledger.sql tests/integration/commercial-followup.sql tests/integration/sprint-05-sales.sql tests/integration/sprint-05-close.sql tests/integration/sprint-06.sql
node tests/integration/sprint-02.mjs
node tests/integration/sprint-03.mjs
node tests/integration/sprint-04-race.mjs
node tests/integration/sprint-06-concurrency.mjs
node tests/integration/db-recovery.mjs
```

The last two commands require PostgreSQL 17 with btree_gist and an unprivileged
OS user. Set PG_BIN to the local PostgreSQL bin directory if needed.
See data-rehearsal.md for how the disposable harness emulates Supabase Auth
and Storage. No hosted credentials are needed for that harness.
Run the separate sprint-02.mjs, sprint-03.mjs, sprint-04-race.mjs and
erp-browser.mjs suites for changes in those paths.

The branch contains 110 SQL migration files. The inspected proguard-dev
ledger had 87 matching versions. Counting the files added since that
inspection, 23 branch versions are not on that ledger. That
project receives real WhatsApp traffic. The 23 were rehearsed locally only.
Never run an unreviewed batch against that instance. Before approved remote
rollout, compare the target version ledger and schema, restore a sanitized
backup in a disposable instance, run regressions and validate the exact
worker and web revisions. Preserve dependency order and use forward
reconciliation for drift. Do not assume a deployed migration can be renamed
or rerun. Do not grant role membership or seed real data from test fixtures.

## Remaining work in order

Sprint 05 is locally closed. M18 notices, M20 complementary offers and M21
ledger reconciliation are in migration 20261214223000 and
tests/integration/sprint-05-close.sql.

Sprint 06 local slice is in migration 20261214233000,
tests/integration/sprint-06.sql and tests/integration/sprint-06-concurrency.mjs.
M23 marine freshness and the demand baseline are locally accepted on
synthetic data. M24 case G and the SQL, sprint 02, sprint 03 and race suites
above passed on the 110-migration candidate. The concurrency file checks one
winning marine row and one forecast snapshot. It is not a production load
test. Accessibility was not run. M25 returns `no_go` with `promotion` false.
There is no switch that promotes the release. `sprint-01-catalog.sql` still
expects the older missing-inventory result and fails before this migration.

What remains is outside this repository: approved fleet and tariffs,
disclosure sign-off, Meta, Asaas and Instagram test accounts, real handoffs,
a fresh twelve-gate recount, load and accessibility evidence, independent
acceptance, and an authorized rehearsal before any remote migration.

The real-channel correction for combined tours and opening hours and the
verified staff launch intake is in migration 20261214182029 with regression
mary-whatsapp-two-requests.sql. It passed the local inbound worker and
candidate reply tests. It has not been activated in the WhatsApp pilot.
A staff-number authorization never establishes vessel ownership. Reservations
require a human confirmation. Demo Pix never settles a balance.

External inputs still needed include the original Discovery and starter,
current fleet and staff rosters, approved pricing and rules, approved
disclosure, and separate Meta and Asaas test accounts and acceptance.
The demo remains isolated. Preserve ERP routes, existing migrations and
all historical payment and operational records.

## Prompt for the next model

```text
Work in hiphopmgmt/ProGuard on codex/proguard-functional-demo.
Read AGENTS.md and docs/mary-v1/CURSOR-HANDOFF.md, then SPRINT-PROGRESS.md.
Execute one sprint boundary at a time. Sprint 06 local slice is done.
Production remains NO_GO. The next work is external acceptance, not a new
local feature, unless the operator names a leftover from M24.
Preserve ERP-first invariants, existing gates and current behavior.
Use an isolated PostgreSQL and synthetic data. Keep real sends, charges,
remote migrations and deployments off until explicitly authorized.
For each delivery, implement through the normal entry point, run real
tests, record what passed and what remains, and commit the scoped changes.
Do not treat a demo, simulated receipt or local build as live acceptance.
```
