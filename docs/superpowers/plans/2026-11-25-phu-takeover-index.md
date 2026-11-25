# Taking over Phú's tickets (25/11/2026): index

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement each plan below task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Close every open ticket Phú (phú lương Minh) had, including the order stories reassigned to Khoa on 24/11, in Sprint 8 (ends 28/11, tickets due 24–26/11).

**What's open (Jira, 25/11):**

| Ticket | What | State | Plan |
|---|---|---|---|
| DFOI-456 | Catalogue, cart, "Gửi cho dược sĩ" (S63–S65) | To Do (server ready) | [Orders app](2026-11-25-dfoi-456-457-460-464-orders-app.md) Task 4 |
| DFOI-457 | Pharmacist order inbox p59, accept/price p60/cancel | To Do (server ready) | Orders app Task 5 |
| DFOI-460 | Order pushes, channel `orders`, inbox | To Do (BE sends) | Orders app Tasks 1, 2, 6 |
| DFOI-464 | Substitutions A1–A6 | To Do | Orders app Tasks 1, 2, 7 |
| DFOI-455 | Order data model | To Do, **built** in 136 | Orders app Task 8 (move to In Review) |
| DFOI-447 (+448–452) | Sentry | In Review, nothing built | [Sentry](2026-11-25-dfoi-447-sentry.md) |
| DFOI-439 | Family deputy | In Review, **live** (130 ran) | [Docs](2026-11-25-phu-docs-tickets.md) Task 1 |
| DFOI-102–106 | R3 §3.1 screens, authorization, non-screen, ERD | In Progress | Docs Task 3 |
| DFOI-176, 177 | R4 §1 System Design, §2 Database Design | In Progress | Docs Task 4 |
| DFOI-178, 180, 181 | R4 §3 Detailed Design | In Progress | Docs Task 5 |
| DFOI-436 | R5 IT/ST/AT test cases | In Progress | Docs Task 6 |

Out of scope: DFOI-461/462 (Dat), and Huy's report sections (179, 182).

**Order and why:**
1. **Orders app first.** It is due 26/11 and blocks the demo flow. Inside it: Task 1 (migration 138) and Task 2 (BE) before the app tasks. 4, 5 and 6 are independent of each other. 7 needs 3 and 6.
2. **Sentry** second. Its three repos are independent and can run in parallel with the docs. Task 1 (Sentry account, DSNs) needs Khoa in a browser, so ask early.
3. **Docs** last. They describe the finished orders module and Sentry. Every docs step ends with Khoa pasting, because the connector has no edit rights on R3/R4/R5.

**Migration numbers:** 138 (`138_order_pushes_and_substitutes.sql`) only. Re-check `git ls-tree --name-only mobile/dev migrations/` before creating it.

**Repos and branches**

| Repo | Local path | Branch (from) |
|---|---|---|
| Mobile + migrations | `D:\Claudecode-android\drfamilyoi-merge-pharmacist` | `feat/orders-app`, `feat/sentry` (from `mobile/dev`) |
| Spring Boot BE | `D:\Claudecode-android\drfamilyoi-backend-java` | `feat/order-substitutes`, `feat/sentry` (from `origin/dev`) |
| Admin web | `D:\Claudecode-android\drfamilyoi-frontend` | `feat/sentry` (from `origin/dev`) |

**Rules for every commit / PR** (memory + CLAUDE.md):
- Commit messages in English, author KhoaDVA, **no `Co-Authored-By` trailer**.
- Work in these checkouts. No new worktrees.
- **Ask Khoa before every `git push`**, every time.
- **Never run a migration on live.** Khoa runs it and saves it as a team saved query named like the file. Supabase MCP is for `select` only.
- `PhosphorIcon(...)` for duotone icons. The client never sends an amount it computed, never writes `users.role`, never uploads outside `<bucket>/<uid>/`.

**Deploy order once merged** (Khoa): 138 → BE (Render ~2.5 min, check once at 3 min) → APK. Sentry: Render env vars first (harmless before the code), then merge BE/web, then build the APK with `SENTRY_DSN` in `env.json`.

**Things only Khoa can do** (collect them in one message at the start):
1. Create the Sentry org/projects and put the DSNs in Render + `env.json` (Sentry Task 1).
2. Run migration 138 on live.
3. Get Phú's `r4-design/png/update-2026-11-15/` PNGs, and edit rights on R3/R4/R5 (or paste the prepared files).
4. Approve moving DFOI-452 to Won't do and DFOI-439 to Done.
