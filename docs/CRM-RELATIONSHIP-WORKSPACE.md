# CRM relationship workspace and contextual navigation

## Baseline and research
The initial live CRM was a 100-row list and inline form. The existing mary_customer_360 RPC contains verified identity links, inbound interaction history, consent/privacy and booking data. Retained all of those capabilities. HubSpot's contact properties reference (https://knowledge.hubspot.com/properties/hubspots-default-contact-properties) distinguishes last activity, last contact, next activity and lifecycle stage. Adapted to ProGuard's marina, nautical storage/care/rental/sales, restaurant, lodging, events and licensing services. Not a claim of full HubSpot parity.

## Implemented
- Role/page contextual action registry shared by secondary CTA and quick-create bottom sheet. Only real routes and forms; read-only modules do not show fabricated creation actions. Single-link modules do not open the secondary rail. Department shortcuts open shared operational forms where department/service still must be selected.
- CRM list grouping by lifecycle, source or department, Kanban by lifecycle, search by profile/contact/tags/interests, stage/source/department filters, ordering, scoped KPI cards, editable profile and actual contact/visit history.
- Modal create/edit using atomic guarded RPC with pending spinner, local feedback, idempotent create and version-controlled profile update. Existing archive available in customer detail; no hard deletion.
- Profile fields: person/company, name, email, phone, company name, city/region/country, lifecycle, source, preferred channel, department, tags, interests, next follow-up. No unneeded sensitive IDs, credentials or health data. Preferred channel is not consent.
- Latest contact: explicit logged contact or inbound message after current verified identity binding. Last visit: explicit visit or recorded check-in event. Last purchase: last verified booking receipt settlement date, only shown for finance-authorized readers; not total retail purchase history. Next booking: earliest future confirmed booking. No guessing, no fabricated values.
- Existing Customer 360° retains preferences, notes, identity, verified conversation history, privacy requests, consent and scoped financial receipt totals; adds profile, dates and manual activity timeline.
- Shared PendingSubmit applied to operational form buttons in CRM, procurement, tasks, sales, assets, maintenance, documents, knowledge, catalog, HR, marketing, finance and reservations/inbox selected routes. No simulated percentage progress for DB transactions.
- New private profile/activity tables have RLS enabled, no client table grants, explicit guarded private RPC/public invoker functions, existing audit triggers. No production release.

## Evidence
Hosted development migration crm_relationship_workspace applied. Synthetic SQL transaction passed: profile creation replay, contact and visit logging, activity replay, dates, update/version guard, future activity rejection, private grants and cross-department isolation. Rolled back all fixtures. Initial build error: missing PopupHeading help props, fixed in 55d026c; that revision built and preview reached READY. Later revisions require separate CI verification.

## Remaining
Not yet world-class acceptance. Directory intentionally limited to 200 recent customers; server-side search/pagination, unique identity dedup/review, assigned owners, pipeline drag-drop with versioned actions, advanced segmentation/RFM/retention, automated follow-up reminders, confirmed retail/restaurant/POS purchase data, full transaction timeline, dedup/import/export, customer groups/boat ownership and licensing records require more work and/or business data. Last payment branch was not tested with real/synthetic linked settled booking in this sprint; verified finance permission denial and contact/visit dates. Browser acceptance and full end-to-end testing pending. Original full discovery archive not recovered. Production remains protected.
