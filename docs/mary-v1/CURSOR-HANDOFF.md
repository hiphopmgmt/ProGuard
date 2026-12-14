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
node tests/integration/db-run.mjs tests/integration/db-identity.sql tests/integration/mary-center.sql tests/integration/launch-fragments.sql tests/integration/mary-whatsapp-two-requests.sql tests/integration/sprint-04.sql tests/integration/sprint-04-fleet.sql tests/integration/finance-ledger.sql tests/integration/commercial-followup.sql tests/integration/sprint-05-sales.sql
node tests/integration/db-recovery.mjs
```

The last two commands require PostgreSQL 17 with btree_gist and an unprivileged
OS user. Set PG_BIN to the local PostgreSQL bin directory if needed.
See data-rehearsal.md for how the disposable harness emulates Supabase Auth
and Storage. No hosted credentials are needed for that harness.
Run the separate sprint-02.mjs, sprint-03.mjs, sprint-04-race.mjs and
erp-browser.mjs suites for changes in those paths.

The branch contains 108 SQL migration files. The inspected proguard-dev
ledger had 87 matching versions and 21 branch versions not present. That
project receives real WhatsApp traffic. The 21 were rehearsed locally only.
Never run an unreviewed batch against that instance. Before approved remote
rollout, compare the target version ledger and schema, restore a sanitized
backup in a disposable instance, run regressions and validate the exact
worker and web revisions. Preserve dependency order and use forward
reconciliation for drift. Do not assume a deployed migration can be renamed
or rerun. Do not grant role membership or seed real data from test fixtures.

## Remaining work in order

- **M18** · Existing scoped events cover nautical stages, completion surveys,
  reconciled Pix and consented commercial follow-up. Add customer-facing
  delays and due dates, document and maintenance notices. Several source
  records only carry department or asset scope. Introduce reviewed subject
  bindings where needed and fail closed if the recipient is uncertain.
  Test launch expiry, revocation, staff takeover and changes after queueing.
- **M20** · Scoped CRM conversion metrics and audited follow-up/reactivation
  exist. Staff can restore a retired knowledge version as a draft that requires
  independent review before publication. Add approved complementary offers with
  catalog eligibility and request-level dedup. Revalidate inventory, rates and
  consent before exposure.
- **M21** · Versioned contact edits and scoped ERP commands already exist.
  Reconcile management totals against independent synthetic ledger fixtures
  across departments and roles, and test denial and audit on export entry
  points. Do not expose or implement unauthorized bulk export.
- **M23–M25** · Build nautical source, freshness and fallback checks,
  independent demand and reporting validation, the end-to-end acceptance
  matrix and a release decision. Hold production activation until all
  applicable operational and provider gates pass.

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
Execute one sprint boundary at a time. Start with open M18/M20/M21 work.
Preserve ERP-first invariants, existing gates and current behavior.
Use an isolated PostgreSQL and synthetic data. Keep real sends, charges,
remote migrations and deployments off until explicitly authorized.
For each delivery, implement through the normal entry point, run real
tests, record what passed and what remains, and commit the scoped changes.
Do not treat a demo, simulated receipt or local build as live acceptance.
```
