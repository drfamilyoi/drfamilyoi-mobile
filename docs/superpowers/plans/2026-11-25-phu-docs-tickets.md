# Phú's report tickets (R3, R4, R5) + closing DFOI-439 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans (inline; this is document work with checkpoints for Khoa, not a code pipeline). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Close Phú's open document tickets. R3 SRS: DFOI-102–106. R4 SDD: DFOI-176, 177, 178 and its subtasks 180/181. R5 test cases: DFOI-436. Also close DFOI-439 (family deputy), whose code and migration are already live. Afterwards the reports describe the system as it is on 25/11/2026, including the medicine-sales module and Sentry.

**Architecture:** The agent can **read** the three Google files through the Drive/Sheets connectors, but **cannot edit** them: `canEdit: false` for Khoa's account, and the owner is `kironinja2015@gmail.com`. So every step produces a paste-ready file under `docs/reports/2026-11-25/` in the mobile repo, and Khoa (or the owner) pastes it into the Google file and accepts the pending suggestions. Facts come from the live DB (read-only SQL), the code on `mobile/dev`, and the Jira ACs. Nothing comes from memory.

**Tech Stack:** Supabase MCP `execute_sql` (read-only queries only), Google Drive `read_file_content` / Sheets `get_values`, draw.io / Mermaid CLI (`npx -y @mermaid-js/mermaid-cli@11.4.2`) for diagrams, Jira MCP for status changes.

**Files:**

| Report | Google file | Tickets |
|---|---|---|
| R3 SRS | `1uwrummp6LuTRT9ETcO-sDVNbifRkqeh_8KzBFA4ms7Y` (Doc) | DFOI-102 Screens Flow, 103 Screen Descriptions, 104 Screen Authorization, 105 Non-Screen Functions, 106 ERD |
| R4 SDD | `1tK7YNb5nr0GutlWCgcSY6Ts8yqdh7ht3iUJJVzZwiUQ` (Doc) | DFOI-176 System Design, 177 Database Design, 178 Detailed Design (+180, 181) |
| R5 Test Report | `1IGptdxPxcwD4sQFpOHqobug4ldwpWROI8lD6NVQ5kUU` (Sheet) | DFOI-436 |
| ERD source | Drive `DFOI_ERD_2.drawio` `1t_wlcLECelvpr6chlCaUMk_dxJl8ffrc` (Thịnh, 17/11) | 106, 177 |

**Rules:** never run a write query on live (only `select`). Never paste personal data (test account emails or phones) into the reports. Ask Khoa before moving any Jira ticket to Done.

---

### Task 1: Close DFOI-439 (family deputy)

Live check on 25/11: `family_relationships.is_deputy` and `set_family_deputy` exist. Mobile PR #205 and BE PR #99 are merged.

- [ ] **Step 1:** In `CLAUDE.md`, row `| 130 |` that starts with `**Chưa chạy — chờ Fu duyệt.**` (the `130_family_deputy` row), replace that opening with `**Đã chạy** (kiểm 25/11/2026: \`is_deputy\` + \`set_family_deputy\` có trên live).`
- [ ] **Step 2:** Commit on the plan's docs branch: `git commit -am "docs: 130_family_deputy is live"`.
- [ ] **Step 3:** The R3/R4 deputy updates the ticket lists ("Docs: R3 use case and R4 class/sequence updates") are part of Task 3 (R3 use case + screen authorization rows) and Task 5 (R4 §3.2 class diagram gets `is_deputy`). Do them there.
- [ ] **Step 4:** After Tasks 3 and 5 are pasted, ask Khoa: "Move DFOI-439 to Done?" On yes: comment "Live since migration 130; PRs mobile #205, BE #99; R3/R4 updated <date>" and transition it.

---

### Task 2: Collect the facts once

- [ ] **Step 1: Live tables, columns, FKs.** Run read-only through Supabase MCP `execute_sql` (project `jneuoddkouwtrlaepgpc`):

```sql
select c.table_name, c.ordinal_position, c.column_name, c.data_type, c.is_nullable, c.column_default
  from information_schema.columns c join information_schema.tables t
    on t.table_schema = c.table_schema and t.table_name = c.table_name and t.table_type = 'BASE TABLE'
 where c.table_schema = 'public' order by c.table_name, c.ordinal_position;
```

```sql
select tc.table_name, kcu.column_name, ccu.table_name as ref_table, ccu.column_name as ref_column
  from information_schema.table_constraints tc
  join information_schema.key_column_usage kcu on kcu.constraint_name = tc.constraint_name and kcu.table_schema = tc.table_schema
  join information_schema.constraint_column_usage ccu on ccu.constraint_name = tc.constraint_name
 where tc.table_schema = 'public' and tc.constraint_type = 'FOREIGN KEY' order by 1, 2;
```

Save both results as JSON in `docs/reports/2026-11-25/live-columns.json` and `live-fks.json`. Expected: 72 public base tables (25/11; R4 has 66).

- [ ] **Step 2: Read the current reports.** Google Drive `read_file_content` on the R3 and R4 docs, Sheets `get_values` on the R5 sheet (each tab). Save the plain text to `docs/reports/2026-11-25/r3.txt`, `r4.txt`, `r5-<tab>.csv`. Keep these local: the folder is in `.gitignore` (add `docs/reports/*/r*.txt` and `docs/reports/*/r5-*.csv` to `.gitignore` in this step). The reports contain teammates' names, and the repo is shared.
- [ ] **Step 3: The 6 new tables.** Diff the table names in `live-columns.json` against the "Table Descriptions" list in `r4.txt`. Write the missing names into `docs/reports/2026-11-25/new-tables.txt`. Expected to include `orders`, `order_items`, `order_pharmacy_history`, `order_payouts` (136) and Huy's pharmacy table from `131_pharmacist_pharmacies.sql`. Confirm each against its migration file.
- [ ] **Step 4: New screens since R3 was last updated.** From `lib/prototype/app.dart` and `lib/pharmacist/app.dart` on `mobile/dev`, list the route keys missing from `r3.txt`. Expected at least S63, S64, S65, S66 and p59 (p60 is a pushed screen; list it as p60 anyway, it has a number). Add any from Huy's DFOI-441/442 (p50 pharmacy step) the diff shows. Save to `new-screens.txt` with: route, class, use case / ticket, actor.

---

### Task 3: R3 SRS (DFOI-102–106)

Produce `docs/reports/2026-11-25/r3-updates.md`, one section per ticket, each in the exact table format the doc already uses (copy the column headers from `r3.txt`):

- [ ] **Step 1, DFOI-102 Screens Flow:** one Mermaid flowchart per role touched (User, Pharmacist) for the medicine-sales flow:
  - User: S66 → S63 → S64 → S65 → S66 (detail) → chat (`patient.consultationChat`) → S42.
  - Pharmacist: p11 → p59 → p59 detail → p19 / p60.

  Render to PNG with `npx -y @mermaid-js/mermaid-cli@11.4.2 -i flow-user.mmd -o flow-user.png -b white` (same for `flow-pharmacist.mmd`). Keep the `.mmd` sources next to the PNGs.
- [ ] **Step 2, DFOI-103 Screen Descriptions:** one row per screen in `new-screens.txt`, in R3's description format (purpose, fields, actions, rules). Take the rules from the Jira ACs of DFOI-456/457/459/460/464 and from `migrations/136_orders.sql` + `138_order_pushes_and_substitutes.sql`: no price in the catalogue, 1–30 lines, cancel only before payment, reason required to cancel or refuse, substitute must be answered before pricing. Add the S52 deputy toggle and the S11 deputy badge (DFOI-439).
- [ ] **Step 3, DFOI-104 Screen Authorization:** add a matrix row per new screen × role (Guest / Family Host / Member / Deputy / Pharmacist / Admin). S63–S66: Host, Member, Deputy. Buying for a member: Host only (`order_create` checks `family_relationships.caregiver_id`). p59/p60: approved pharmacist. Add a Deputy column if the matrix has none, filled from migration 130's rules: view/edit other members' meds, invite, revoke invites; no disband, remove, plan switches.
- [ ] **Step 4, DFOI-105 Non-Screen Functions:** add rows for every cron job not yet in R3. Take the list from `select jobname, schedule from cron.job` (read-only; 14 jobs on 25/11, among them `orders-routing`, `application-prechecks`, `dose-taken`, `plan-calls`, `payouts-run`). Each row: trigger (pg_cron schedule), BE endpoint, what it does (one line from the CLAUDE.md BE table). Also add Sentry error reporting as a non-screen function (DFOI-447).
- [ ] **Step 5, DFOI-106 ERD (R3 is Chen notation):** add the order entities and relationships only (User 1–n Order, Order 1–n OrderItem, Order n–n Pharmacist through OrderPharmacyHistory, Order 1–1 OrderPayout, Order 1–1 ConsultationSession for the chat). Draw them as a separate "Medicine Sales" Chen diagram in draw.io (`r3-erd-orders.drawio` + `.png`). Don't redraw the 66-table diagram.
- [ ] **Step 6: Hand off.** Send Khoa `r3-updates.md` + PNGs (SendUserFile). Ask him to paste them as suggestions into R3, or to ask the owner to give his account edit rights so the next round can be done through the connector. Comment on each of DFOI-102–106: "Updates for <sections> prepared 25/11 (medicine sales, deputy, crons, Sentry); pasted <date>."

---

### Task 4: R4 §1 System Design (DFOI-176) + §2 Database Design (DFOI-177)

- [ ] **Step 1, DFOI-176:** produce `r4-system-design.md`:
  - Architecture: add **Sentry** (observability, three projects) and **Render Key Value / Redis** (`drfamilyoi-cache`, see memory `redis-cache` / BE `docs/redis.md`) to the data-store and infra list.
  - Package diagrams, Flutter: add `lib/features/orders`, `lib/screens/orders`, `lib/pharmacist/screens/orders.dart`, `lib/core/observability`. Spring Boot: add `OrderController`, `OrderService`, `OrderCheckoutService`, `config/SentryConfig`.

  Draw the two package diagrams as Mermaid `classDiagram` namespaces → PNG.
- [ ] **Step 2, DFOI-177 Table Descriptions:** for every table in `new-tables.txt`, write a row block in R4's format (table, column, type, null, default, FK, description), generated from `live-columns.json` / `live-fks.json`. Take the descriptions from the migration comments. Note on `order_items`: the `substitute_*` columns are from 138; include them only if 138 has run on live by then (re-run the column query).
- [ ] **Step 3, DFOI-177 ERD:** download `DFOI_ERD_2.drawio` (Drive file `1t_wlcLECelvpr6chlCaUMk_dxJl8ffrc`, `download_file_content`) to `docs/reports/2026-11-25/`. Open it in draw.io desktop (or app.diagrams.net → Device). Add the 6 new tables and their FKs from `live-fks.json`, export `DFOI_ERD_3.drawio` + `.png`. Phú's open item says "replace the ERD image in §2 (the doc still shows the 01/11 version with 51 tables)", and this PNG is that replacement.
- [ ] **Step 4: Hand off** to Khoa as in Task 3 Step 6. Phú's 16/11 comment also lists "accept the pending suggestions (rows 54–66)": remind Khoa that accepting needs edit rights in the doc.

---

### Task 5: R4 §3 Detailed Design (DFOI-178, subtasks 180/181)

Phú's 16/11 status: every function has its diagram **except** three placeholders: **3.3.1 Class Diagram**, **3.4.10 AI Chat Question Quota**, **3.5.10 Quick-Match Call with Plan Calls**. The PNGs are in Phú's project files `r4-design/png/update-2026-11-15/`, which are not in Drive.

- [ ] **Step 1:** Ask Khoa to get `r4-design/png/update-2026-11-15/` from Phú (Zalo/Drive). If they arrive, skip to Step 3.
- [ ] **Step 2 (only if Phú can't send them by 26/11):** redraw from code as Mermaid, rendered to PNG:
  - 3.3.1 class diagram: `MedicationPlan`, `MedicationSchedule`, `MedicationLog`, `HealthProfile` (meal times), `MedicationCheck`. Fields from the live columns of `medication_plans`, `medication_schedules`, `medication_logs`; methods from `lib/features/rx/medication_tasks.dart` and the `/ai/medication-check` client.
  - 3.4.10 sequence: S28 → `POST /ai/chat` → `ai_quota_reserve` (102/110) → Gemini → `ai_quota_return` on failure → 429 `AI_QUOTA_EXHAUSTED` path; S28 reads `my_ai_quota`.
  - 3.5.10 sequence: S31 "Gọi dược sĩ ngay" → `POST /api/v1/consultations/plan-calls` → `plan_call_create` → push `PLAN_CALL_REQUEST` → p15 accept → `plan_call_accept` + `quota_reserve` (129: deducted on match) → `PLAN_CALL_ACCEPTED` → chat → call → `/jobs/plan-calls` auto-end (115: 5 min idle).

  Take every step from the CLAUDE.md rows of those migrations, not from memory.
- [ ] **Step 3, new module §3.x Medicine Sales** (the module was added after R4 was written): one class diagram (`Order`, `OrderItem`, `OrderSubstitute`, `OrderPharmacyHistory`, `OrderPayout`, `OrderService`, `OrderController`, `OrderApi`, `Cart`). Then sequences: (a) create + route + timeout forward, (b) accept → price → pay → `confirm_order_payment` → payout, (c) substitute propose/answer, (d) received → auto-add to `medication_plans`. Mermaid → PNG, plus a class-specification table per class (R4 format).
- [ ] **Step 4, §3.2 deputy:** add `is_deputy` and `set_family_deputy` to the family class diagram and specification (DFOI-439 "R4 class/sequence updates").
- [ ] **Step 5: Hand off** as before. After Khoa confirms it's pasted, move subtasks **DFOI-180** and **DFOI-181** to **In Review**. Phú's comment says their diagrams are already in the doc, so they're stale To Do/In Progress. Leave 179/182 (Huy) and the unassigned 183–186 alone, but mention them in a DFOI-178 comment.

---

### Task 6: R5 test cases (DFOI-436)

- [ ] **Step 1:** From `r5-*.csv`, copy the exact column order of one feature sheet (ID, description, procedure, expected, level, round results, tester, date, bug).
- [ ] **Step 2:** Write `docs/reports/2026-11-25/r5-medicine-sales.csv`: at least one case per AC of DFOI-455, 456, 457, 458, 459, 460, 463 and 464 (AC tables are in Jira; fetch with `getJiraIssue` view `evidence`). Level IT for server rules (each has a PGlite check in `scripts/payments/test136.mjs` / `test138.mjs`; cite the check name), ST for app flows, AT for the end-to-end purchase. Results stay empty: they come from the regression round.
- [ ] **Step 3:** Write `r5-family-deputy.csv` (DFOI-439: host promotes/demotes, deputy views/edits/invites, deputy cannot disband/remove/switch plans; source `scripts/family/test130/run.sh`) and `r5-observability.csv` (DFOI-447 AC1–AC6).
- [ ] **Step 4:** Coverage check (ticket scope): compare the feature sheets with R3's use case list in `r3.txt`. List features with no sheet in `r5-coverage-gaps.md`. The ticket names pharmacist work management / payouts, feedback & ratings and account deletion. Draft cases for each gap in the same CSV format.
- [ ] **Step 5: Hand off.** Khoa imports each CSV as a new tab (File → Import → Insert new sheet) and adds the new IDs to the "Test Cases" index tab. Comment on DFOI-436 with the files and the gap list. The ticket's DoD ("no case left without a result for the final round", failed cases linked to bugs) is filled by the regression round (Thịnh, DFOI-386…397). Say so in the comment and leave the ticket In Progress until then.

---

### Task 7: Wrap up

- [ ] **Step 1:** `git add docs/reports/2026-11-25 .gitignore CLAUDE.md && git commit -m "docs(reports): R3/R4/R5 updates for medicine sales, deputy, crons, Sentry"` (only the paste-ready files, diagram sources and PNGs; the private `r*.txt`/`r5-*.csv` reads are ignored).
- [ ] **Step 2:** Ask Khoa before pushing.
