# Mary v1.0 — approved business decisions (2026-12-11)

Source: project owner's explicit answers to the v1.0 closure questionnaire, 2026-12-11. This record supersedes previous assumptions about reservation autonomy and Pix provider. Other security and approval gates remain in force. No live charges or production changes authorized by this record alone.

| Area | Approved decision | Implementation contract |
|---|---|---|
| Reservation confirmation | Human approval only | Mary collects requirements, checks real availability, prepares proposal and request; an authorized human must approve before confirmation. Verified payment alone never confirms. Existing database confirm_paid_booking requires a user and catalog-management authorization; domain state machine is aligned. Approval is not a substitute for required payment, allocation or valid timing. |
| Advance payment | Configurable per service | No global deposit percentage. Use explicit approved service terms, amounts, due dates and methods; missing policy blocks transactional quote/confirmation. No advance-payment exceptions unless configured and authorized. |
| Pix provider | Asaas | New Pix integration targets Asaas, not the earlier Stripe card prototype. No automatic disabling of existing unrelated card workflows. Separate sandbox/live credentials, fixed official API endpoints, server-side customer/payment mapping, approved charge request, unique internal reference, no blind retry after uncertain creation, webhook token validation, event deduplication, provider re-fetch, exact amount/method/reference verification, audit, settlement reconciliation, late-payment handling. Receipt image alone is not verification. |
| Finance autonomy | Consult, create records and close cash | For authorized internal users only; preserve RBAC, MFA, department scope, audit, idempotency and segregation of duties. Cash closing uses verified ledger records. No implicit authority to transfer funds, refund, change bank details, bypass independent review, or disclose finance to customers. |
| Fleet and catalog | Not yet supplied | Preserve inactive draft services/resources. Do not invent inventory, other prices or availability. Jet ski published knowledge remains BRL 750/hour, minimum one hour, motonauta license, Pix. Transactional activation requires actual jet ski resources and per-service payment policy. |

## Approved reservation journey
1. Identify service, date, time, duration, party and applicable eligibility.
2. Query actual inventory and published commercial policy.
3. Prepare request and route to responsible human; distinguish requested/held from confirmed.
4. Generate approved payment request if applicable; reconcile verified payment.
5. Only the authorized human's explicit confirmation operation may transition to CONFIRMED after all applicable prerequisites.
6. Notify customer only after the ERP commits the result. If hold expired or resource conflicts, recheck and reconcile rather than confirm.

## Asaas development
Use Sandbox first, with no real customer data. Credentials must be entered in authorized secret configuration, not source control or chat. Separate production activation after sandbox charge, webhook, reconciliation and replay tests. Verify payment status RECEIVED rather than treating preliminary CONFIRMED as settled. Account setup, webhook provisioning, provider implementation and real acceptance remain pending.
Official references:
- https://docs.asaas.com/reference/criar-nova-cobranca
- https://docs.asaas.com/docs/receba-eventos-do-asaas-no-seu-endpoint-de-webhook
- https://docs.asaas.com/docs/sandbox

## Scope note
These are approved requirements, not a claim of full implementation. Domain tests added for human approval and payment separation. End-to-end authorization, per-service policy coverage, Asaas integration and actual financial close through Mary require acceptance testing. No database migration was applied by this change.
