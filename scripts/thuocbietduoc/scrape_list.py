from __future__ import annotations

import argparse
import math
import re
from pathlib import Path
from urllib.parse import urljoin, urlsplit, urlunsplit

from bs4 import BeautifulSoup, Tag

from scraper_common import (
    BASE_URL,
    LIST_URL,
    PoliteClient,
    clean_text,
    read_csv,
    read_json,
    write_csv_atomic,
    write_json_atomic,
)


FIELDS = [
    "medicine_name",
    "detail_url",
    "source_page",
    "registration_number",
    "dosage_form",
    "manufacturer",
    "active_ingredient",
    "strength",
]
DETAIL_PATH = re.compile(r"^/thuoc-\d+/[^/?#]+\.aspx$", re.IGNORECASE)


def canonical_url(href: str, base_url: str) -> str:
    absolute = urljoin(base_url, href)
    parts = urlsplit(absolute)
    return urlunsplit((parts.scheme.lower(), parts.netloc.lower(), parts.path, "", ""))


def value_after_icon(card: Tag, icon_class: str) -> str:
    icon = card.select_one(f"i.{icon_class}")
    if not icon:
        return ""
    row = icon.find_parent("div", class_=lambda c: c and "flex" in c)
    if not row:
        return ""
    for candidate in row.select("span, a"):
        value = clean_text(candidate.get_text(" ", strip=True))
        if value:
            return value
    return ""


def parse_list_page(html: str, page_number: int, page_url: str) -> tuple[list[dict[str, object]], dict[str, int]]:
    soup = BeautifulSoup(html, "lxml")
    page_text = clean_text(soup.get_text(" ", strip=True))

    total_match = re.search(r"Tổng\s+số\s+([\d.,]+)\s+thuốc", page_text, re.IGNORECASE)
    if not total_match:
        total_match = re.search(r"trong\s+([\d.,]+)\s+thuốc", page_text, re.IGNORECASE)
    total_items = int(re.sub(r"\D", "", total_match.group(1))) if total_match else 0

    rows: list[dict[str, object]] = []
    seen: set[str] = set()
    for anchor in soup.select("h3 a[href], a.drug-card-title[href]"):
        path = urlsplit(urljoin(page_url, anchor.get("href", ""))).path
        if not DETAIL_PATH.match(path):
            continue
        url = canonical_url(anchor["href"], page_url)
        if url in seen:
            continue
        seen.add(url)
        card = anchor.find_parent("div", class_=lambda c: c and "bg-white" in c)
        if not card:
            card = anchor.parent
        rows.append(
            {
                "medicine_name": clean_text(anchor.get_text(" ", strip=True)),
                "detail_url": url,
                "source_page": page_number,
                "registration_number": value_after_icon(card, "fa-certificate"),
                "dosage_form": value_after_icon(card, "fa-capsules"),
                "manufacturer": "",
                "active_ingredient": "",
                "strength": "",
            }
        )

    per_page = len(rows)
    page_numbers = []
    for anchor in soup.select('a[href*="drgsearch.aspx"][href*="page="]'):
        match = re.search(r"[?&]page=(\d+)", anchor.get("href", ""))
        if match:
            page_numbers.append(int(match.group(1)))
    linked_last_page = max(page_numbers, default=0)
    calculated_pages = math.ceil(total_items / per_page) if total_items and per_page else 0
    total_pages = max(linked_last_page, calculated_pages)
    if not rows:
        raise ValueError(f"No medicine cards found on page {page_number}; the site layout may have changed")
    return rows, {
        "total_items": total_items,
        "items_per_page": per_page,
        "total_pages": total_pages,
    }


def run(args: argparse.Namespace) -> None:
    output = Path(args.output).resolve()
    state_path = Path(args.state).resolve()
    existing = read_csv(output)
    by_url = {row.get("detail_url", ""): row for row in existing if row.get("detail_url")}
    state = read_json(state_path, {"completed_pages": []})
    completed = {int(page) for page in state.get("completed_pages", [])}

    client = PoliteClient(args.delay_min, args.delay_max)
    first_response = client.get(LIST_URL.format(page=args.start_page))
    first_rows, metadata = parse_list_page(
        first_response.text, args.start_page, first_response.url
    )
    detected_last = metadata["total_pages"]
    requested_last = detected_last
    if args.max_pages is not None:
        requested_last = min(detected_last, args.start_page + args.max_pages - 1)
    if args.end_page is not None:
        requested_last = min(requested_last, args.end_page)

    print(
        f"Detected {metadata['total_items']} medicines, "
        f"{metadata['items_per_page']} per page, {detected_last} pages"
    )

    pending_since_save = 0

    def save() -> None:
        ordered = sorted(
            by_url.values(),
            key=lambda row: (int(row.get("source_page") or 0), row.get("detail_url", "")),
        )
        write_csv_atomic(output, ordered, FIELDS)
        state.update(
            {
                "completed_pages": sorted(completed),
                "detected_total_items": metadata["total_items"],
                "detected_items_per_page": metadata["items_per_page"],
                "detected_total_pages": detected_last,
            }
        )
        write_json_atomic(state_path, state)

    try:
        for page in range(args.start_page, requested_last + 1):
            if page in completed:
                print(f"Page {page} / {detected_last} already completed; skipping")
                continue
            if page == args.start_page:
                rows = first_rows
            else:
                response = client.get(LIST_URL.format(page=page))
                rows, page_metadata = parse_list_page(response.text, page, response.url)
                if page_metadata["total_items"]:
                    metadata["total_items"] = page_metadata["total_items"]
            for row in rows:
                by_url[str(row["detail_url"])] = row
            completed.add(page)
            pending_since_save += 1
            print(f"Page {page} / {detected_last}")
            print(f"Found {len(rows)} medicines")
            print(f"Total unique medicines: {len(by_url)}")
            if pending_since_save >= args.checkpoint_every:
                save()
                pending_since_save = 0
                print(f"Checkpoint saved: {output}")
    except KeyboardInterrupt:
        print("Interrupted; saving checkpoint before exit...")
        save()
        raise
    except Exception:
        print("A page failed; saving all completed pages before exit...")
        save()
        raise
    save()
    print(f"Saved {len(by_url)} unique medicines to {output}")


def parser() -> argparse.ArgumentParser:
    result = argparse.ArgumentParser(description="Scrape the public ThuocBietDuoc medicine list")
    result.add_argument("--output", default="thuocbietduoc_medicines.csv")
    result.add_argument("--state", default="thuocbietduoc_list_state.json")
    result.add_argument("--start-page", type=int, default=1)
    result.add_argument("--end-page", type=int)
    result.add_argument("--max-pages", type=int)
    result.add_argument("--checkpoint-every", type=int, default=25)
    result.add_argument("--delay-min", type=float, default=0.5)
    result.add_argument("--delay-max", type=float, default=1.0)
    return result


if __name__ == "__main__":
    run(parser().parse_args())
