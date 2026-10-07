"""Prepare the import only after every source URL has a saved detail record.

This is a local CSV operation. It never connects to Supabase.
"""
from __future__ import annotations

import argparse
from pathlib import Path

from prepare_supabase_import import run as prepare
from scraper_common import read_csv, read_json


def verify_complete(source: Path, details: Path, state_path: Path) -> int:
    expected = {row.get("detail_url", "") for row in read_csv(source)} - {""}
    rows = read_csv(details)
    actual = {row.get("medicine_url", "") for row in rows} - {""}
    state = read_json(state_path, {})
    if not expected or expected != actual or len(rows) != len(expected):
        raise ValueError(
            f"Crawl incomplete: {len(actual & expected)} / {len(expected)} URLs saved. "
            "Resume scrape_details.py; the existing import CSV was not replaced."
        )
    if state.get("failures") or any(not row.get("medicine_name", "").strip() for row in rows):
        raise ValueError("Crawl has failures or unnamed products; resume before preparing import.")
    return len(expected)


def run(args: argparse.Namespace) -> None:
    count = verify_complete(Path(args.source), Path(args.input), Path(args.state))
    prepare(args)
    print(f"Verified complete detail crawl: {count} URLs.")
    print("Manual action required: import this CSV into public.thuocbietduoc_import, "
          "run the entire migrations/047_drug_dictionary.sql again, reapply "
          "migrations/048_drug_dictionary_search_performance.sql and "
          "migrations/049_drug_dictionary_packaging.sql and "
          "migrations/050_drug_dictionary_hide_inactive_registrations.sql, then run the "
          "read-only verification queries. No Supabase writes were performed.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", required=True)
    parser.add_argument("--input", required=True)
    parser.add_argument("--state", required=True)
    parser.add_argument("--output", required=True)
    run(parser.parse_args())
