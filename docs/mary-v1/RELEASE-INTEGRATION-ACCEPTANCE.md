# Release integration — candidate reconciliation

## Git integration
Merge commit de90727d480b38f1280ad5f74bdd558f715f9230 incorporates develop e93f41f095ca929ddcdccec22c1cd22a7670988b and preserves candidate history. The eight changed develop paths included six new files and two runtime worker modifications. Semantic planning/certification retained; audio readiness and submitted-transcript telemetry retained. PR #5 is mergeable after reconciliation, still draft. No merge into develop or production promotion.

The two previously unapplied older migrations (20261211022327 and 20261211040826) are retained verbatim as legacy review drafts under supabase/drafts; removed from the automatic migration directory to avoid historical-order overwrites. Existing applied migrations from develop unchanged. No database changes or migration execution outside rollback testing.

## SQL review order
1. supabase/drafts/mary-context-forward-reconciliation.sql (6c88aa48): retain latest semantic outbound rendering, exact evidence/hash/handoff eligibility, mirror explicit greeting; resolved contextual subject/reset takes precedence, semantic fallback remains.
2. supabase/drafts/legacy-20261211022327_nautical_mary_bounded_operations.sql
3. supabase/drafts/mary-notification-fanout.sql (fe160da7): reconciled dispatcher preserves natural nautical command recognition and notification acknowledgement.
4. supabase/drafts/mary-notification-personal-state.sql
5. supabase/drafts/mary-notification-preferences.sql
6. supabase/drafts/mary-notification-operator-scope.sql
7. supabase/drafts/mary-notification-owner-scope.sql
8. supabase/drafts/mary-notification-reliability.sql

## Verified
- Context suite (five existing scripts) passed in transaction rollback; separate new context-semantic-integration-regression.sql passed actual inbound processing and public candidate selection with synthetic plans: Valentina price wins over wrong semantic fact, price followup, reset, semantic address answer, explicit greetings and invalidation on fact hash change. No model/provider call.
- Nautical + notification suite (eight existing regression scripts) passed in transaction rollback with reconciled dispatcher.
- All eight candidate scripts applied together inside a rollback transaction on current database at SHA 8c56db5b4b695cd25d9c86c5f0c3cec497b66f0f. Six representative regressions passed together: cognitive integration, nautical database + WhatsApp, notification fanout, owner scope, reliability. Full 14-test single-transaction run not executed due connector call cap. All 14 tested in groups as described; no persistent test fixtures or messages.
- CI passed at de90727d, 6c88aa48, fe160da7; Vercel preview at fe160da7 READY. Exact head 8c56db5b CI and preview were running at last check; verify exact latest SHA separately.

## Remaining release gates
Reviewed forward migration ordering, approved migration execution (do not bypass previous tool security restriction), fresh schema drift audit, browser and real-channel acceptance, verified contacts and customer opt-in, catalog activation/on-site payment transition, real provider sandbox and independent release authorization. Drafts are not installed. Existing public production behavior preserved. This is integration preparation, not a production go-live or full PRD completion.
