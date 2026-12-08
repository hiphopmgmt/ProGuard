# Browser acceptance — Sprint 08
Run against the exact protected preview in an authorized browser. Test desktop 1440x900, tablet 768x1024, mobile 390x844, reduced-motion, keyboard-only. Record screenshots and actual pass/fail. No paid sandbox provisioned.
1. Open /ui-preview; confirm demo banner, Geist fonts, no horizontal page overflow.
2. Click Financeiro → submenu overlays primary, menu width unchanged; return reverses motion; swipe on mobile, vertical scrolling does not trigger.
3. Verify mobile bottom navigation, safe area, + sheet; open/close via Escape and check focus restoration.
4. Open notification panel, mark read and verify sidebar count; archive/restore.
5. Search "conciliacao" without accent; switch to Registros; open a record.
6. CRM → Clientes: change density, hide column, inline edit and cancel, sort, filter, paginate and CSV. Confirm selected filtered deletion only, undo.
7. Finance scanner: use synthetic sample, review, create draft; confirm linked row cannot be edited/removed generically. Verify no bank or real database traffic.
8. Department overview: access each of ten departments and verify relevant KPIs and subsection links.
9. Dashboard: toggle widgets and restore; open onboarding and navigate back.
10. Integration → Central de automações: configure rule, simulate matching/nonmatching department and approval. Verify no real execution.
11. Observe actual lazy-loading fallback on throttled network, empty states, error recovery and reduced motion.
12. Run Lighthouse and automated accessibility/visual regression checks when authorized browser runner available. Do not claim WCAG or performance scores without results.
