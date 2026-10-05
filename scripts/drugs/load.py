"""Nạp bản dump DAV thẳng vào Supabase qua REST — thay cho dán 15 file part vào SQL editor.

  $env:SUPABASE_URL = "https://<ref>.supabase.co"
  $env:SUPABASE_SECRET_KEY = "sb_secret_..."   # Dashboard → Settings → API Keys. Không commit, không đưa vào app.
  python scripts/drugs/load.py [--input <json>]

Thứ tự: BƯỚC 1 của 041 (SQL editor) → load.py → chạy lại cả file 041 (BƯỚC 3 kiểm đủ rồi thay).
Chạy lại được: trùng dav_id thì bỏ qua. Bảng nạp đã thu quyền anon/authenticated nên chỉ secret key
(service_role) ghi được. Dùng load.py HOẶC các file part, đừng trộn (bảng manifest bị ghi đè).
Chỉ dùng thư viện chuẩn; ánh xạ dùng chung với build.py.
"""
import argparse
import json
import os
import sys
import urllib.error
import urllib.request
from pathlib import Path

from build import DEFAULT_INPUT, batches, load


def request(base, key, method, path, body=None, prefer="return=minimal"):
    req = urllib.request.Request(
        f"{base}/rest/v1/{path}", method=method,
        data=None if body is None else json.dumps(body, ensure_ascii=False).encode("utf-8"),
        headers={"apikey": key, "Content-Type": "application/json", "Prefer": prefer})
    try:
        with urllib.request.urlopen(req, timeout=120) as r:
            r.read()
    except urllib.error.HTTPError as e:
        sys.exit(f"{method} {path}: HTTP {e.code} {e.read().decode('utf-8', 'replace')[:500]}")


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--input", type=Path, default=DEFAULT_INPUT)
    ap.add_argument("--batch", type=int, default=1000)
    args = ap.parse_args(argv)
    base = os.environ.get("SUPABASE_URL", "").rstrip("/")
    key = os.environ.get("SUPABASE_SECRET_KEY", "")
    if not base or not key.startswith("sb_secret_"):
        sys.exit("Thiếu SUPABASE_URL hoặc SUPABASE_SECRET_KEY (sb_secret_...).")

    rows, deleted = load(args.input)
    print(f"{len(rows)} thuốc ({deleted} bản ghi isDeleted bỏ qua)")
    done = 0
    for b in batches(rows, args.batch):
        request(base, key, "POST", "commercial_drugs_import", b,
                "resolution=ignore-duplicates,return=minimal")
        done += len(b)
        print(f"\r{done}/{len(rows)}", end="", flush=True)
    print()
    # Manifest một phần duy nhất = cả bản dump, để BƯỚC 3 kiểm số dòng như với các file part.
    request(base, key, "DELETE", "commercial_drugs_import_parts?part=gte.0")
    request(base, key, "POST", "commercial_drugs_import_parts",
            [{"part": 1, "parts_total": 1, "rows_total": len(rows)}])
    print("Xong. Giờ chạy lại cả file 041 trong SQL editor (BƯỚC 3).")


if __name__ == "__main__":
    main()
