# Sprint 27–36 — bounded operations and release-readiness increments
Development only; not a production or full-original-discovery acceptance claim.
27: persistent deterministic operational alert scanner (10 kinds), department and finance separation.
28: acknowledged/escalated/resolved alert lifecycle, revision checking, idempotent staff-created internal tasks.
29: one-shot internal maintenance worker, transactional hold expiry, expiry of pending outbound and uncertain lease recovery. Global advisory lock, run UUID replay, 30-second throttle.
30: n8n signed trigger contract, disabled by default, no arbitrary actions, service key stays in API. No hosted n8n or scheduler installed.
31–36: UI/assistant integration, diagnostics, audit and communication incident review, release checks, acceptance tests and runbook delivered as separate increments.
Three hosted migrations 20261208164212, 20261208164251 and 20261208164411. Rollback smoke tests passed run replay/throttle, staff denial, department and finance scope, alert acknowledgement/escalation/resolution, admin checks, task idempotency and stale revision, delivery review independence without requeue. Initial test caught missing audit entity_id; fixed via second migration. No real customer messages, payments, provider calls or permanent test fixtures.
Alert thresholds engineering defaults: upcoming booking 24h, quote expiration <=10min and expired within prior 24h, inbox waiting >15min, overdue tasks/maintenance/financial obligations, pending settlements/payment, uncertain delivery. Aggregated department/type counts, no identity or amounts in alert payload. Acknowledgement remains on same count; changes to count generate a new revision; replacement of underlying items at identical count is not detected. No customer reminders or follow-ups sent; internal staff tasks only. Tick scans real state at run time, not a continuously updated feed. No automatic scheduling. Global scan may require high-volume query tuning. No destructive retention or pruning. Reconciliation records human observation, not proof of delivery; uncertain state unchanged and never requeued. Release checklist is human attestation only, not automatic readiness certification.

31: authenticated /erp/automacoes central, real alert state, history and action forms, sidebar and bell integration.
32: Mary read-only operational alert query, validated scope/shape, freshness warning; no model call.
33: /erp/integracoes queue counts, channel mapping status, last worker runs; no external health claims.
34: /erp/auditoria central audit metadata (100 events, not all specialized trails).
35: admin outbound pause and independent uncertain delivery observation in Inbox; never requeue, no reactivation UI.
36: /erp/configuracoes evidence-based ten-item readiness checklist, acceptance tests, operational runbook. All unrecorded checks pending. No automatic go-live.
