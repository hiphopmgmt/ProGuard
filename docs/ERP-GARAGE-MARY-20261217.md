# ERP garage and Mary review

| Request | Implementation | Verification |
| --- | --- | --- |
| Mary in ERP | Role-filtered module reads, exact-name aliases, field guide built from the server registry in both Mary chats. The user reviews the prepared command before submitting. | mary-navigation and mary-erp tests, mocked reads. Presence of a database function does not verify its effects. |
| Mobile fleet | Fit the full height, reduce canvas usage, retain an SVG fallback and add a separate all-jets view. This view only includes visible jets with assigned bays. | garage-scene test at 320, 375, 390 and 430 px, isolated Chromium rendering. |
| Launch | Procedural sport hull, fitted upholstery and windshield replace the runtime GLB triangle list. | garage-scene tests and Chromium visual check. |
| Financial detail | Both vessel panels share a statement. Only linked accounts within finance and vessel permissions are read. Payments use verified cash movements. | Development migration, anonymous denial and isolated Postgres fixture with partial payments and two departments. |
| Interaction | Shared mobile motion, native garage and vessel exit transitions, reduced motion, summary actions, agenda, notifications, CRM and vessel card styling, free bay prefill. | Build and targeted rendering. Full authenticated device walkthrough pending. |
| Type | Geist and nineteen self-hosted Latin variable fonts from Fontsource, accompanying licenses in public/type. Local preference defaults to sidebar only. | Chromium selector and computed sidebar font. |
| Autonomy | Activity first, separate expandable setup for administrator and staff, shortcuts to approvals and tasks. | Web build. |

No new permissions, customer messages or production release. Reverting the UI leaves an unused read function. To remove it after reverting clients, drop public.vessel_statement(uuid) before proguard_private.vessel_statement(uuid). No business records are created by this migration.
