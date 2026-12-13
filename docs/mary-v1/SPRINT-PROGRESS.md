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
| M01 | Open | Inventory missing Discovery inputs and ERP scope |
| M02 | Partial | Reproduce local baseline with outbound traffic blocked |
| M03 | Open | Prepare actor and department access matrix |
| M04 | Partial | Rehearse migration replay and restore on disposable DB |
| M05–M25 | Open | Follow dependencies and evidence requirements in MEGA-SPRINT.md |

### Execution · first checkpoint

M01 source inventory and traceability recorded in [SPRINT-SCOPE.md](SPRINT-SCOPE.md). Original archives remain absent. M02 baseline f5d2829 passed combined 283 tests, two clean builds, two type checks and four Chromium sizes including blocked egress and explicit reset. Next verify authenticated staff paths against a throwaway database. The M01–M25 table above describes the entry state.
