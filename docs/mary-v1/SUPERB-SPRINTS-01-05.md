# Superb sprints 1–5 — operational closure evidence

Implemented in the existing authenticated ERP Mary route. Not registered in the WhatsApp staff dispatcher. Existing authenticated session, request budget, MFA rules, table RLS and scoped domain RPCs remain authoritative. No new tables or grants. No production mutation or outbound provider calls during development.

| Command | Input | Effect |
|---|---|---|
| Ferramentas operacionais | none | Lists the typed commands |
| Manutenções pendentes | none | Scoped planned/in-progress maintenance orders, overdue and critical labels |
| Zeladoria náutica | asset UUID, lavagem/limpeza/flush/bateria/capa/inspeção, observed description, unique reference | Creates existing service work order; no physical execution claim |
| Vagas náuticas | active garagem service UUID, future local start/end YYYY-MM-DDTHH:mm | Exclusive resource candidates using existing booking conflict query; not a reservation |
| Checklist de descida / Checklist de subida | none | Six-item suggested review checklist |
| Registrar checklist náutico | vessel asset UUID, descida/subida, six comma-separated ok/falha/nao_aplicavel outcomes, observed evidence, unique reference | Creates service work order with reported outcomes; failure routes critical priority; not operational clearance |
| Registrar avaria náutica | vessel asset UUID, low/normal/high/critical, observed description, unique reference | Creates service work order; no automatic block or release |
| Documentos a vencer | optional days 0–90 (default 30) | Approved documents with recorded expiry on or before cutoff, including expired; manager/admin only |
| Solicitar renovação documental | approved document UUID, description, unique reference | Creates scoped work order; manager/admin only; original unchanged |
| Pesquisar conhecimento | query | Existing published RLS-scoped results, narrow alias expansion and lexical reranking, source refs; no model execution |

All arguments separated with a pipe. Exact asset/service/document UUIDs come from the respective ERP module. Reuse the same unique reference when retrying the same request; existing work-order idempotency rejects changed arguments.

## Acceptance scope
- Existing work-order RPC is the single write path; no financial data or payment actions.
- Checklists are recorded in the service order description, not a dedicated structured inspection table or a launch interlock. Templates are suggested internal review outlines, not a regulatory compliance certificate.
- Garage candidates are time-based; physical dimensions, berth assignment, custody, real occupancy, operator permissions and transfer history remain unimplemented in this sprint.
- Document renewal requests do not replace versions, validate authenticity or send proactive alerts. Existing document registry remains source of truth.
- Retrieval is lexical with known aliases, not embedding/vector or graph RAG. Persistent private customer memory remains pending.
- ERP route integration is not a WhatsApp integration. End-to-end real-role browser checks, verified staff dispatcher integration, transactional migration review and production release remain open. Existing blocked migration not circumvented.
- Corrected the earlier document regression wording from "não altera" to the implemented "nem altera". CI for initial nine operational tests passed at 74aa35e. Additional inspection, renewal and alias tests added at 0e96ef3; verify final CI separately.

## Next gates
Persist dedicated inspection item/evidence lifecycle; link nautical vessel to verified asset; authoritative physical storage occupancy; maintenance safety blocks and clearance; expiry scheduler with deduplication and acknowledgement; approved knowledge version/freshness and vector retrieval; same scoped tools through verified WhatsApp staff routing; full original discovery reconciliation.
