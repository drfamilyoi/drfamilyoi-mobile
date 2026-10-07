# Backend boundary

Decided 2026-09-09. Settles what the Flutter client reads straight from
Postgres and what has to go through the Render service.

## The rule

The Supabase publishable key ships in the APK. That is fine and intended — it
is an identifier, not a credential. **RLS is the security boundary**, so the
client talks directly to PostgREST for everything the signed-in user owns.

The Render service exists for the things a client physically cannot hold:
a real provider secret, a public webhook URL, or a job that runs when the app
is closed. It is a BFF *beside* Supabase Auth, not in front of it.

Two hard rules for the server:

1. For anything acting on behalf of a user, forward that user's JWT to
   PostgREST. RLS stays the enforcement layer.
2. `service_role` is only for endpoints that act as the system: payment
   webhooks, the RAG index, scheduled reminders. Never as a convenience.

## Split

| Table | Client-direct | Server-only | Note |
|---|---|---|---|
| `users` | select own+related, update own | role, ratings, deleted_at | 001/002; column grants in 004 |
| `health_profiles` | select/insert/update own | — | done in 001 |
| `chat_messages` | select/insert in own session | — | done in 002 |
| `family_relationships` | all four, patient-controlled | — | 005 (draft) |
| `consultation_sessions` | select/insert/update as participant | — | 005 (draft) |
| `prescriptions` | select/insert/update for accessible patient | OCR pipeline writes | 005 (draft) |
| `medication_plans` | select/insert/update/delete | — | 005 (draft) |
| `medication_schedules` | same, via plan | reminder cron reads | 005 (draft) |
| `medication_logs` | same, via schedule | — | 005 (draft) |
| `reports` | insert + select own | admin triage | 005 (draft) |
| `clinical_monographs` | select all | ingest | 025 |
| `commercial_drugs` | select all | ingest | 025 |
| `daily_tips` | select where `is_active` | authoring | 005 (draft) |
| `payments` | **select own only** | all writes | 005 (draft); webhook writes |
| `wallets` | **select own only** | all writes | 005 (draft); never client-written |
| `withdraw_requests` | **select own only** | insert + status | 005 (draft); server checks amount |
| `medicine_knowledge_vectors` | **none** | everything | RAG corpus, `service_role` |

## Storage

Same rule, same boundary. All three buckets key on the owning user's uuid as
the first path segment — `avatars/<uid>/...`, `certificates/<uid>/...`,
`prescriptions/<patient_uid>/...` — and 004 writes policies against that. The
client must upload to that path or the insert is rejected.

`avatars` is readable by any signed-in user (you need to see who you are
talking to). `certificates` is private to its owner; admin review is
server-side. `prescriptions` follows the caregiver rules.

## Server endpoints this implies

- `POST /ai/chat` — LLM key; looks drugs up through `find_drugs` (025) with the
  user's JWT. Vectors over `medicine_knowledge_vectors` come later, if ever
- `POST /payments/webhook` — gateway signature, writes `payments` + `wallets`
- `POST /withdrawals` — validates against balance, writes `withdraw_requests`
- FCM sends, and the cron that turns `medication_schedules` into reminders

## Caregiver access

`family_relationships` is the access-granting table, so its own write rules
decide everything downstream. The **patient** creates the link; a caregiver
cannot add themselves to someone. `can_edit` gates writes, read access comes
with the link.

## Who does what

Only two items here were ours to close, and both are in
`migrations/004_role_and_storage.sql`: the `users.role` escalation and the
`storage.objects` policies. The 14 tables still at RLS-on/zero-policies belong
to their feature owners — draft shapes are parked in
`migrations/005_feature_policies.sql`, unreviewed and unrun.

## Known limits

RLS is row-level, not column-level. A participant who may update
`consultation_sessions` may update any column of it, including `status` and
`rating`. Upgrade path is a state-machine trigger, not more policies — column
grants can't help here because the pharmacist claim flow has to write `status`.

`users` had the same shape as a privilege escalation: "update own row" included
`role`, so any user could make themselves a `PHARMACIST` and read the waiting
queue. 004 closes it with a column-level `GRANT UPDATE (...)` rather than a
trigger, since the writable set there is fixed.
