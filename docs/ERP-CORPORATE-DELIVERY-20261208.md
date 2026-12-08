# ERP corporate delivery — ten scoped increments, 2026-12-08

Status: ten scoped implementation increments grouped into five functional commits; not ten independently accepted full sprints and not complete production readiness.

| Increment | Delivered | Commit |
|---|---|---|
| 1 Suppliers | Departmental directory, optional CNPJ reference, contact, active/inactive | f8a29b4 |
| 2 Purchases | Request, independent approval/rejection/cancellation, partial receipts, linked payable drafts | f8a29b4 |
| 3 Inventory | SKU, minimum stock, opening and adjustment, issue, immutable movements, nonnegative stock | f8a29b4 |
| 4 Assets | Departmental assets, category, optional booking resource link | 5f7b996 |
| 5 Maintenance | Scheduled preventive/corrective/inspection orders, booking block, state transitions | 5f7b996 |
| 6 Work orders | Customer/asset links, due date, priority, version checks and event history | b7d425d |
| 7 Partners | Scoped register, referral/licensing/tourism category, contract reference | 85c0c65 |
| 8 Sales | Opportunity, estimated value, follow-up, controlled pipeline and stage history | 85c0c65 |
| 9 Documents | Metadata references, issuance/expiry and independent approval/archive | 48b81b0 |
| 10 Reporting | 16 scoped corporate indicators, current vs period distinction and date filters | 48b81b0 |

Five hosted migrations applied and committed. Five SQL smoke suites passed, using synthetic records rolled back:
- Procurement: approval, receipt replay, partial/complete receiving, finance draft amount, negative stock and excess receipt rejection, department isolation.
- Assets/maintenance: schedule, linked booking allocation, replay, overlap rejection, start/complete state, release and scope.
- Work orders: creation/replay, transition/version validation, event history and department scope.
- Sales/partners: pipeline sequence, closed-stage guard, history, replay and department scope.
- Documents/reporting: independent approval, replay, role and department isolation, expiry and low-stock KPIs, date range validation.
Privilege inspection: all 12 new tables grant authenticated SELECT only; no anonymous or public grant returned. Mutations through explicit guarded RPCs. Existing private audit and outbox reused. Security advisor returned only informational findings for private RLS tables without client policies, not a full security audit. Total shared database also includes concurrent Mary/ops changes: do not attribute the entire table count to this delivery.

Technical choices: integer stock quantities; single SKU per purchase request; no fiscal inventory valuation; recorded receipts create drafts, not transfers; maintenance blocks only planned window, requires operational extension process for overruns; manager/admin with MFA control master data, receipts and maintenance; independent purchase and document approval; sales estimate is not revenue; document references only, no file upload or signature. RLS enforces scope. No real inventory, partner, document or commercial data seeded. No production release.

Remaining: multi-item purchases, taxes, supplier invoice deduplication, fractional quantity, inventory valuation/lots and transfers; full asset lifecycle, safety/overrun rules; actual departmental workflows and capacity booking, payroll and HR, marketing, accounting/DRE, bank/gateway integration, secure document storage and signatures, full audit/BI, authenticated browser/E2E and concurrency/load testing, production acceptance. Existing discovery/starter archive not recovered despite search; scope selected from ERP-first plan and current source, needs reconciliation.

CI and protected preview status must be confirmed for exact commit. Concurrent work on Mary/ops was detected in develop; this document is based on the corporate commits only.
