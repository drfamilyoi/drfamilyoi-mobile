#!/usr/bin/env bash
# Encrypted PostgreSQL backup for DrFamilyOi (Supabase Free/Pro compatible).
# Usage: SUPABASE_DB_URL=... BACKUP_ENCRYPTION_KEY=... bash scripts/dr/backup.sh [output_dir]
set -euo pipefail

OUT_DIR="${1:-./dr-backups}"
: "${SUPABASE_DB_URL:?SUPABASE_DB_URL is required (direct/pooler Postgres connection URI with sslmode=require)}"
: "${BACKUP_ENCRYPTION_KEY:?BACKUP_ENCRYPTION_KEY is required (high-entropy passphrase for AES-256)}"

mkdir -p "$OUT_DIR"
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
RAW_DUMP="${OUT_DIR}/drfamilyoi-db-${STAMP}.dump"
ENC_DUMP="${RAW_DUMP}.enc"

trap 'rm -f "$RAW_DUMP"' EXIT

echo "[backup] Dumping application, auth, and storage metadata schemas..."
pg_dump "$SUPABASE_DB_URL" \
  --format=custom \
  --compress=6 \
  --no-owner \
  --no-privileges \
  --schema=public \
  --schema=private \
  --schema=dfoi_consultation \
  --schema=auth \
  --schema=storage \
  --file="$RAW_DUMP"

echo "[backup] Verifying dump TOC via pg_restore --list..."
pg_restore --list "$RAW_DUMP" > /dev/null

echo "[backup] Encrypting archive with AES-256-CBC + PBKDF2 (200k iterations)..."
openssl enc -aes-256-cbc -pbkdf2 -iter 200000 -salt \
  -in "$RAW_DUMP" \
  -out "$ENC_DUMP" \
  -pass env:BACKUP_ENCRYPTION_KEY

(cd "$OUT_DIR" && sha256sum "$(basename "$ENC_DUMP")" > "$(basename "$ENC_DUMP").sha256")
rm -f "$RAW_DUMP"

echo "[backup] Created $(basename "$ENC_DUMP") ($(stat -c%s "$ENC_DUMP" 2>/dev/null || wc -c < "$ENC_DUMP") bytes)"
