# Sprints 11–15 — bounded integration closure

Acceptance boundaries, agreed business rules preserved. All code is in the review branch. No production release, new role grants, live charge, customer message or migration execution occurred. The full original discovery/starter archive remains unavailable; the project files search recovered the existing knowledge base and media inventory, not the original complete PRD.

| Sprint | Implementation and acceptance boundary | Evidence |
|---|---|---|
| 11 | Injectable Sandbox Fetch HTTP transport: POST-only exact path, Asaas token authentication before reading body, JSON and encoding checks, bounded body, durable event acknowledgement, no production listener. | apps/api/src/asaas-sandbox-http.mjs; tests/asaas-sandbox-http.test.mjs (3 tests) |
| 12 | Authenticated ERP staff quote acceptance: explicit confirmation and real evidence, existing convert_mary_quote transaction, no confirmation or automatic retry, expired/replayed result described accurately. | apps/web/lib/mary-quote-acceptance.mjs; API route; tests/mary-quote-acceptance.test.mjs (3 tests) |
| 13 | Signed Meta batch deduplication: identical messages and receipts deduplicated; same ID with differing content or timestamp rejected. | apps/api/src/meta-communication.mjs; tests/meta-communication.test.mjs (+1 test) |
| 14 | Accurate audio worker telemetry: report submitted transcript, not persisted transcription; existing database rechecks privacy and can reject it despite successful lease finalization. Preserve bounded worker, failure handling, text operation. | apps/api/src/mary-whatsapp-audio.mjs; mary-worker.mjs; existing 8 audio tests updated |
| 15 | Executable offline release check of sanitized evidence; invalid input exits 1; NO_GO exits 2; positive preliminary evidence exits 0 with REVIEW_REQUIRED, never GO. | apps/api/src/mary-release-check.mjs; package script mary:release-check; tests/mary-release-check.test.mjs (4 tests including process invocation) |

## Real audit — 2026-12-11 18:40 UTC
0/10 active services, 0/5 active resources, 0 active priced services, 0 jet ski resources. WhatsApp enabled, 23 provider-accepted outbound messages, 0 delivered/read records, 0 uncertain sends. Instagram inactive, 0 audio jobs and transcriptions, context and nautical migrations absent, public knowledge enabled, 0 memory events, 10 pending handoffs, 0 release attestations. Fresh audit and published public knowledge were the two present preliminary signals; ten other signals blocked. This is NO_GO, not proof of full v1.0 readiness.

## How to use the closed increments
- Quote acceptance: `Registrar aceite de cotação | UUID da cotação | referência do aceite real | CONFIRMO`. The ERP session and RPC enforce access and business policy. An offer must already exist.
- Asaas HTTP transport is an injectable handler, not a running network endpoint. The handler may only be mounted in an isolated approved Sandbox process with a dedicated store, after provisioning and acceptance. Provider documentation: https://docs.asaas.com/docs/receba-eventos-do-asaas-no-seu-endpoint-de-webhook
- Release check: build API, export the sanitized result of docs/mary-v1/readiness-audit.sql as JSON, then run `pnpm --filter @proguard/api mary:release-check /path/to/evidence.json`. REVIEW_REQUIRED is not authorization to deploy.

## Remaining release dependencies (outside the above bounded acceptance criteria)
Actual Sandbox database role, deployment and credential setup; real Asaas E2E and settlement integration; verified staff WhatsApp command routing for new ERP tools; reviewed context and nautical migrations through the authorized release process; real catalog and resource data; outbound native audio, voice calls, Instagram account; verified end-to-end delivery and independent acceptance, full PRD reconciliation. Do not represent these as completed. No bypass of the previously blocked migration.
