# DrFamilyOi — Backup & Disaster Recovery Runbook

## 1. Recovery Objectives & Scope

| Metric | Target (Supabase Free + GitHub Actions) | Target (Supabase Pro + PITR upgrade) |
|---|---|---|
| **RPO** (Max data loss) | **24 hours** (daily 02:00 UTC + manual pre-release trigger) | **~2 minutes** (WAL PITR) |
| **RTO** (Max restore time) | **< 30 minutes** | **< 15 minutes** |
| **Retention** | 30 days GitHub Artifacts (unlimited with R2/S3 lifecycle) | 7–30 days Supabase + off-site R2/S3 |
| **Encryption at Rest** | AES-256-CBC + PBKDF2 (200,000 iterations) + SHA-256 checksum | Native EBS AES-256 + encrypted off-site |

Covered assets:
1. **PostgreSQL (`drfamilyoi-db`):** `public`, `private`, `dfoi_consultation`, `auth`, `storage` metadata (`pg_dump --format=custom`).
2. **Supabase Storage (~52 MB across 8 buckets):** `pharmacist-docs`, `consultation-attachments`, `prescription-purchase`, `prescriptions`, `certificates`, `temporary-health-reports`, `avatars`, `daily-tip-images`.
3. **Vault Encryption Key:** `dfoi_pii_encryption_key` in `vault.secrets` — **MUST ALSO be stored offline in team password manager** (without it, `private.payout_account_secrets` cannot be decrypted if restored onto a fresh Supabase project with a different Vault root key!).

---

## 2. One-Time GitHub Actions Secret Setup

In GitHub → **Repository Settings → Secrets and variables → Actions**, add:

| Secret | Required | Value |
|---|---|---|
| `SUPABASE_DB_URL` | Yes | Direct or Session Pooler Postgres URI (`postgresql://postgres.<ref>:<pass>@...supabase.com:5432/postgres?sslmode=require`) |
| `BACKUP_ENCRYPTION_KEY` | Yes | Random 32+ byte secret (`openssl rand -base64 32`). Store copy in team password manager. |
| `SUPABASE_URL` | Optional (for Storage backup) | `https://jneuoddkouwtrlaepgpc.supabase.co` |
| `SUPABASE_SERVICE_ROLE_KEY` | Optional (for Storage backup) | Supabase `sb_secret_...` / service role key |
| `BACKUP_S3_BUCKET`, `BACKUP_S3_ENDPOINT`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` | Optional (off-site R2/S3) | Enables automatic off-site copy to Cloudflare R2 (10 GB free) or AWS S3 |

Trigger a manual run immediately after adding secrets:
**Actions → Encrypted DB & Storage Backup + Restore Drill → Run workflow**.

---

## 3. Manual Backup (Pre-Release / Pre-Migration)

```bash
export SUPABASE_DB_URL="postgresql://postgres.<ref>:<pass>@db.<ref>.supabase.co:5432/postgres?sslmode=require"
export BACKUP_ENCRYPTION_KEY="<passphrase-from-password-manager>"

bash scripts/dr/backup.sh ./dr-backups
```

Optional Storage backup:
```bash
export SUPABASE_URL="https://jneuoddkouwtrlaepgpc.supabase.co"
export SUPABASE_SERVICE_ROLE_KEY="<service-role-key>"
node scripts/dr/backup-storage.mjs ./dr-backups
```

---

## 4. Disaster Restore Procedure (Step-by-Step)

1. **Verify integrity** of the downloaded encrypted backup:
   ```bash
   sha256sum -c drfamilyoi-db-YYYYMMDDTHHMMSSZ.dump.enc.sha256
   ```
2. **Pause write traffic** (Render BE maintenance mode or revoke cron jobs) to prevent split-brain writes.
3. **Provision or reset target Supabase PostgreSQL 17 database** with extensions enabled: `pgcrypto`, `supabase_vault`, `pg_trgm`, `unaccent`, `btree_gist`, `vector`, `pg_cron`, `pg_net`.
4. **Restore encrypted dump:**
   ```bash
   export BACKUP_ENCRYPTION_KEY="<passphrase-from-password-manager>"
   bash scripts/dr/restore.sh \
     ./dr-backups/drfamilyoi-db-YYYYMMDDTHHMMSSZ.dump.enc \
     "postgresql://postgres.<target>:<pass>@db.<target>.supabase.co:5432/postgres?sslmode=require"
   ```
5. **Verify Vault DEK (`dfoi_pii_encryption_key`):**
   If restoring to a *brand-new* Supabase project (different Vault root key), re-create `dfoi_pii_encryption_key` in `vault.secrets` with the exact saved value from the team password manager, then verify round-trip decryption:
   ```sql
   SELECT right(private.read_bank_account_number('payout_accounts', id), 4) = account_last4
   FROM public.payout_accounts LIMIT 5;
   ```
6. **Restore Storage buckets** (decrypt `drfamilyoi-storage-*.tar.gz.enc` with `openssl enc -d -aes-256-cbc -pbkdf2 -iter 200000`, extract, and upload to matching bucket paths via Supabase Storage API).
7. **Post-Restore Verification Checklist:**
   - `SELECT public.verify_audit_log_chain(1000);` → `intact = true`
   - `SELECT rolconfig FROM pg_roles WHERE rolname = 'authenticator';` → contains `pgrst.db_pre_request=public.reject_revoked_session`
   - Re-verify `cron.job` active schedules (`drfamilyoi-reminders`, `payments-reconcile`, `payments-refunds`, `payouts-run`, `plan-calls`, `purge-orphan-attachments`)
   - Smoke test `GET https://drfamilyoi-backend.onrender.com/me` with a real user JWT.

---

## 5. Migration Governance Rules (Preventing Future Drift)

1. **Single monotonic numbering:** Next migration MUST strictly increment the highest number in `migrations/` (currently `162`; next is `163`). Never reuse or collide numbers.
2. **Track every live migration:** Apply DDL via Supabase CLI (`supabase db push`) or MCP `apply_migration` so `supabase_migrations.schema_migrations` stays authoritative.
3. **Never re-run superseded migrations:** Specifically never re-run `005`, `013` (contains legacy `auto_approve_application`), `036`, `098`/`102` after `104`, `103` after `106`, `116` after `114`, or `136` after `138`/`155`.
4. **Pre-migration backup:** Always trigger `backup-db.yml` (`workflow_dispatch`) before any destructive DDL or data backfill.
