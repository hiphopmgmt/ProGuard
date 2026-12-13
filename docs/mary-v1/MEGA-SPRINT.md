# Mary | ERP-first completion plan
Planning baseline 2026-12-13 · codex/proguard-functional-demo · 5e70c66 · release blocked

## Outcome and operating boundary
Demonstrate a verified customer's request from first message through service completion, payment reconciliation where required, escalation, and feedback. Every consequential answer must point to a committed ERP event or clearly state that a request is pending. Preserve the complete ERP, card flows and isolated /demo.

Use [ERP order](../ERP-FIRST.md), [business decisions](APPROVED-BUSINESS-DECISIONS.md), [release gates](TWELVE-GATE-CLOSURE.md) and [preview instructions](../DEMO-CODEX-HANDOFF.md). December 11 observations are historical. The preview uses browser state. Existing WhatsApp receipts do not prove autonomous operation. The inbound worker is review-only. Sandbox checks do not settle money. Reassess before implementation.

Six proposed two-week iterations assume two backend engineers, one web engineer and one QA engineer with product, design, operations and finance reviewers available. Roles indicate accountability, not staffing commitments. Reforecast after S1 using actual throughput. No procurement. External approvals have no assumed date. Work locally with synthetic fixtures, mock clocks and provider doubles. Keep external delivery, paid inference, real data, provider setup, remote migrations and deployments off. Track blocked acceptance separately even when local simulations pass.

## Execution board
Each row starts open. Split each into local implementation, independent verification and external acceptance where relevant. One active implementation per engineer. Pull the first unblocked row in priority order within the iteration. Review blockers daily, demonstrate on day 9 and record evidence on day 10. Carry unfinished dependencies forward before starting their dependents.

| ID | Iteration | Priority | Lead | Needs | Deliverable and pass condition |
|---|---|---|---|---|---|
| M01 | S1 | P0 | Product | — | Reconcile Discovery, starter and ERP requirements against the branch. Record missing artifacts, module gaps, owners and scope decisions. No invented defaults. |
| M02 | S1 | P0 | QA | — | Freeze isolated fixtures, capture baseline ERP and mobile demo journeys, deny outbound traffic and prove reset restores state. |
| M03 | S1 | P0 | API | M01 | Map verified identity to customer, delegated vessel rights and staff department. Test visitor, customer, delegate, operator, manager, finance, admin and owner. Deny revoked, cross-account and cross-department access under RLS and require MFA where applicable. |
| M04 | S1 | P0 | Data | M01 | Reconcile migration history including later context definitions. Rehearse forward reconciliation, restore and rollback on disposable DB. No replay of older SQL over newer functions. |
| M05 | S1 | P0 | Operations | M01 | Inventory approved fleet, jet ski IDs, capacity, staffing, service terms, cancellation windows and prices. Missing data blocks availability or quote. Preserve draft status. |
| M06 | S2 | P0 | API | M02 M03 M04 | Deliver audited ERP commands with idempotency, version checks and transactional outbox. Crash after commit and retry produce one transition and one event. No model or n8n direct writes. |
| M07 | S2 | P0 | Data | M03 M04 | Separate short thread state from consented long-term facts. Store provenance, retention and correction history. Verify restart, 31-day return, consent withdrawal, deletion and shared-phone isolation. Never merge by name alone. |
| M08 | S2 | P0 | Web | M03 M06 | Mary AI inbox with owner, queue, summary, pending actions, transfer and audited resume. Complaints, emergencies, repeated confusion and human requests suspend automation immediately. Test per-thread and global pause. |
| M09 | S2 | P0 | QA | M02 M06 | Add redacted traces, queue health, latency, failure alerts, cost counters and zero-spend switches. Test quota breach, provider outage, uncertain delivery and manual recovery. |
| M10 | S3 | P0 | API | M06 M07 M08 M09 | Implement verified WhatsApp input and outbox delivery behind disabled flags. Check opt-out, session and template eligibility, deduplicate receipts, handle late events and hold uncertain sends for review. Validate with replay fixtures first. |
| M11 | S3 | P0 | Web | M07 M08 | Implement concise pt-BR tone, assistant disclosure, fragmented turns and corrections. Five messages changing departure time create one draft at the final time. Clarify ambiguity and never infer purchase consent from history. |
| M12 | S3 | P0 | API | M07 M10 | Integrate audio queue, local transcription, images, video with audio, PDFs, location and contacts. Limit file size and retention. Test noisy speech, unsupported media, conflicting captions, malicious document instructions and low confidence. Clarify or transfer before writes. |
| M13 | S3 | P0 | Data | M06 M08 M10 | Persist deadlines at 5, 20 and 60 min from one unanswered prompt. Unique prompt and step, atomic claim, final eligibility check, skip missed steps. Test restart, concurrent workers, reply, payment, expiry, handoff and opt-out. |
| M14 | S4 | P0 | API | M05 M06 M11 M13 | Implement launch, preparation, fuel, departure, return and storage with linked tasks. Zero boats routes to staff, one skips menu, multiple show authorized options only. Revalidate ownership, stage and constraints on commit. |
| M15 | S4 | P0 | API | M05 M06 M11 | Deliver availability, quotes, holds, booking, rescheduling and cancellation. Two simultaneous requests cannot overbook. Only an authorized human confirms after all required terms, allocation and payment checks. |
| M16 | S4 | P1 | Data | M03 M05 M06 M09 | Bind every eligible BRL receivable to a verified account and department. Recompute remaining cents after partials. Require explicit customer disclosure policy before exposing personal balances. Validate approved Asaas allocation, expiry and changed balance before returning Pix. |
| M17 | S4 | P1 | Data | M16 | Support consolidated and individual Pix, second copy, statement, receipt and reconciliation. Verify RECEIVED independently. Duplicate, late, refunded or mismatched events go through deduplication or review. No settlement by screenshot. Finance-only verified close with segregation of duties. |
| M18 | S5 | P1 | API | M14 M15 M17 | Follow committed operations through completion. Trigger opted-in status, delay, due date, document, maintenance, return and satisfaction messages. Respect local hours, frequency and spend limits. Suppress stale events. |
| M19 | S5 | P1 | Web | M07 M08 M09 M13 | Complete Mary AI dashboard, memory correction, persona, permissions, knowledge, automation settings, audit, cost and simulator. Keyboard, screen reader, error, loading, empty and offline states. Verify 320, 390, 768 and 1440 px. |
| M20 | S5 | P1 | Product | M05 M11 M15 | CRM lead, contextual proposal, relevant extras, abandonment, reactivation and conversion tracking. Recheck prices and consent. Reject unapproved discounts. Store only reviewer-approved knowledge with source, version and rollback. |
| M21 | S5 | P1 | API | M03 M06 M08 | Complete customer updates, documents, maintenance orders, notifications and management queries. Verify staff totals against ledger, deny unauthorized exports and audit writes. |
| M22 | S5 | P2 | API | M10 M12 | Reuse channel contract for Instagram. Test separate identities and permissions. Prototype optional voice responses and multilingual fallback with local fixtures. External activation remains gated per channel. |
| M23 | S6 | P2 | Data | M05 M18 M21 | Prototype dated marine weather, wind, tide and alerts with source and freshness checks. Suppress stale advice. Executive reporting, recommendations and demand forecasts require scoped data, backtesting against a simple baseline and human review. Disable when data is insufficient. |
| M24 | S6 | P0 | QA | M12 M13 M14 M15 M17 M18 M19 M20 M21 M22 M23 | Run the matrix below, ERP regressions, load, outage, recovery and accessibility tests. Publish evidence by feature. Unverified capabilities remain disabled and open. |
| M25 | S6 | P0 | Release | M24 | Reconcile all twelve gates, rehearse rollback, obtain independent acceptance and present a release decision. No automatic promotion. |

## First five working days
1. Product collects sources and unresolved decisions. QA pins the commit, test commands and no-egress harness.
2. API draws the actor/action matrix. Data lists actual migration ordering and missing foreign keys. Web captures principal mobile journeys.
3. Write failing tests for cross-customer reads, duplicate launches, expired sessions, missing fleet data and human takeover. Operations reviews exceptions.
4. Rehearse database restore in isolation. Compare schema and ERP regression results. Design the launch and escalation flows with operations.
5. Review gaps and classify each as local, owner decision or external acceptance. Recalculate capacity and assign S1 fixes. No feature unlock on missing evidence.

## Integrated acceptance scripts
| Case | Procedure | Observable result |
|---|---|---|
| A · M03 M07 M11 M12 | Send fragmented text and audio, change 10 to 11, restart and later revoke consent | One corrected draft, no inherited authority, no retained revoked preference |
| B · M13 M14 M18 | Select second owned boat, request fuel, replay the message, complete all stages | One task, correct vessel, committed status sequence, no duplicate notification |
| C · M13 M16 M17 | Use synthetic 750 + 250 − 50 BRL, request Pix twice, send receipt and replay provider event | 950 BRL once, no credit from chat, one verified allocation, no automatic reservation confirmation |
| D · M08 M10 M13 | Advance a fake clock across 5/20/60, pause worker, resume, reply during dispatch and transfer | At most three, no catch-up burst, no stale send after cancellation, human retains ownership |
| E · M05 M14 M15 M17 | If a 10-minute launch timeout is approved, expire at 10 and receive late payment | Only 5-minute reminder eligible, no 20/60 nudges, reconcile late payment and recheck availability before new request |
| F · M06 M09 M10 M15 | Race last slot, lose provider acknowledgment, retry after restart | No overbooking, uncertain send quarantined, traceable recovery |
| G · M19 M20 M21 M22 M23 | Switch roles and channels, review suggested rule, revoke permission and simulate stale marine feed | No leak, no automatic learning, no unsupported advice, accessible controls |

## Evidence and release
Run node --test tests/*.test.mjs packages/booking/*.test.mjs apps/web/tests/*.test.mjs (283 passed at planning baseline). Also require clean builds, type checks, isolated browser tests, PostgreSQL rollback regressions and separately authorized provider verification. For each row record commit, fixture, expected and actual results, redacted trace, reviewer, remaining issues and rollback. Local tests alone do not close live gates.

Gate mapping from TWELVE-GATE-CLOSURE.md · fresh_audit M01/M25 · context M04/M07 · nautical M14 · knowledge M20 · catalog and jetski M05/M15 · whatsapp M10 · instagram M22 · audio M12 · memory M07 · handoff M08 · attestation M25.

Proposed targets for a reviewed pilot window of 30 days with sample sizes reported by channel. Text first response p95 ≤5 s from verified inbound to provider acceptance, ≥90% eligible cases resolved without human intervention, ≥95% positive surveys among respondents, ≥99.9% availability by minute, 100% audited writes. Any unauthorized disclosure, duplicate charge or material financial error stops affected automation immediately. Preserve evidence, pause dispatch, route to human review, reconcile pending work and restore the last approved version before controlled re-enable. No blind payment retries.

Owner decisions before external validation include approved catalog and staff roster, disclosure scope for personal balances, launch timeout and late payment treatment, retention, notification windows, channel accounts and explicit spend authorization if needed. After separate approval only, progress from review-only to restricted pilot to wider activation per capability. A narrower pilot never constitutes full completion.
