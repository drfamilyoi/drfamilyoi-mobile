#!/usr/bin/env node
/**
 * Downloads all Supabase Storage buckets (private & public) using service_role,
 * archives them into a single tar.gz, and encrypts it with AES-256-CBC + PBKDF2.
 *
 * Usage:
 *   SUPABASE_URL=... SUPABASE_SERVICE_ROLE_KEY=... BACKUP_ENCRYPTION_KEY=... \
 *     node scripts/dr/backup-storage.mjs [output_dir]
 */
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

const outDir = process.argv[2] || './dr-backups';
const baseUrl = (process.env.SUPABASE_URL || '').replace(/\/+$/, '');
const serviceKey = process.env.SUPABASE_SERVICE_ROLE_KEY || '';
const encKey = process.env.BACKUP_ENCRYPTION_KEY || '';

if (!baseUrl || !serviceKey || !encKey) {
  console.error('Missing SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, or BACKUP_ENCRYPTION_KEY');
  process.exit(1);
}

const headers = {
  apikey: serviceKey,
  Authorization: `Bearer ${serviceKey}`,
};

async function apiJson(urlPath, options = {}) {
  const res = await fetch(`${baseUrl}${urlPath}`, {
    ...options,
    headers: { ...headers, ...(options.headers || {}) },
  });
  if (!res.ok) throw new Error(`${res.status} ${urlPath}: ${await res.text()}`);
  return res.json();
}

async function listObjects(bucketId, prefix = '') {
  const out = [];
  let offset = 0;
  while (true) {
    const items = await apiJson(`/storage/v1/object/list/${encodeURIComponent(bucketId)}`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ prefix, limit: 100, offset }),
    });
    if (!Array.isArray(items) || items.length === 0) break;
    for (const item of items) {
      const fullPath = prefix ? `${prefix}/${item.name}` : item.name;
      if (item.id === null) {
        out.push(...(await listObjects(bucketId, fullPath)));
      } else {
        out.push(fullPath);
      }
    }
    if (items.length < 100) break;
    offset += 100;
  }
  return out;
}

const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'dfoi-storage-'));
const stamp = new Date().toISOString().replace(/[-:]/g, '').replace(/\.\d+Z$/, 'Z');
fs.mkdirSync(outDir, { recursive: true });
const tarPath = path.join(tmpDir, `drfamilyoi-storage-${stamp}.tar.gz`);
const encPath = path.join(outDir, `drfamilyoi-storage-${stamp}.tar.gz.enc`);

try {
  const buckets = await apiJson('/storage/v1/bucket');
  let totalFiles = 0;
  for (const b of buckets) {
    const files = await listObjects(b.id);
    for (const objPath of files) {
      const encoded = objPath.split('/').map(encodeURIComponent).join('/');
      const res = await fetch(`${baseUrl}/storage/v1/object/${encodeURIComponent(b.id)}/${encoded}`, { headers });
      if (!res.ok) {
        console.warn(`[storage] skip ${b.id}/${objPath}: HTTP ${res.status}`);
        continue;
      }
      const dest = path.join(tmpDir, 'buckets', b.id, ...objPath.split('/'));
      fs.mkdirSync(path.dirname(dest), { recursive: true });
      fs.writeFileSync(dest, Buffer.from(await res.arrayBuffer()));
      totalFiles++;
    }
  }

  fs.mkdirSync(path.join(tmpDir, 'buckets'), { recursive: true });
  execFileSync('tar', ['-czf', tarPath, '-C', path.join(tmpDir, 'buckets'), '.']);
  execFileSync(
    'openssl',
    ['enc', '-aes-256-cbc', '-pbkdf2', '-iter', '200000', '-salt', '-in', tarPath, '-out', encPath, '-pass', 'env:BACKUP_ENCRYPTION_KEY'],
    { env: process.env },
  );
  const hash = execFileSync('sha256sum', [path.basename(encPath)], { cwd: outDir, encoding: 'utf8' });
  fs.writeFileSync(`${encPath}.sha256`, hash);
  console.log(`[storage] Encrypted ${totalFiles} files across ${buckets.length} buckets -> ${path.basename(encPath)}`);
} finally {
  fs.rmSync(tmpDir, { recursive: true, force: true });
}
