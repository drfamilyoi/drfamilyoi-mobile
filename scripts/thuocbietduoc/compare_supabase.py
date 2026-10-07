from __future__ import annotations

import argparse
import csv
import json
import os
import re
import unicodedata
from collections import Counter, defaultdict
from pathlib import Path

import requests


FIELDS = (
    "id,dav_id,ten_thuoc,so_dang_ky,dang_bao_che,duong_dung,"
    "hoat_chat_chinh,ham_luong"
)


def load_env(path: Path) -> dict[str, str]:
    values: dict[str, str] = {}
    for raw_line in path.read_text(encoding="utf-8-sig").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        values[key.strip()] = value.strip().strip('"').strip("'")
    return values


def registration_key(value: str | None) -> str:
    return re.sub(r"\s+", "", (value or "").strip()).upper()


def text_key(value: str | None) -> str:
    value = unicodedata.normalize("NFD", (value or "").casefold())
    value = "".join(c for c in value if unicodedata.category(c) != "Mn")
    value = value.replace("đ", "d")
    return re.sub(r"[^a-z0-9]+", "", value)


def infer_route(value: str | None) -> str:
    form_text = (value or "").strip().casefold()
    deaccented = "".join(
        c
        for c in unicodedata.normalize("NFD", form_text)
        if unicodedata.category(c) != "Mn"
    ).replace("đ", "d")
    spaced_key = re.sub(r"[^a-z0-9]+", " ", deaccented)
    spaced_key = re.sub(r"\s+", " ", spaced_key).strip()

    def has(*needles: str) -> bool:
        return any(needle in spaced_key for needle in needles)

    if "đạn" in form_text or has("dat hau mon", "truc trang"):
        return "Đường trực tràng"
    if has("dat am dao", "phu khoa", "vien nen am dao"):
        return "Đường âm đạo"
    if has("duoi luoi", "ngam duoi luoi"):
        return "Ngậm dưới lưỡi"
    if has("vien ngam", "ngam mieng", "niem mac mieng"):
        return "Niêm mạc miệng"
    if has("nho mat", "tra mat", "mo mat", "gel mat", "rua mat"):
        return "Dùng cho mắt"
    if has("nho tai", "dung cho tai"):
        return "Dùng cho tai"
    if has("xit mui", "nho mui", "dung cho mui"):
        return "Đường mũi"
    if has("khi dung", "bot hit", "dung dich hit", "thuoc hit", "xit hit"):
        return "Đường hô hấp"
    if "miếng dán" in form_text or "cao dán" in form_text or has("he dieu tri qua da"):
        return "Qua da"
    if has(
        "boi ngoai da", "boi da", "dung ngoai", "kem boi", "gel boi",
        "thuoc mo", "hon dich boi", "dung dich boi", "thuoc xoa",
        "dau xoa", "cao xoa",
    ):
        return "Dùng ngoài da"
    if has("tiem", "truyen"):
        return "Đường tiêm/truyền"
    if has(
        "duong uong", "dung uong", "dung dich uong", "hon dich uong",
        "siro", "si ro", "vien nen", "vien nang", "vien nhai",
        "vien bao phim", "vien bao duong", "vien bao tan trong ruot",
        "vien sui", "vien phan tan", "vien tan trong mieng", "vien hoan",
        "hoan cung", "hoan mem", "thuoc bot uong", "thuoc com",
        "bot pha uong", "com pha uong", "bot pha hon dich",
        "com pha hon dich", "bot pha dung dich", "com pha dung dich",
        "bot sui", "com sui", "gel uong",
    ):
        return "Đường uống"
    return ""


def fetch_commercial_drugs(url: str, key: str) -> list[dict]:
    endpoint = f"{url.rstrip('/')}/rest/v1/commercial_drugs"
    session = requests.Session()
    session.headers.update(
        {
            "apikey": key,
            "Authorization": f"Bearer {key}",
            "Accept": "application/json",
        }
    )
    rows: list[dict] = []
    page_size = 1000
    start = 0
    while True:
        response = session.get(
            endpoint,
            params={"select": FIELDS, "order": "id.asc"},
            headers={"Range": f"{start}-{start + page_size - 1}"},
            timeout=60,
        )
        response.raise_for_status()
        page = response.json()
        rows.extend(page)
        if len(page) < page_size:
            return rows
        start += page_size


def run(args: argparse.Namespace) -> None:
    env = load_env(Path(args.env).resolve())
    url = env.get("SUPABASE_URL") or os.getenv("SUPABASE_URL", "")
    key = (
        env.get("SUPABASE_SECRET_KEY")
        or env.get("SUPABASE_PUBLISHABLE_KEY")
        or os.getenv("SUPABASE_SECRET_KEY", "")
    )
    if not url or not key:
        raise SystemExit("SUPABASE_URL/key not found")

    with Path(args.scraped).resolve().open(
        "r", encoding="utf-8-sig", newline=""
    ) as handle:
        scraped = list(csv.DictReader(handle))
    database = fetch_commercial_drugs(url, key)

    scraped_by_registration: dict[str, list[dict]] = defaultdict(list)
    database_by_registration: dict[str, list[dict]] = defaultdict(list)
    for row in scraped:
        key_value = registration_key(row.get("registration_number"))
        if key_value:
            scraped_by_registration[key_value].append(row)
    for row in database:
        key_value = registration_key(row.get("so_dang_ky"))
        if key_value:
            database_by_registration[key_value].append(row)

    overlapping_keys = set(scraped_by_registration) & set(database_by_registration)
    safe_keys = {
        key_value
        for key_value in overlapping_keys
        if len(scraped_by_registration[key_value]) == 1
        and len(database_by_registration[key_value]) == 1
    }
    safe_name_exact = sum(
        text_key(scraped_by_registration[key_value][0].get("medicine_name"))
        == text_key(database_by_registration[key_value][0].get("ten_thuoc"))
        for key_value in safe_keys
    )
    safe_name_related = sum(
        (
            text_key(scraped_by_registration[key_value][0].get("medicine_name"))
            in text_key(database_by_registration[key_value][0].get("ten_thuoc"))
            or text_key(database_by_registration[key_value][0].get("ten_thuoc"))
            in text_key(scraped_by_registration[key_value][0].get("medicine_name"))
        )
        for key_value in safe_keys
    )
    safe_missing_form_fillable = sum(
        not str(database_by_registration[key_value][0].get("dang_bao_che") or "").strip()
        and bool(str(scraped_by_registration[key_value][0].get("dosage_form") or "").strip())
        for key_value in safe_keys
    )
    safe_form_conflicts = sum(
        bool(str(database_by_registration[key_value][0].get("dang_bao_che") or "").strip())
        and bool(str(scraped_by_registration[key_value][0].get("dosage_form") or "").strip())
        and text_key(database_by_registration[key_value][0].get("dang_bao_che"))
        != text_key(scraped_by_registration[key_value][0].get("dosage_form"))
        for key_value in safe_keys
    )
    predicted_routes = Counter(
        route
        for row in database
        if (route := infer_route(row.get("dang_bao_che")))
    )

    summary = {
        "scraped_rows": len(scraped),
        "scraped_unique_urls": len({row.get("detail_url") for row in scraped}),
        "scraped_blank_registration": sum(
            not registration_key(row.get("registration_number")) for row in scraped
        ),
        "scraped_unique_registrations": len(scraped_by_registration),
        "scraped_duplicate_registration_groups": sum(
            len(rows) > 1 for rows in scraped_by_registration.values()
        ),
        "supabase_rows": len(database),
        "supabase_unique_registrations": len(database_by_registration),
        "supabase_duplicate_registration_groups": sum(
            len(rows) > 1 for rows in database_by_registration.values()
        ),
        "overlapping_registration_keys": len(overlapping_keys),
        "scraped_only_registration_keys": len(
            set(scraped_by_registration) - set(database_by_registration)
        ),
        "supabase_only_registration_keys": len(
            set(database_by_registration) - set(scraped_by_registration)
        ),
        "safe_one_to_one_matches": len(safe_keys),
        "safe_matches_exact_normalized_name": safe_name_exact,
        "safe_matches_related_normalized_name": safe_name_related,
        "safe_missing_dosage_form_fillable_from_scrape": safe_missing_form_fillable,
        "safe_nonempty_dosage_form_disagreements": safe_form_conflicts,
        "supabase_missing_route": sum(
            not str(row.get("duong_dung") or "").strip() for row in database
        ),
        "supabase_missing_dosage_form": sum(
            not str(row.get("dang_bao_che") or "").strip() for row in database
        ),
        "supabase_missing_active_ingredient": sum(
            not str(row.get("hoat_chat_chinh") or "").strip() for row in database
        ),
        "supabase_missing_strength": sum(
            not str(row.get("ham_luong") or "").strip() for row in database
        ),
        "predicted_routes_from_high_confidence_forms": sum(predicted_routes.values()),
        "predicted_routes_still_unknown": len(database) - sum(predicted_routes.values()),
        "predicted_route_counts": dict(predicted_routes.most_common()),
    }
    print(json.dumps(summary, ensure_ascii=False, indent=2))

    unmatched = sorted(
        set(scraped_by_registration) - set(database_by_registration)
    )[:20]
    if unmatched:
        print("\nFirst unmatched scraped registrations:")
        for key_value in unmatched:
            row = scraped_by_registration[key_value][0]
            print(f"- {key_value}: {row.get('medicine_name', '')}")


def parser() -> argparse.ArgumentParser:
    result = argparse.ArgumentParser(
        description="Read-only comparison of scraped medicines and Supabase DAV data"
    )
    result.add_argument("--scraped", required=True)
    result.add_argument("--env", required=True)
    return result


if __name__ == "__main__":
    run(parser().parse_args())
