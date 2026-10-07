from __future__ import annotations

import argparse
import re
import unicodedata
from pathlib import Path

from scraper_common import clean_text, read_csv, write_csv_atomic


FIELDS = [
    "registration_number",
    "medicine_name",
    "active_ingredient",
    "strength",
    "dosage_form",
    "manufacturer",
    "indications",
    "dosage_instructions",
    "administration_instructions",
    "contraindications",
    "side_effects",
    "interactions",
    "precautions",
    "medicine_url",
]


def registration_key(value: str | None) -> str:
    """Normalize spacing/case without changing meaningful registration characters."""
    value = unicodedata.normalize("NFC", clean_text(value)).upper()
    return re.sub(r"\s+", "", value)


def merge_missing(target: dict[str, str], source: dict[str, str]) -> None:
    """Combine the same source URL without replacing a populated value."""
    for field in FIELDS:
        if not clean_text(target.get(field, "")) and clean_text(source.get(field, "")):
            target[field] = clean_text(source[field])


def run(args: argparse.Namespace) -> None:
    source = Path(args.input).resolve()
    output = Path(args.output).resolve()
    rows = read_csv(source)
    if not rows:
        raise SystemExit(f"No medicine details found in {source}")

    by_url: dict[str, dict[str, str]] = {}
    missing_registration = 0
    for row in rows:
        key = registration_key(row.get("registration_number"))
        if not key:
            missing_registration += 1
        prepared = {field: clean_text(row.get(field, "")) for field in FIELDS}
        # Accept either scrape_details.py output (medicine_url) or the completed
        # list scrape (detail_url). Clinical fields remain blank for list-only data.
        if not prepared["medicine_url"]:
            prepared["medicine_url"] = clean_text(row.get("detail_url", ""))
        prepared["registration_number"] = key
        url = prepared["medicine_url"]
        if not url:
            continue
        existing = by_url.get(url)
        if existing is None:
            by_url[url] = prepared
        else:
            merge_missing(existing, prepared)

    ordered = sorted(
        by_url.values(),
        key=lambda row: (row["registration_number"], row["medicine_url"]),
    )
    registration_counts: dict[str, int] = {}
    for row in ordered:
        key = row["registration_number"]
        if key:
            registration_counts[key] = registration_counts.get(key, 0) + 1
    duplicate_registration_groups = sum(
        1 for count in registration_counts.values() if count > 1
    )
    write_csv_atomic(output, ordered, FIELDS)
    print(f"Read {len(rows)} scraped source rows")
    print(f"Prepared {len(ordered)} unique medicine URLs")
    print(f"Rows without a registration number: {missing_registration}")
    print(
        "Registration numbers used by multiple source products: "
        f"{duplicate_registration_groups} (the SQL merge will skip them)"
    )
    print(f"Saved UTF-8-SIG import CSV to {output}")


def parser() -> argparse.ArgumentParser:
    result = argparse.ArgumentParser(
        description="Prepare scraped ThuocBietDuoc details for manual Supabase import"
    )
    result.add_argument(
        "--input", default="thuocbietduoc_medicine_details.csv"
    )
    result.add_argument(
        "--output", default="thuocbietduoc_supabase_import.csv"
    )
    return result


if __name__ == "__main__":
    run(parser().parse_args())
