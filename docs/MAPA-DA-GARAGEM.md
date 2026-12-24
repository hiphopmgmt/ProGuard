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
| 11 | Daily departure/return schedule sorted by local time, including late returns and completed trips. Each card shows the time, responsible person and trip details, and Fechar collapses the card. | Selecting an event locates the vessel. Use America/Fortaleza (UTC−3); distinguish planned and actual times. |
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

## Implementation and operator guide

### Finding a vessel

The entry point is **Garagem Náutica** → `/erp/garagem`. The toolbar keeps the paired A+B floor together. Level names and slip counts come from the existing garage, including empty floors. A paired floor uses two jet columns on each side of the aisle when that side has at least two jet-sized spaces, including on a phone. A boat on that side keeps a single deeper column. On a long jet floor each craft is a cached picture of the full mesh, one per color. Dragging moves those pictures without rebuilding the model. Larger occupied legacy spaces stay visible at their original codes with a compatibility warning. The floor is a navigational diagram, not measured architecture. No addresses or destinations are assigned automatically.

Use the level dropdown or type a name, registration, model, type, manufacturer, owner or code. Matching is case- and accent-insensitive. Click a result group to move to a different floor. Filters and Mary responses highlight matching spaces without hiding neighboring ones. **Calor de uso** compares recorded departures with the busiest visible slip. A low-use color is not a fuel reading, nor does it indicate that the property is free to move. The list shows names, alerts and movement status without requiring a pointing device.

`models.mjs` builds the jet ski, generic boat, catamaran and generic covered craft from local meshes. It projects visible faces through a perspective camera; SVG renders the projected surfaces and separate interactive targets. Zoom (60–200%, wheel, +/− or buttons) and panning transform the existing geometry. Reset restores the centered 100% view. Arrow keys move between spaces, Enter or Space opens a record, and Escape closes it. Reduced-motion settings disable transitions. These are lightweight representative models, not exact replicas of each manufacturer's design. The jet ski uses a current personal-watercraft profile: a square swim platform, a deep lower hull, a horizontal side band, a long seat, a raised hood and low handlebars. From the vessel drawer, the signed-in browser can recolor the hull, side band, seat and hood. That choice stays in local storage and does not change `technical_profile.hull_color`. Reset restores the title colors. An unknown title stays neutral until a color is chosen.

For a **Lancha**, open the vessel drawer and choose **Cor única** or **Duas cores** under **Pintura lateral**. Check both angles and select **Aplicar no mapa**. **Restaurar cadastro** clears the override for that vessel in this browser. The registered hull color remains unchanged. The map reuses one local WebP with separate masks for the upper and lower hull. The two larger views load on demand. The windshield is continuous clear glass and the bow is free of cushions. See `tools/garage/README.md` to regenerate the views.

The registration reader looks for a labeled hull color, including bilingual Marinha document fields. Review **Cor do casco** in the draft before saving. Missing, unreadable or unsupported paint is neutral; the original recorded text remains available in the drawer. A title is not reprocessed automatically on map load. The 14 local manufacturer marks and sources are listed in [the attribution file](../apps/web/public/garage-brands/ATTRIBUTIONS.md). Unknown makes use the recorded name. At narrow widths the full logo remains available in the summary, record and list.

### Working from the drawer

- **Ficha** loads the vessel cover, owner, fuel, movement times, capacity, destination, populated technical fields, file links and up to 30 recent operations. File and photo bytes are loaded on demand. Navigation advances through `requested → preparing → ready → navigating → ascent → returned`. Recording a physical event requires evidence and confirmation. Requesting work does not assert that it happened.
- **Vaga** lists allowed destinations and explains blocked ones. Confirm a move, remove the assignment, or select an unassigned vessel from a free space. Movement between spaces does not change navigation status. A manager with nautical access or administrator, with MFA, can set limits. Length, beam and height are in meters, displacement in kilograms. Coverage describes a space. A required trailer accepts `own` or `proguard`; a forbidden trailer requires `none`. An empty limit is unrestricted. Missing required measurements or unconfirmed type in A/B block placement.
- **Zeladoria** schedules washing, polishing, battery checks, covering, hull checks, rinsing, engine turns, inspections, maintenance requests, service orders and fueling. Select a date and optional due date, eligible employee and note. Open items can be assigned, started, completed or cancelled. Completing an engine turn writes evidence through the existing nautical workflow. A service order uses the departmental order service; fueling creates a task and does not invent liters or a tank level. A maintenance request does not reserve personnel, a company asset or a workshop.
- **Selecionar → Abrir seleção** uses vessel IDs, not the names or occupants of the original spaces. Select up to 20 authorized vessels. The checklist downloads as plain text. Retrying the same confirmation is idempotent. Use **Nova confirmação** only for a deliberate new request. The panel reads up to 200 open jobs and 30 recent closed jobs; the checklist is a separate authorized read.
- **Zeladoria → Inspeção** records a photo for one vessel at a time. Choose intake, pre-departure, return, maintenance, washing or damage and add an observation. Stored images are JPEG/PNG up to 350,000 bytes. The latest 40 photo records for the selection are listed with author and time; click a photo to open the full image. Inspection images never overwrite the cover.
- **Perguntar à Mary** is a scoped, deterministic read. Try `Jet skis parados há 30 dias`, `Como está o combustível?`, `Giro motor hoje` or `Vagas livres para lancha de 28 pés`. Length results are a shortlist based on recorded limits, not physical clearance. Use the highlighted vessel's drawer to confirm actions. No message is sent and no external model call is needed for these queries.

### Data flow and validation

Apply `20261216000000_garage_compatibility.sql`, `20261216001000_garage_care.sql` and `20261216002000_garage_map.sql` after the existing nautical migrations. `garage_snapshot()` returns the authorized floor layout, scoped vessels, daily cycle events and care counts. `garage_detail()` checks access again. `garage_move()` locks the vessel and spaces, checks the version and records the move. The original assignment RPC and a vessel-profile trigger enforce the same rules for edits outside the map. No migration seeds demonstration records.

The realtime publication exposes only `garage_revision`, a singleton invalidation token. The browser debounces notifications, refreshes on reconnect, checks every 15 seconds when disconnected and refreshes time-sensitive counters every minute when connected. Hidden/offline tabs defer refreshes. Realtime requires a configured Supabase browser client, publication and logical replication. Verify propagation with two signed-in staff sessions in staging; a local trigger test is not proof of WebSocket delivery.

From the repository root, after installing workspace dependencies:

```sh
node --test tests/*.test.mjs packages/booking/*.test.mjs apps/web/tests/*.test.mjs
pnpm --filter @proguard/web typecheck
pnpm --filter @proguard/api build
MARY_OPENAI_BUILD_PROBE=false pnpm --filter @proguard/web build
psql "$ISOLATED_TEST_DATABASE_URL" -v ON_ERROR_STOP=1 -f tests/garage-operations.sql
```

The last command requires a disposable database with the full migration history and a test role able to create temporary auth fixtures and switch to `authenticated`. It rolls back. It tests role isolation, collisions and stale versions, profile edits, all-or-nothing batch writes, duplicate submissions, staff assignment, photo isolation, order transitions, fuel requests and engine evidence. For the race test, use two separate connections and two jet skis with current versions. Hold an uncommitted move in the first connection while requesting the same free destination in the second. After the first commits, the second must report occupied (`23505`) and retain its original berth.

### Vessel relocation by touch or mouse (requirements 5, 6 and 9)

On a mapped floor, drag from an occupied, accessible space to a compatible vacancy. Movement under 8 CSS pixels preserves tap and click. Drag the aisle to pan, or hold a vessel near the edge to pan during relocation. Escape, touch cancellation and release outside a space discard the move. Selection mode and the aggregate jet inventory do not initiate transfers. The placement form remains available for cross-floor moves.

The map uses the existing saveSpace action and garage_move transaction with the original vessel version and a fresh request key. Occupancy changes only after a server refresh. Reverting the UI commit removes the gesture without a schema change.

Run `node tests/garage-drag.cjs` with esbuild, playwright and pg available to Node, Chromium installed (or set CHROMIUM_PATH), MARY_DISPOSABLE_PG_SOCKET pointing to a disposable local socket and PGDATABASE naming a migrated test database. The test renders GarageMap with synthetic data, bridges the action directly to garage_move, and reads garage_snapshot after reload. It checks cancellation, occupied and incompatible drops, single-write relocation and tap/click in both input modes. Each database transaction rolls back.

## Storage lockers

Open **Garagem Náutica → Níveis → Box de Armazenamento**. The CSS 3D view shows five numbered grey metal doors. A red tile and closed lock indicate an active rental. Hover or focus for a summary, then click, tap or press Enter to open the drawer. Legacy BOX berths, if present, retain a separate level and are never converted into rentals.

An authorized garage manager or administrator selects a CRM customer and saves the period and notes. Occupancy starts on save, even for a future start date. An expired term remains occupied until staff confirms return. The drawer shows the latest ten closed rentals. Refresh the map for changes made elsewhere. Changes require the displayed inventory revision, and the database permits only one open rental per locker.

The amount is the total BRL fee for the term. Only users with both garage CRM and finance rights may edit the fee, see settlement data or explicitly create a receivable draft. Its due date is the end date. Independent review and payment verification remain in Finance. Closing a rental preserves the ledger. No automatic payment or recurring charge is initiated.

Apply migration 20261224010000_storage_lockers.sql before releasing the web build. Roll back the UI independently, retaining rental records. Test with tests/integration/storage-lockers.sql via tests/mary-erp-integration.test.mjs. The fixture checks five units, date validation, stale edits, restricted access, approval, verified partial payment and return.
