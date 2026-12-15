# Commercial owner confirmation — 11/12/2026

Source: owner response in this project: "Quantidade de jet skis disponíveis: 5. Tarifas das embarcações: confirmados. Política de pagamento do jet ski: no local."

## Verified database changes

- DRAFT-JETSKI: BRL 750/hour, minimum 60 minutes, five active exclusive booking resources named Jet ski 01–05 and linked to the service. Generic internal labels, not official registrations. Existing tariff retained. Owner-confirmed fleet inventory audit events recorded.
- DRAFT-VALENTINA: BRL 1700/session; DRAFT-VIVA-VIDA: BRL 2400/session; DRAFT-PEROLA and DRAFT-JEAN-MERMOZ: BRL 4000/session. Six-hour package (360 minutes); price and catalog audit events recorded. Do not extrapolate other durations.
- Six existing public knowledge topics updated: jetski, passeios, valentina, viva_vida, jean_mermoz, perola_valor. Jet ski answer now specifies Pix on site, no advance deposit, motonauta license, five units subject to actual availability, and human confirmation. Four vessel tariffs explicitly owner-confirmed.
- Live read-only verification: five current prices, five active linked jet ski resources, zero active services. Six direct FAQ retrievals returned correct content. Context-forward and prior memory/greeting/commercial SQL regressions passed with rollback; production still has old context function.
- Other five service prices/terms and real availability of existing boat resource drafts not inferred. Internal published knowledge review remains a separate workflow; public KB updates do not constitute independent review of internal entries.

## Blocking incompatibility: payment on site

The live mary_sales_policies requires deposit_bps 1–10000; mary_sales_quotes and booking_payment_terms require required_minor >=1; confirm_paid_booking requires positive verified payment and valid allocation. A zero-deposit policy cannot be represented correctly by the current model. Do not set a nominal deposit, fake a payment or skip approval.

Required forward implementation: explicit versioned on-site Pix policy; zero advance requirement distinguished from full amount due at service; preserve existing positive-deposit policies; a separate manager-authorized confirmation transition from a valid accepted hold, after policy, license/eligibility, version, resource allocation and time checks, with immutable terms/audit/outbox; collection and reconciliation of actual payment at service remain distinct from booking confirmation. No automatic confirmation, no artificial settlement. Review capacity/duration constraints and operational calendar. Regression: positive deposits still enforced; on-site booking cannot be confirmed by unauthorized actor, expired hold, invalid eligibility or conflicting allocation; no cash movement before verified receipt; repeated confirmation idempotent.

Do not publish service until this path is supported and reviewed. The memory forward migration remains pending; do not apply the old blocked migration or bypass the security control. No provider calls, real bookings, charges or financial receipts were created in this task.

## Acceptance

04: public knowledge enriched and verified. 05: partial; confirmed tariffs persisted, publication pending. 06: inventory and price complete, payment path pending. Five draft boat resources still require operational confirmation; remaining services have no confirmed tariffs/policies in this response.
