from __future__ import annotations

import argparse
import re
from pathlib import Path

import requests
from bs4 import BeautifulSoup, Tag

from scraper_common import (
    PoliteClient,
    clean_text,
    normalized_key,
    read_csv,
    read_json,
    write_csv_atomic,
    write_json_atomic,
)


FIELDS = [
    "medicine_name",
    "registration_number",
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

SECTION_ALIASES = {
    "indications": ("chỉ định",),
    "dosage_and_administration": (
        "liều lượng - cách dùng",
        "liều lượng & cách dùng",
        "liều dùng - cách dùng",
        "liều dùng & cách dùng",
        "liều lượng và cách dùng",
        "liều dùng và cách dùng",
        "liều dùng",
        "liều lượng",
        "cách dùng",
        "cách sử dụng",
    ),
    "contraindications": ("chống chỉ định",),
    "side_effects": ("tác dụng phụ", "tác dụng ngoài ý muốn"),
    "interactions": ("tương tác thuốc", "tương tác"),
    "precautions": (
        "thận trọng",
        "thận trọng lúc dùng",
        "cảnh báo và thận trọng",
    ),
}
ALL_SECTION_NAMES = {
    normalized_key(alias)
    for aliases in SECTION_ALIASES.values()
    for alias in aliases
}


def label_value(soup: BeautifulSoup, label: str) -> str:
    wanted = normalized_key(label)
    for node in soup.find_all(["div", "span"]):
        if normalized_key(node.get_text(" ", strip=True)) != wanted:
            continue
        parent = node.parent
        if not isinstance(parent, Tag):
            continue
        values = [
            clean_text(child.get_text(" ", strip=True))
            for child in parent.find_all(["div", "span", "a"], recursive=False)
            if child is not node
        ]
        values = [value for value in values if value and normalized_key(value) != wanted]
        if values:
            return values[-1]
    return ""


def ingredient_table(soup: BeautifulSoup) -> tuple[str, str]:
    container = soup.select_one("#thanh-phan-hoat-chat")
    if not container:
        return label_value(soup, "Thành phần"), ""
    ingredients: list[str] = []
    strengths: list[str] = []
    for row in container.select("tbody tr"):
        cells = row.select("td")
        if not cells:
            continue
        ingredient = clean_text(cells[0].get_text(" ", strip=True))
        ingredient = re.sub(r"\s*Chính\s*$", "", ingredient, flags=re.IGNORECASE)
        strength = clean_text(cells[1].get_text(" ", strip=True)) if len(cells) > 1 else ""
        if ingredient:
            ingredients.append(ingredient)
            strengths.append(strength)
    return "; ".join(ingredients), "; ".join(strengths)


def manufacturer(soup: BeautifulSoup) -> str:
    heading = next(
        (
            node
            for node in soup.find_all(["h2", "h3", "h4"])
            if normalized_key(node.get_text(" ", strip=True)) == "thong tin cong ty"
        ),
        None,
    )
    if not heading or not isinstance(heading.parent, Tag):
        return ""
    panel = heading.parent
    for card in panel.select("div.bg-white"):
        text = normalized_key(card.get_text(" ", strip=True))
        if "san xuat" not in text:
            continue
        link = card.select_one("a[href]")
        if link:
            return clean_text(link.get_text(" ", strip=True))
    return ""


def is_section_heading(node: Tag) -> bool:
    if node.name not in {"h2", "h3", "h4", "strong"}:
        return False
    key = normalized_key(node.get_text(" ", strip=True)).rstrip(":")
    return key in ALL_SECTION_NAMES or any(key.startswith(name + " ") for name in ALL_SECTION_NAMES)


def extract_section(soup: BeautifulSoup, aliases: tuple[str, ...]) -> str:
    wanted = {normalized_key(alias) for alias in aliases}
    exact_candidates = []
    fallback_candidates = []
    for node in soup.find_all(["h2", "h3", "h4", "strong"]):
        key = normalized_key(node.get_text(" ", strip=True)).rstrip(":")
        if key in wanted:
            exact_candidates.append(node)
        elif any(key.startswith(alias + " ") for alias in wanted):
            fallback_candidates.append(node)
    for heading in exact_candidates + fallback_candidates:
        # Newer pages put a heading and its content in a dedicated card. Older
        # pages keep all h2 sections as siblings in one large content block.
        card = heading.parent
        for _ in range(3):
            if not isinstance(card, Tag):
                break
            card_id = str(card.get("id") or "")
            prose = card.select_one(":scope > .prose")
            if card_id and not card_id.startswith("section-") and prose:
                value = clean_text(prose.get_text(" ", strip=True))
                if value:
                    return value
            card = card.parent

        chunks: list[str] = []
        for sibling in heading.next_siblings:
            if isinstance(sibling, Tag) and is_section_heading(sibling):
                break
            if isinstance(sibling, Tag):
                text = clean_text(sibling.get_text(" ", strip=True))
            else:
                text = clean_text(str(sibling))
            if text:
                chunks.append(text)
        value = clean_text(" ".join(chunks))
        if value:
            return value
    return ""


def split_dosage_and_administration(value: str) -> tuple[str, str]:
    if not value:
        return "", ""
    markers = list(
        re.finditer(
            r"(?:^|\s)(Liều dùng|Liều lượng|Cách dùng|Cách sử dụng)\s*:\s*",
            value,
            re.IGNORECASE,
        )
    )
    if not markers:
        return value, ""
    dosage_parts: list[str] = []
    administration_parts: list[str] = []
    prefix = clean_text(value[: markers[0].start()])
    if prefix:
        dosage_parts.append(prefix)
    for index, marker in enumerate(markers):
        end = markers[index + 1].start() if index + 1 < len(markers) else len(value)
        content = clean_text(value[marker.end() : end])
        label = normalized_key(marker.group(1))
        if label.startswith("lieu"):
            dosage_parts.append(content)
        else:
            administration_parts.append(content)
    return clean_text(" ".join(dosage_parts)), clean_text(" ".join(administration_parts))


def parse_detail(html: str, url: str) -> dict[str, str]:
    soup = BeautifulSoup(html, "lxml")
    name_node = soup.select_one("h1")
    ingredient, strength = ingredient_table(soup)
    combined = extract_section(soup, SECTION_ALIASES["dosage_and_administration"])
    dosage, administration = split_dosage_and_administration(combined)
    return {
        "medicine_name": clean_text(name_node.get_text(" ", strip=True)) if name_node else "",
        "registration_number": label_value(soup, "Số đăng ký"),
        "active_ingredient": ingredient,
        "strength": strength,
        "dosage_form": label_value(soup, "Dạng bào chế"),
        "manufacturer": manufacturer(soup),
        "indications": extract_section(soup, SECTION_ALIASES["indications"]),
        "dosage_instructions": dosage,
        "administration_instructions": administration,
        "contraindications": extract_section(soup, SECTION_ALIASES["contraindications"]),
        "side_effects": extract_section(soup, SECTION_ALIASES["side_effects"]),
        "interactions": extract_section(soup, SECTION_ALIASES["interactions"]),
        "precautions": extract_section(soup, SECTION_ALIASES["precautions"]),
        "medicine_url": url,
    }


def run(args: argparse.Namespace) -> None:
    source = Path(args.input).resolve()
    output = Path(args.output).resolve()
    state_path = Path(args.state).resolve()
    medicines = read_csv(source)
    if not medicines:
        raise SystemExit(f"No input medicines found in {source}")

    existing = read_csv(output)
    by_url = {row.get("medicine_url", ""): row for row in existing if row.get("medicine_url")}
    state = read_json(state_path, {"completed_urls": [], "failures": {}})
    completed = set(state.get("completed_urls", [])) | set(by_url)
    failures = dict(state.get("failures", {}))
    client = PoliteClient(args.delay_min, args.delay_max)
    pending_since_save = 0
    processed_this_run = 0

    def save() -> None:
        ordered = [by_url[url] for url in sorted(by_url)]
        write_csv_atomic(output, ordered, FIELDS)
        write_json_atomic(
            state_path,
            {
                "completed_urls": sorted(completed),
                "source_count": len(medicines),
                "failures": failures,
            },
        )

    try:
        for index, medicine in enumerate(medicines, start=1):
            url = medicine.get("detail_url", "")
            if not url or url in completed:
                continue
            try:
                response = client.get(url)
                row = parse_detail(response.text, response.url)
                if not row["medicine_name"]:
                    raise ValueError(f"Could not parse medicine name from {url}")
            except (requests.RequestException, ValueError) as error:
                failures[url] = {
                    "attempts": int(failures.get(url, {}).get("attempts", 0)) + 1,
                    "last_error": str(error),
                }
                print(f"FAILED {url}: {error}")
                save()
                if len(failures) >= args.stop_after_failures:
                    raise RuntimeError(
                        f"Stopped after {len(failures)} unresolved URLs; rerun to retry them"
                    ) from error
                continue
            by_url[url] = row
            completed.add(url)
            failures.pop(url, None)
            processed_this_run += 1
            pending_since_save += 1
            print(
                f"Medicine {index} / {len(medicines)}: {row['medicine_name']} | "
                f"completed {len(completed)}"
            )
            if pending_since_save >= args.checkpoint_every:
                save()
                pending_since_save = 0
                print(f"Checkpoint saved: {output}")
            if args.max_items is not None and processed_this_run >= args.max_items:
                break
    except KeyboardInterrupt:
        print("Interrupted; saving checkpoint before exit...")
        save()
        raise
    save()
    print(f"Saved {len(by_url)} medicine details to {output}")


def parser() -> argparse.ArgumentParser:
    result = argparse.ArgumentParser(description="Scrape public ThuocBietDuoc medicine details")
    result.add_argument("--input", default="thuocbietduoc_medicines.csv")
    result.add_argument("--output", default="thuocbietduoc_medicine_details.csv")
    result.add_argument("--state", default="thuocbietduoc_details_state.json")
    result.add_argument("--max-items", type=int)
    result.add_argument("--checkpoint-every", type=int, default=25)
    result.add_argument("--stop-after-failures", type=int, default=10)
    result.add_argument("--delay-min", type=float, default=0.5)
    result.add_argument("--delay-max", type=float, default=1.0)
    return result


if __name__ == "__main__":
    run(parser().parse_args())
