# Mapa da garagem — ProGuard

Product and acceptance contract for `/erp/garagem`. This extends the existing departmental workspace, not a second inventory. English documentation, Brazilian Portuguese operator interface. Requirements refer to the owner's selected items **4–18**. The reference image defines the visual direction, not ProGuard's inventory, dimensions, pricing or opening hours.

## Map experience

Open on the paired **Bloco A / Bloco B** floor. Show the actual ordered spaces on opposite sides of a wide central aisle, painted lines, aisle-side codes, low perimeter walls, soft contact shadows, a cool grey floor and white floating controls with royal-blue active states. Orient bows towards the aisle. Other levels (including MPB, C–F, Lancha Estação, Lanchas MPB, Reserva Bonfim, Jet Fica Fora and Box Armazenamento) retain their names and actual capacities. Empty floors offer creation, not invented slots. No fictional ramp, fuel pump or survey coordinates. This is a schematic, not clearance guidance.

| ID | Operator outcome | Verification |
| --- | --- | --- |
| 4 | Compact toolbar: level, search, filters, map/list, existing usage heatmap, selection, refresh, fullscreen, vessel/block/space creation. Bottom controls for zoom and reset. | Controls are named, keyboard usable and wrap or collapse on narrow screens. |
| 5 | Hover or focus shows **Resumo da embarcação** with identification, stage, fuel and alerts. Click/Enter/tap opens a full, dismissible widget with vessel and owner identity, specifications, photo, movement times, alerts, activity, care, inspections and authorized shortcuts. | The preview never intercepts a click. Escape closes the widget and restores focus. Respect reduced motion. |
| 6 | Show stored, requested, preparing, ready, navigating, ascending and returned states; distinguish outstanding care and maintenance from movement. | A boat at sea retains its assigned place. Restricted occupancy is not a vacancy. |
| 7 | Small named icons for fuel, engine turn, expired documents, outstanding work and permitted finance indicators. | No inference from missing readings. Never encode a warning solely by color. |
| 8 | Accent-insensitive lookup across floors by name, registration, owner, space, manufacturer, model and type. | Search selects the correct level and brings the match into view; clearing restores context. |
| 9 | Context actions for valid cycle transitions, fuel, engine rotation, care, work, maintenance, owner, edit, issues and reassignment. | Confirm physical actions, recheck access and version; never assume that creating a task completes it. |
| 10 | Lightweight three-dimensional jet ski and boat models, smooth bounded zoom and pan, correct color, manufacturer logo. | Geometry scales with viewport; no external model downloads or per-space WebGL contexts. Map remains usable via list, touch and keyboard. |
| 11 | Daily departure/return schedule sorted by local time, including late returns and completed trips. | Selecting an event locates the vessel. Use America/Fortaleza (UTC−3); distinguish planned and actual times. |
| 12 | Nautical care checklist: washing, polishing, battery, cover, hull, post-trip rinse and engine rotation. | Track employee, scheduling, status and completion history. Engine operation requires explicit evidence through the nautical workflow. |
| 13 | Configure type, length, beam, height, weight, trailer and covered status. Recommend matching vacancies and explain incompatibility. | Deny mismatches and unknown required dimensions on the server; allow a qualified operator to correct missing data. |
| 14 | Clickable occupancy indicators for total, available, occupied, occupancy %, navigation, departures, maintenance and issues. | Count actual slots once, independent of zoom. Never count masked boats as free. |
| 15 | Synchronize authorized changes between staff without resetting level, zoom or selection. | Invalidation signals contain no vessel or customer data. Refetch through authenticated reads; back off when hidden/offline. |
| 16 | Multi-select for scheduling care, inspection, maintenance or work; assign eligible staff and export an authorized checklist. | Preview count, validate every item, prevent duplicates on retries and report failure explicitly. |
| 17 | Dated photographic inspections for intake, pre-departure, return, maintenance, washing and damage. | Save photo with vessel, category, observation, author and timestamp. Do not replace the vessel cover. Only authorized viewers can fetch bytes. |
| 18 | Ask Mary about idle vessels, fuel, today's engine turns or compatible spaces for a length. | Highlight matches across levels using scoped data. Show the rule and count, distinguish unknowns, require explicit operator actions for writes. |

## Source of truth and safety

- Start with `nautical_garage_read` and the authorized nautical record. The slot association, not free text on the title, is authoritative. Keep the existing board, document and photo workflows. Do not stream binary documents with map data.
- Use `technical_profile.hull_color` confirmed from the uploaded title, preserving the original text. Map recognized Portuguese color names to a safe palette; use neutral white/grey for unknown values. Never infer paint from brand. Match manufacturer aliases to local brand assets, with a text fallback for unknown makes. Do not transmit customer details to a logo service.
- **A and B accept only positively identified jet skis (motos aquáticas).** This applies to every write path including vessel forms. Flag incompatible legacy occupants as requiring relocation; do not move, delete, hide or reclassify them. A place away from its vessel is still assigned. Validate in the database under lock, not only in the browser. Display exact rejection reasons. Reassignment is explicit, not a simulated physical launch.
- Use access-scoped RPCs with RLS on private tables, authenticated invoker wrappers, explicit grants, audit and retry-safe request IDs. Reject stale operations. Never use a service key in the browser, publish private tables or send real messages. A read error must not render as free capacity.
- Distinguish a maintenance **request** from a scheduled ERP maintenance order with resource allocation. Never link a company asset by matching names. No customer billing, booking, availability or staff rights are implied by the visualization.

## Acceptance walkthrough

1. With authorized test data open A+B, check occupied, restricted, incompatible and empty spaces. Switch to a mixed level, zoom in/out, reset and compare list and map. Test keyboard, touch and reduced motion.
2. Search by an accented name without accents. Check hover, widget, official color, brand, history, alerts, schedule, photo access and return to the same map position.
3. Try a boat in A, a jet in B, a dimension over the configured limit, a missing measurement, an occupied destination and two operators competing for one space. Confirm no accidental displacement or partial move.
4. Select several permitted vessels. Schedule washing, assign staff, complete one item, add an inspection with an image and verify history from another authorized session. Repeat the same request key; expect one effect.
5. Check Mary queries with and without matches. Confirm no external sends, no unauthorized finance detail, and no reveal of restricted owners. Repeat as a departmental operator and an administrator.

## Rollout boundary

Apply versioned migrations in order in an isolated project before deploying the UI. Check legacy placements and document colors with the customer; agree on destinations rather than automatically relocating stored property. Keep the previous web release available. If necessary revert the UI first, preserve all operational records and retain database safeguards. Production migration, data corrections and release require separate approval.
