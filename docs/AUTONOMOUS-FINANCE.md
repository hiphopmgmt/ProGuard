# Autonomous Finance — v0.7
Research references: https://support.ramp.com/ap-agents-available-in-ramp-bill-pay/ ; https://www.bill.com/product/accounts-payable/ ; https://www.vic.ai/accounts-payable ; https://contaazul.com/funcionalidades/conta-azul-ia/ ; https://ajuda.contaazul.com/hc/pt-br/articles/7454707570701 ; https://docs.cloud.google.com/document-ai/docs/processors-list ; https://learn.microsoft.com/en-us/azure/ai-services/document-intelligence/prebuilt/invoice ; https://www.bcb.gov.br/meubc/faqs/s/open-finance .
UI preview: actual client-side OCR with Tesseract, text-native PDF extraction and OCR fallback for image-only pages, NF-e XML parsing, text extraction, evidence review, exact-file hashing, possible reference duplicate detection, editable fields, document and review queues, draft-only AP/AR entries, 28 configurable workflow proposals. The automation controls configure local demonstration only, not an executing workflow engine. OCR language models may be downloaded; original document bytes are processed in browser; use synthetic data only until security/privacy review. No real financial data, persistence, payment, external model invocation or provider charges.
Production architecture: immutable private documents with content SHA-256 and tenant/department RBAC, malware scanning, file size/page caps, source metadata, idempotent job queue, deterministic XML/API first, OCR then multimodal structured-output extraction if needed, per-field evidence and calibrated confidence, normalized monetary integer minor units, approved plan of accounts and counterparties, 2/3-way matching, exact and semantic duplicate checks, verified bank/gateway events, deterministic policy gates, review by exception, immutable ledger and audit history. Separate document, obligation, payment, reconciliation, accounting entry. Never mark settled from receipt or model output. LLM is untrusted extractor/proposer; no raw SQL or payment execution. Human authorization for refunds, bank-account changes, high-risk/discrepant operations, and actual payment under configured segregation/MFA. Bank via authorized integration with consent; no credentials in browser. n8n only orchestration of non-authoritative tasks; transactional writes through audited backend.
Rollout: offline golden dataset (Portuguese diverse receipts, invoices, PDF, XML, tampering and duplicate cases); provider benchmark (Google/Azure/vision model) on per-field accuracy, false positives, latency/cost/privacy; shadow mode; assisted drafting; automate eligible low-risk records after measured gate; monitored reconciliation; authorized approval/payment integration last. Do not contract providers or change real database until authorized scope. Proposed metrics: straight-through rate on eligible documents, extraction accuracy by field, false auto-post rate, exception rate, reconciliation rate, time saved measured against baseline, cycle time, aging and cost per document. Target zero incorrect postings in critical acceptance cases; no absolute real-world guarantee.
Workflow backlog:
1. Captura omnichannel | Documentos por e-mail, WhatsApp e portal | Integrações | Entrada | Revisão
2. OCR + extração semântica | Campos, itens, impostos e evidência por campo | IA multimodal | Entrada | Revisão
3. Classificação contábil | Fornecedor, categoria, conta e centro de custos | Regras + IA | Classificação | Automático elegível
4. Deduplicação | Hash, chave fiscal, referência, contraparte e valor | Motor de regras | Controle | Bloquear
5. Matching de compras | Pedido × recebimento × nota fiscal | Motor de regras | Controle | Revisão
6. Conciliação bancária | PIX, cartão, extrato, tarifas e recebimentos | Banco / gateway | Conciliação | Automático elegível
7. Aprovação por alçada | Valor, risco, departamento, centro de custos | Workflow | Aprovação | Humano
8. Verificação de fornecedor | CNPJ, titularidade e alteração bancária | Regras + revisão | Controle | Humano
9. Contas recorrentes | Gerar previsão e conferir com documento real | Motor de regras | Contas a pagar | Automático elegível
10. Pagamentos em lote | Preparar lote, segregar aprovação e execução | Banco / gateway | Contas a pagar | Humano
11. Cobrança inteligente | Lembretes, PIX dinâmico e follow-up autorizado | Workflow | Contas a receber | Revisão
12. Receitas de reservas | Gerar título após regra comercial confirmada | ERP | Contas a receber | Automático elegível
13. Comissões e repasses | Calcular sobre base reconciliada | Motor de regras | Fechamento | Revisão
14. Rateio inteligente | Distribuir custo por departamento e centro | Regras + IA | Classificação | Revisão
15. Anomalias financeiras | Desvio de valor, vencimento, destinatário e padrão | IA + regras | Controle | Revisão
16. Previsão de caixa | Receitas previstas, obrigações, cenários e alertas | Analytics | Tesouraria | Revisão
17. Orçamento vs. realizado | Desvios por centro de custo, compras e recorrências | Analytics | Tesouraria | Automático elegível
18. DRE gerencial | Competência, plano de contas e fechamento | Ledger | Fechamento | Revisão
19. Fechamento assistido | Pendências, evidências e checklist de competência | Workflow | Fechamento | Humano
20. Auditoria contínua | Rastrear decisão, documento e alteração | ERP | Controle | Automático elegível
21. Solicitar documento faltante | Cobrar anexo e referência da equipe | Workflow | Entrada | Revisão
22. Recuperação de falhas | Retry idempotente, fila de exceções e reprocessamento | Workers | Controle | Automático elegível
23. Assistente financeiro | Perguntas em linguagem natural sobre dados autorizados | Agente IA | Análise | Somente leitura
24. Aprendizado supervisionado | Propor regras com correções aprovadas | IA + regras | Classificação | Humano
25. Alertas proativos | Vencimentos, caixa, inadimplência e desvios | Workflow | Tesouraria | Automático elegível
26. Cartões e despesas | Capturar recibos, vincular compra e política | Regras + IA | Conciliação | Revisão
27. Exportação contábil | Documentos e lançamentos por competência | ERP | Fechamento | Revisão
28. Reembolsos | Preparar solicitação; execução pelo financeiro | Workflow | Aprovação | Humano

Matching lab: deterministic exact amount/direction/party/date/reference matching, refuses multiple candidate obligations or repeated movements for same obligation; synthetic suggestions only, no settlement. Parser and matching tests included in apps/web/tests/finance-parser.test.mjs. Posted demo documents cannot be re-saved independently of linked draft.
