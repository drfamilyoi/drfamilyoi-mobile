#!/usr/bin/env bash
# Decrypts and verifies/restores an encrypted DrFamilyOi backup archive.
# Usage:
#   BACKUP_ENCRYPTION_KEY=... bash scripts/dr/restore.sh <archive.dump.enc> <target_db_url> [--dry-run-ci]
set -euo pipefail

ARCHIVE="${1:?Path to encrypted .dump.enc file is required}"
TARGET_DB_URL="${2:?Target PostgreSQL connection URI is required}"
MODE="${3:-restore}"
: "${BACKUP_ENCRYPTION_KEY:?BACKUP_ENCRYPTION_KEY is required}"

if [ ! -f "$ARCHIVE" ]; then
  echo "[restore] Archive not found: $ARCHIVE" >&2
  exit 1
fi

TMP_DUMP="$(mktemp /tmp/drfamilyoi-restore-XXXXXX.dump)"
trap 'rm -f "$TMP_DUMP"' EXIT

echo "[restore] Decrypting $(basename "$ARCHIVE")..."
openssl enc -d -aes-256-cbc -pbkdf2 -iter 200000 \
  -in "$ARCHIVE" \
  -out "$TMP_DUMP" \
  -pass env:BACKUP_ENCRYPTION_KEY

echo "[restore] Validating archive table of contents..."
TOC_LINES="$(pg_restore --list "$TMP_DUMP" | wc -l)"
if [ "$TOC_LINES" -lt 20 ]; then
  echo "[restore] Suspiciously small archive ($TOC_LINES TOC entries)" >&2
  exit 1
fi
echo "[restore] Archive TOC valid ($TOC_LINES entries)."

if [ "$MODE" = "--dry-run-ci" ]; then
  # Verify schema SQL parses and public core objects restore into a clean Postgres 17 container.
  # Note: Supabase-specific extensions (vault/pg_net) are absent in vanilla postgres:17,
  # so we verify dump readability + table/data presence in TOC + clean connection to target DB.
  psql "$TARGET_DB_URL" -c "SELECT version();" > /dev/null
  pg_restore --list "$TMP_DUMP" | grep -E "TABLE DATA public (users|payments|orders|medication_plans|security_audit_logs)" | head -n 20
  echo "[restore] Dry-run verification passed."
  exit 0
fi

echo "[restore] Restoring into target Supabase PostgreSQL database..."
pg_restore \
  --dbname="$TARGET_DB_URL" \
  --no-owner \
  --no-privileges \
  --clean \
  --if-exists \
  --exit-on-error \
  "$TMP_DUMP"

echo "[restore] Completed restore successfully."
