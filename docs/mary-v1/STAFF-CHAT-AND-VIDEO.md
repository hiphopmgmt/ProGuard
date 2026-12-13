# Staff chat and media review

Candidate only. No live channel, model, payment, database upgrade or deployment was exercised. The authenticated staff API and the local demonstration have different trust boundaries.

## Traceability

| Request | Implementation and limits | Evidence |
| --- | --- | --- |
| CRM | Explicit staff registration by exact department or ID under existing customer RLS and audit trigger. Per-actor reference deduplicates replay, conflicting data fails. Never infer a registration from an attachment. | tests/integration/mary-staff.mjs |
| Availability | Exact scoped catalog match and mary_sales_availability for one hour in Fortaleza. A named service, date and party can carry over to a new hour. No results are cached. Existing full ISO commands cover other intervals. | tests/mary-dialogue.test.mjs, tests/integration/mary-staff.mjs |
| Booking changes | Existing quote, acceptance and approval flows stay authoritative. Rescheduling creates an idempotent staff review task against a locked, current booking version. It does not move allocations, change charges or confirm a booking. Confirmations still require human authorization per APPROVED-BUSINESS-DECISIONS.md. | tests/integration/mary-local.mjs |
| Chat scope | Internal ERP context key is actor plus thread. Existing role, MFA and 30-minute read limit remain. The panel keeps messages and hourly refinements in memory, one set per conversation. Only the default opaque thread ID survives a page reload in session storage. This is not permanent transcript search. Channel threads use their existing separate identity and retention rules. | tests/integration/mary-local.mjs and mary-chat-browser.mjs |
| Video | Staff attachments and Inbox manual uploads support browser-decodable MP4/WebM up to 3.5 MB and 60 seconds. Authorized WhatsApp download supports MP4 with existing account, origin, integrity and size checks. The browser prepares a six-frame JPEG locally. External vision requires consent, server flags and budget. The job digest describes the submitted JPEG. No soundtrack analysis, continuous tracking or automatic action from media. Instagram requires manual upload. | tests/integration/mary-chat-browser.mjs and tests/mary-dialogue.test.mjs |
| Simulated operations | Demo chat uses the same demo reducer as the UI for customers, availability, pending requests, launch, tasks and notices. Only pending simulated requests can move directly. No remote data or channel side effects. | tests/mary-dialogue.test.mjs and tests/demo-browser.mjs |

## Staff examples (pt-BR)

Use **Comandos** and submit the draft for help. Use unique references for distinct operations.

- Cadastrar cliente | Marina | Cliente Teste | - | - | cadastro-001
- Tem Jet ski dia 01/02/2027 às 9h para 1 pessoa?
- E às 10h?
- Solicitar reagendamento | ID reserva | versão | 2027-02-01T10:00 | UUID da solicitação
- Criar tarefa | Marina | Revisar equipamento | Conferir inventário | - | tarefa-001
- Ferramentas náuticas

## Local checks and rollout

Run the standard test and build commands from the handoff. Run the staff adapter test with Node 24 using node --experimental-strip-types tests/integration/mary-staff.mjs. Install @electric-sql/pglite 0.6.3, playwright 1.66.0 and esbuild 0.28.2 in a temporary directory, then copy mary-local.mjs and mary-chat-browser.mjs there. Run those copies with the repository root as working directory, CHROMIUM pointing to a Chromium executable and ffmpeg on PATH. PGlite uses isolated tables and stubs for auth, tasks and budgets. The browser intercepts the API. Neither exercise proves deployed permissions or provider quality.

Before rollout, test the three 20261213 migrations against a disposable schema with all prior migrations, authenticated RLS identities and concurrent retries. Check lock impact before changing the primary key. Roll back clients first if needed and retain the additive RPCs and composite key until a reviewed database reversal. Restoring the old actor-only key could discard conversations. Verify model consent, quotas, Meta channel ownership, opt-outs, inbound/outbound receipts and handoff in staging. Use the existing release gates. No new automatic sending policy is enabled. Automated Instagram media ingestion, unattended visual triage, durable cross-session staff transcripts and unrestricted autonomous writes are not implemented here.
