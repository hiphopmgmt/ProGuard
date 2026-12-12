# Universal notification engine — phase 3 (2026-12-12)

## Candidate increments
- Explicit owner subscription per vessel and lifecycle event: admin MFA, current vessel owner, specific independently verified customer link, active service_updates consent and explicit enrollment evidence. Same-department customer/vessel/thread only; cross-department commercial-owner routing is intentionally not enabled. Owner route selection exposes only vessel name and masked WhatsApp suffix to the administrator. The owner text payload includes vessel and relevant planned departure, never staff commands or financial data. Existing Meta session requirement applies; no owner template outside the 24-hour window. Consent/identity renewal requires a renewed subscription. Current owner, privacy requests, shared/pending identity, blocked contact, thread state, channel status, stage, window and exact message are rechecked before claim. Deduplication uses existing per-event/destination uniqueness. Existing rate limits (3 proactive messages per rolling day, 30-minute spacing) remain; not every rapid lifecycle change necessarily sends.
- Reliability report: bounded 1–30 day period, existing CRM/financial scope and MFA requirements; event totals and per-kind metrics, exact matched provider receipts as delivery evidence; missing receipt after 15 minutes, uncertain/expired leases, failed, expired queue, cancelled and pending states separated. Up to 100 review rows without recipient phone numbers. Read-only diagnostic, not automatic recovery or resend. The 15-minute cutoff is a conservative engineering default, not a provider SLA.
- ERP: owner subscription and revocation controls, seven-day reliability dashboard and review queue. Mary authenticated ERP chat: "Relatório de notificações | 7" or "Confiabilidade das notificações | 30". No direct WhatsApp analytics or owner commands added.

## Ordered review scripts
1. supabase/drafts/mary-notification-fanout.sql
2. supabase/drafts/mary-notification-personal-state.sql
3. supabase/drafts/mary-notification-preferences.sql
4. supabase/drafts/mary-notification-operator-scope.sql
5. supabase/drafts/mary-notification-owner-scope.sql
6. supabase/drafts/mary-notification-reliability.sql

Combined PostgreSQL rollback passed all six regression files (fanout, personal state, preferences, operator, owner, reliability). Owner tests cover missing consent, exact eligible payload, repeat tick, consent revocation, changed owner, changed stage, admin-only read and private grants. Reliability tests cover false delivered status without exact receipt, receipt correlation, uncertain status, financial exclusion, cross-department isolation and invalid date window. Four JS tests added for read-model integrity, freshness and explicit query grammar. Latest exact-SHA CI/build status must be checked separately. No actual notification sent, no persistent schema changes, no consent recorded.

## Remaining
- PR #5 remains nonmergeable against develop; reconcile newer semantic-worker/runtime and cognitive SQL before approved publication. These files are drafts, not migrations. Do not bypass prior migration restriction.
- Actual owner/customer verification, consent and explicit per-event subscription, provider-approved owner template, cross-department owner routing with a distinct scoped approval, assigned sailors, nominal escalation to an authorized manager, push, real-time synchronization and scheduled/recovery worker are not complete.
- Existing throttles may suppress rapidly occurring events. Missing event backlog after outage, review resolution/audit workflow, uncertain delivery reconciliation and actual real-channel acceptance need further work. Report is not a full recovery engine. No automatic resend or claim of production readiness.
