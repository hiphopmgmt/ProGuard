# Functional Demo — Codex handoff

Branch: codex/proguard-functional-demo. Base candidate 50295e187cc792ac21ef195f83f32f9e8ae3a397. Demo route /demo is explicitly isolated from real ERP, Supabase and provider calls. Client state is in memory only, reset/reload clears it. Commercial reference prices follow approved owner decisions; customer, balance, resource availability and notifications are fictitious. Mary is a deterministic local simulation, not the live agent. No real user data, API keys, payment or messages.

## Codex task
Read AGENTS.md, docs/ERP-FIRST.md and this document. Continue from this branch. Preserve the full ERP and all candidate work; do not merge into develop or change production. Polish /demo into a presentation-ready experience using existing Geist/navy/gold identity. Exercise complete journeys: CRM -> booking with 5 one-hour jet skis -> explicit human approval -> no upfront charge; fleet launch -> task -> simulated multi-recipient notice -> return; finance record -> dashboard -> local Mary query; Mary contextual price follow-up/reset. Improve mobile/desktop, empty/error/loading states, accessibility, keyboard navigation, visual polish, navigation and screenshot verification. Add tests for all interactions; run pnpm test, web/API build and browser smoke test if supported. Document exactly what is real vs simulated. Do not expose or use production credentials, send real WhatsApp or charge payments. Keep demo isolated and clearly labeled; no auth bypass outside the exact demo route. Keep all production functionality on its own branch. Do not trigger external paid API calls or deployment without authorization; preview only within existing approved quotas, and report if blocked. Commit changes, provide exact commit SHA and verified preview URL if available. No unsupported claims of completion.

## Demo acceptance and reproduction

The UI runs the local reducer in apps/web/app/demo. Only the reference tariffs come from the candidate's commercial rules. Names, balances, hours, availability, vessel stages, tasks and notices are illustrative. Use fictitious inputs. Reload or confirm Reiniciar to discard the session. No database, authentication, payment, delivery, live AI or real inventory is involved. Production proxy and ERP routes are unchanged.

| Journey | Observable outcome | Coverage |
| --- | --- | --- |
| Clientes → Reservar | The selected customer carries over. Five one-hour requests occupy five units per slot. A sixth fails. Cancel releases capacity. Aprovar is a manual local action, with no ledger entry or charge. | functional-demo.test.mjs and demo-browser.mjs |
| Embarcações → Tarefas → Notificações | Launch creates a separate task. Each stage produces one shared simulated notice naming manager and operator. Read status is local. Return ends the cycle. | Both suites |
| Financeiro → Visão geral → Mary | Income and expense change the session balance. Mary reads the current value on request. | Both suites |
| Mary → Valores? → Outro assunto | Keyword rules retain vessel or jet ski context. Changing topic clears the subject while preserving chat history. | Both suites |

Run pnpm test, node --test apps/web/tests/*.test.mjs and the API and web builds per the validation workflow. Keep MARY_OPENAI_BUILD_PROBE=false and use no provider credentials. After the web build, run python3 apps/web/scripts/preview-demo.py on an isolated host with private port 3000. It serves /demo, the web manifest and static build assets only. No Next or API process is required.

For browser checks, copy tests/demo-browser.mjs to a temporary directory with playwright 1.66.0 installed. From there run CHROMIUM=/usr/bin/chromium node demo-browser.mjs. The script targets loopback, asserts the journeys at 1440, 390, 768 and 320 CSS pixels, checks for page errors and off-origin requests, and writes overview, booking, fleet and Mary PNGs per width. This covers Chromium only. Original Discovery and starter attachments were unavailable for a separate reconciliation.

## Owner-scoped launch menu

In Mary, use Simular cliente and Solicitar descida. Demo 01 has Valentina and Viva a Vida. Demo 02 has only Pérola do Bonfim. A new CRM customer has no vessels. The simulated request advances the selected vessel, creates a task and notifies the simulated team. Switching simulated clients clears the current conversation. The full staff fleet remains available in Embarcações.

The WhatsApp worker integration requires 20261213221235_mary_launch_selection.sql after the existing contextual-turn migrations. The numbered text menu uses verified, unexpired ownership in the same department. More than five boats use “mais” and “voltar”. The context stores the chosen vessel ID for review. The worker rechecks the fleet on choice and candidate generation. A menu expires after 15 minutes. No verified vessel means a staff handoff without listing any vessel. The real flow requests schedule details and preserves review, financial and delivery gates. It does not move a boat. No real message or migration was run on production. Run tests/integration/mary-launch.mjs with PGlite from the repository root for the local SQL contract.

### Mary reminder preview

In /demo open Mary and select “Solicitar descida” with the default customer.
Use “Simular 5 min sem resposta” and the subsequent controls to advance
the same conversation to 20 and 60 minutes. Without these controls the
page uses elapsed time from the unanswered prompt. A reply replaces the
old schedule, and the newest due message wins when a tab resumes late.
The simulation is in memory and ends on reload or customer switch.

The reusable timing and copy module is apps/web/lib/mary-reminders.mjs.
The inbound worker remains review-only. Live delivery needs durable
per-thread prompt IDs and deadlines, atomic deduplication per prompt and
step, and checks for newer inbound messages, opt-out, human takeover,
payment, expiry, closure and channel eligibility before dispatch.
