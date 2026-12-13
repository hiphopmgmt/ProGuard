# Asaas Pix — sandbox acceptance and integration gate

Status: isolated provider adapter, not connected to the ERP runtime. CI uses synthetic responses only. No external Asaas calls, charges, customers, payment links or settlement records were created by this sprint.

## Implemented
- `apps/api/src/asaas-pix-sandbox.mjs`: explicit sandbox-only configuration, fixed API host, approved charge snapshot validation, exact integer cent correlation, Pix copy-and-paste retrieval, webhook token comparison, event ID extraction, independent provider re-fetch.
- `tests/asaas-pix-sandbox.test.mjs`: nine tests including forged event, wrong amount/customer/reference/method, missing approval, late payment, refund, duplicate-creation avoidance at adapter level (no internal retry), invalid mode and expired QR.
- Received evidence is not cash settlement and never confirms a booking. Existing booking domain requires verified human approval and valid allocation. The adapter does not accept or transmit personal identifiers beyond an already mapped sandbox customer ID.

## Integration gates — not yet implemented
1. Durable, sandbox-isolated charge ledger with explicit environment, unique charge reference, mapped sandbox customer, amount and approved policy snapshot. Independent reviewer and authorization before charge creation. Avoid sharing an obligation with another provider checkout.
2. Atomic one-use creation lease, unique provider payment ID, uncertain outcome persisted, no automatic retry after timeout; reconcile by reference before any manual replacement. Persist before reporting success.
3. Webhook controller: authenticate token, validate body size, persist unique event ID and payment ID before returning HTTP 200; reject conflicting replay. Fetch exact local charge by provider ID, then independently verify provider response. No trust in user receipts or webhook amounts.
4. Persist payment evidence in an isolated sandbox ledger, validate expiry and hold, route late or disputed payments to review. Sandbox never writes actual finance movements, confirms customer bookings or notifies real customers.
5. Independent finance reconciliation and human booking confirmation remain separate transitions. Actual fee/net amount and credit date require verified settlement records.
6. Add end-to-end tests for concurrent claims, worker crash, duplicate delivery, out-of-order refund, replay, no-cross-environment access, expired holds, revoked approval and reconciliation. No live activation until verified.
7. Configure sandbox keys directly in Railway secret settings only once a reviewed worker/controller and durable queue exist. Do not paste keys in chat or commit them. Separate sandbox customer data from real CRM. Then test charge, QR, simulated payment, webhook replay, and ERP evidence persistence.

## Provider references
- https://docs.asaas.com/reference/criar-nova-cobranca
- https://docs.asaas.com/reference/recuperar-uma-unica-cobranca
- https://docs.asaas.com/reference/obter-qr-code-para-pagamentos-via-pix
- https://docs.asaas.com/docs/receba-eventos-do-asaas-no-seu-endpoint-de-webhook
- https://docs.asaas.com/docs/webhook-para-cobrancas

## Release restrictions
The prior memory/nautical migrations remain absent from the active database. Do not bypass tooling security restrictions. Full v1.0 remains NO-GO. Catalog resources remain inactive pending verified fleet and per-service policy.

### Outstanding balance preview

In /demo, select Lucas in Mary's chat and request a launch or send "Pix".
The copyable DEMO string cannot be paid. Simulating settlement changes local
state only. Reload to reset the two illustrative balances.

The isolated approvedBalancePix helper requires a trusted readBalance adapter.
No runtime adapter or live checkout is enabled. Before integration, map all
receivables to the verified customer and department. Check chat authorization
and expiry on each read. Set complete only for a consistent snapshot of all
eligible BRL receivables with reconciled payments and no conflicting checkout
or unresolved settlement. Store approved charge allocations as pairs of
receivable ID and remaining cents. The helper checks the snapshot again after
provider lookup. Handle missing approval or mismatch through finance review.
Only independent payment verification and reconciliation can clear real debt.
