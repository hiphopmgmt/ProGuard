# Jet Ski on-site Pix — review candidate, 2026-12-25

Owner direction: defer all Asaas work until explicit authorization. No provider integration, credentials, webhook, settlements or customer communications were changed in this increment. Keep automated development focused on reservations and ERP operations.

## Evidence and implementation

Baseline PR #61 commit d33f381eb7c1bade2c3bb710e554a17ad411b8f8: previous booking-package 27/27 regressions, exact-SHA ERP validation success. PR #5 remains separate and diverged. This increment adds a review-only SQL draft, not a managed migration, so no automatic deployment of these functions is possible.

- Manager (department-scoped or admin, AAL2 MFA) configures an explicit per-service versioned policy with independently approved capacity, whole-hour maximum duration, booking horizon and terms. No seeded active policy, price, resource or invented commercial values. Existing catalog service must already be active and hourly Jet Ski.
- Positive-deposit policy/open quote and on-site policy are mutually exclusive. New advance-payment terms for an enabled on-site policy fail atomically, including rollback of the associated finance draft. Existing historical terms are preserved.
- Explicit manager confirmation of one HELD exclusive booking checks version, expiry, future service date, customer scope, active linked resource, exact buffered allocation, approved price and amount, capacity/duration, policy version, acceptance reference and manager-attested Motonauta credential review valid through service end.
- Snapshot stores full amount due at service, BRL Pix, zero advance, price/policy versions and approval evidence. References should be opaque internal evidence IDs, not document numbers or PII. No receipt, obligation or ledger movement is inferred. Identical confirmation retries preserve original audit/outbox; mismatching retries reject. Cancellation/operational transitions remain existing behavior.
- This is manual document attestation and not automated license validation. It is a single-resource hold only, not compound booking support; finance collection/reconciliation at the venue and customer-facing status display are separate review gates.

## Local test

`node --test tests/jet-ski-onsite.test.mjs` passed 1/1 on Node v24.24.0 and PGlite 0.6.4. All 123 real baseline migrations loaded in isolated memory; managed Supabase Auth/Storage stubs are the same as existing integration harness. Applied draft there only and ran a rollback SQL fixture. Tested: manager scope, MFA, execute grants, policy version, positive-deposit conflict, blocked nominal deposit with no finance draft, overlap exclusion, missing/outdated eligibility, stale amount and changed catalog price, inactive/missing allocation, fractional hour, expired hold, idempotent replay, one event/outbox, no drafts/obligations/cash movement, disabling policy without altering historical terms. Initial fixture had a non-existent department label; corrected to select another existing department and reran successfully. No Asaas-specific test was run by this sprint. Full exact-SHA CI and preview pending at publication; prior CI does not certify this change. PGlite is not a production RLS or concurrent independent-client test.

## Next

Review SQL security, RLS with actual authenticated role and concurrent transactions on approved isolated Supabase; add scoped read/preview and explicit ERP confirmation UI, then Mary action with human approval. Add on-site status and outstanding/settlement tracking without a payment provider. Validate compound bookings and actual catalog/eligibility. Do not publish service, apply a production migration, send a message or merge a PR without authorization. No production deployment; NO-GO remains.
