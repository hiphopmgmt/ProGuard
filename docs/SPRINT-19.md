# Sprint 19 — Mary bounded ERP orchestration
Status: development increment implemented; production release and full acceptance blocked.

Implementation commit: f8df724c1f97527acc139d757a5c4c59ca19c76d.
- Four allowlisted read-only tools: bookings by service start, tasks by due timestamp, financial drafts by creation date, approved obligations by due date.
- Eight relative periods in America/Fortaleza, with exclusive end boundary.
- Local Portuguese parser first; backwards compatibility with existing commands; optional OpenAI structured-output intent classifier for nonmatching input. No database records or tool results sent to the model. Raw user message would be sent only after explicit deployment configuration and privacy approval. No provider calls made in this sprint. The model cannot supply SQL, arbitrary RPC names, custom identifiers or execute actions. Invalid/refused/failed responses fail closed. Model output is never displayed verbatim.
- Server-side role checks and RLS, exact monetary formatting with BigInt; unsafe JS numeric inputs rejected. Approved obligations do not imply settlement or current balance.
- Atomic per-user budget 12 requests/minute, database membership/MFA gate, no content storage; maintenance pruning function exists, scheduler pending. This budget is not a global provider spend cap.
- Optional classifier defaults off; provider/model selection and billing need approval. Configuration stays server-side. Do not enable external processing for financial or personal data until privacy review.
- No changes to live WhatsApp or Instagram, which remain disabled.

Verification: nine Node v22.16.0 unit tests passed on local source with exact Git blob matches (orchestrator 8d87b2cf3751616406f91e30ecc0db6339d44084, tests ce6b4e8969c0c321e552ec9082a89b97c59a7316). Mock provider tests only. Hosted SQL transaction smoke suite passed: department isolation, finance access denial, MFA, per-user rate limit, private quota table denial, approved obligation aggregate; rolled back all fixtures. 23 tables RLS enabled, 15 informational findings for private tables without client policies, no other advisor findings in returned report. No real user or operational data. Vercel preview for implementation commit CANCELED. No full monorepo build, HTTP E2E, real MFA login, model quality evaluation, parallel quota stress test or authenticated browser acceptance.

Technical defaults selected: local-first intent classifier, optional OpenAI Chat Completions adapter, 12 requests/minute per user, no persisted messages, bounded relative date periods. All reversible. Need approved global spend limits, retention schedule, identity mapping, knowledge base, handoff workflow, conversation persistence with access controls, live integrations, and remaining ERP domain work before release.
