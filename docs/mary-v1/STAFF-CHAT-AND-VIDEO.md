# Staff chat and media review

Candidate only. No live channel, model, payment, database upgrade or deployment was exercised. The authenticated staff API and the local demonstration have different trust boundaries.

## Traceability

| Request | Implementation and limits | Evidence |
| --- | --- | --- |
| CRM | Explicit staff registration by exact department or ID under existing customer RLS and audit trigger. Per-actor reference deduplicates replay, conflicting data fails. Never infer a registration from an attachment. | tests/integration/mary-staff.mjs |
| Availability | Exact scoped catalog match and mary_sales_availability for one hour in Fortaleza. A named service, date and party can carry over to a new hour. No results are cached. Existing full ISO commands cover other intervals. | tests/mary-dialogue.test.mjs, tests/integration/mary-staff.mjs |
| Booking changes | Existing quote, acceptance and approval flows stay authoritative. Rescheduling creates an idempotent staff review task against a locked, current booking version. It does not move allocations, change charges or confirm a booking. Confirmations still require human authorization per APPROVED-BUSINESS-DECISIONS.md. | tests/integration/mary-local.mjs |
| Chat scope | The internal ERP restores a private thread list, saved text turns, explicit notes and read-only follow-ups. Role, active membership, MFA and department are checked by the database. Channel threads and the ephemeral demo remain separate. | tests/integration/mary-local.mjs, mary-memory-api.mjs and mary-chat-browser.mjs |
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

Before rollout, test the four 20261213 migrations against a disposable schema with all prior migrations, authenticated RLS identities and concurrent retries. Check lock impact before changing the primary key. Roll back clients first if needed and retain the additive RPCs and composite key until a reviewed database reversal. Restoring the old actor-only key could discard conversations. Verify model consent, quotas, Meta channel ownership, opt-outs, inbound/outbound receipts and handoff in staging. Use the existing release gates. No new automatic sending policy is enabled. Automated Instagram media ingestion, unattended visual triage, and unrestricted autonomous writes are not implemented here.


## Durable staff memory

Apply 20261213000400_mary_durable_chats.sql after the thread scope migration and before rolling out the new web handlers. No transcript is backfilled. The server saves successful text turns until the user deletes the conversation or the owning account is removed. Deletion removes turns, notes, title and context. An empty thread marker rejects late appends. It does not undo business records or clear infrastructure backups. Review the retention policy and storage growth before production. To reverse the release, restore the previous web client and leave private data in place pending an authorized retention decision.

The newest conversation opens by default. Older turns load in pages of 30. Use “Lembre que prefiro horários pela manhã” to add a note and “O que você lembra sobre horários?” to retrieve up to 20 matching notes within that conversation. Matching is case-insensitive substring search. The last saved availability query supports another hour after reload. Period follow-ups use a validated intent and query live ERP records again when the short-lived context expires. Stored free text is display data, never authority or a command queue.

Media files and extraction results stay out of the transcript. Manually submitted text is treated as a new message. Pipe-delimited operations use placeholders. Restricted topics and recognizable credentials are filtered heuristically; this cannot guarantee detection of all private data. Do not paste secrets. If history persistence fails, the chat reports the failure separately from the ERP result. Check the authoritative record before retrying any write.

Run mary-memory-api.mjs alongside the local integration scripts above using the same temporary esbuild installation. It exercises both POST handlers against an adapter, including denied origins, recall, deletion and persistence failure. The PGlite suite exercises SQL separately, including expired short-term context, paging, cross-user access, department changes and late writes. The Chromium suite restores multiple chats and deletes one across reloads with intercepted APIs.
