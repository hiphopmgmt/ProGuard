# Knowledge, catalog and jet ski closure — 2026-12-11

## Live data changes
- Existing enabled public KB topics valentina, viva_vida, jean_mermoz and passeios were enriched with documented reference prices from Mary-ProGuard-Base-de-Conhecimento.md (09/12/2026). Source references retained and augmented. Prices explicitly marked non-binding and subject to current confirmation.
- Existing inactive DRAFT-JETSKI service changed from quote to hour, minimum 60 minutes retained. Inserted BRL 75000 minor-unit price with audit event owner_confirmed_jetski_draft_hourly_price. Verified amount 75000, BRL, hour, inactive, zero resource links.
- No other transactional prices were inserted. No services or resources activated, no fabricated inventory or terms, no live charges.
- Internal published knowledge and public KB are separate sources: public KB enriched, internal published entries not silently reapproved.

## Source-grounded catalog preparation
| Code | Name | Public reference (not binding) | Known advertised capacity | Pending |
|---|---|---|---|---|
| DRAFT-VALENTINA | Valentina | R$ 1.700 / 6 h | 12 | current tariff, verified resource, terms |
| DRAFT-VIVA-VIDA | Viva a Vida | R$ 2.400 / 6 h | 11 | current tariff, verified resource, terms |
| DRAFT-PEROLA | Pérola do Bonfim | R$ 4.000 / 6 h | 19 | current tariff, verified resource, terms |
| DRAFT-JEAN-MERMOZ | Jean Mermoz | R$ 4.000 / 6 h | 75 | current tariff, verified resource, terms |
| DRAFT-REFUGIO | Refúgio | unknown | unknown | current tariff, capacity, verified resource, terms |
| DRAFT-JETSKI | Jet ski | R$ 750/h (owner confirmed; price registered on inactive service) | unknown | actual rental units and availability, per-service payment policy, license verification |
| DRAFT-POUSADA | Hospedagem | R$ 440/night or R$ 420/night on two nights (reference) | 4 advertised duplex apartments | room inventory, occupancy, terms, current rates |
| DRAFT-LATE28 | Laté 28 | quote | unknown | menu and hours, resource/booking policy |
| DRAFT-EVENTOS | Eventos | quote | event-specific | resources and event policy |
| DRAFT-GUARDERIA | Guarderia | quote | unknown | real berth inventory and dimensions, terms |

Do not activate resources merely because they appear in advertising. Existing authorized ERP catalog workflow requires resource verification, linking and price/policy review. Jean Mermoz promotional reference is time-bounded and not approved as current tariff.

## Context
Live database inspection confirmed service_subject absent and a two-hour memory window. Updated forward-reconciliation draft to select exact published vessel price/reference for contextual price followups. SQL rollback tests passed the existing context, resume, greeting and operational-intent regressions plus 12-turn commercial flow. No migration applied. Old 20261211040826 candidate must not be applied over the newer develop migrations without approved forward ordering. Prior migration security restriction remains in force.

## Remaining
Authorize actual fleet units and terms; publish reviewed forward migration through approved release workflow; validate WhatsApp with delayed followups and actual catalog query. Gate 04 public knowledge active and enriched, gates 05/06 still blocked on actual resources and terms; no false attestation.
