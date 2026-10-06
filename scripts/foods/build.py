"""out/ (fetch.py) + usda_map.csv (chỉ dòng ok = y) + usda_extra.csv + aliases.csv
→ migrations/035_foods_data.sql và out/foods.csv. Không gọi mạng.
  python scripts/foods/build.py"""
import csv
import sys
from pathlib import Path

import foods

HERE = Path(__file__).parent
OUT = HERE / "out"
SQL = HERE.parent.parent / "migrations" / "035_foods_data.sql"


def read_csv(name):
    p = HERE / name
    if not p.exists():
        return []
    with p.open(encoding="utf-8", newline="") as f:
        return list(csv.DictReader(f))


def coverage(recs, col):
    return sum(1 for r in recs if r[col] is not None)


def main():
    recs = foods.load_vdd(OUT / "vdd")
    for r in recs:
        r.update(aliases=[], usda_fdc_id=None, usda_description=None, usda_fields=[], source=foods.SOURCE_VDD)
    before = {c: coverage(recs, c) for c in foods.GAP_FIELDS}
    by = {r["code"]: r for r in recs}

    mapping = read_csv("usda_map.csv")
    approved = [m for m in mapping if m["ok"].strip().lower() == "y" and m["fdc_id"].strip()]
    extra = read_csv("usda_extra.csv")
    zip_path = OUT / "usda_sr_legacy.zip"
    ids = {int(m["fdc_id"]) for m in approved} | {int(e["fdc_id"]) for e in extra}
    values = foods.usda_values(zip_path, ids) if ids else {}
    names = foods.usda_foods(zip_path, categories=range(1, 29)) if ids else {}

    for m in approved:
        if m["code"] not in by:
            raise SystemExit(f"usda_map.csv: mã {m['code']} không còn trong dữ liệu Viện")
        fdc = int(m["fdc_id"])
        foods.apply_usda(by[m["code"]], fdc, names[fdc], values[fdc])
    for e in extra:
        if e["code"] in by:
            raise SystemExit(f"usda_extra.csv: mã {e['code']} trùng")
        fdc = int(e["fdc_id"])
        r = foods.usda_row(e["code"], e["name_vi"], int(e["food_group"]), fdc, names[fdc], values[fdc],
                           [a for a in e["aliases"].split("|") if a])
        recs.append(r)
        by[r["code"]] = r
    for a in read_csv("aliases.csv"):
        if a["code"] not in by:
            raise SystemExit(f"aliases.csv: không có mã {a['code']}")
        by[a["code"]]["aliases"] = sorted(set(by[a["code"]]["aliases"]) | {x for x in a["aliases"].split("|") if x})
    for r in recs:
        r["tags"] = foods.tags_for(r)
        r["citation"] = foods.citation(r)

    SQL.write_text(
        "-- SINH TỰ ĐỘNG bởi scripts/foods/build.py — đừng sửa tay; sửa nguồn rồi chạy lại build.py.\n"
        f"-- {len(recs)} thực phẩm. Chạy sau 032_foods.sql. Chạy lại được.\n\n"
        + foods.to_sql(recs), encoding="utf-8")
    with (OUT / "foods.csv").open("w", encoding="utf-8", newline="") as f:
        w = csv.DictWriter(f, foods.COLUMNS)
        w.writeheader()
        for r in recs:
            w.writerow({**r, "aliases": "|".join(r["aliases"]), "tags": "|".join(r["tags"]),
                        "usda_fields": "|".join(r["usda_fields"])})

    pending = sum(1 for m in mapping if m["fdc_id"].strip() and m["ok"].strip().lower() != "y")
    print(f"{len(recs)} thực phẩm ({len(extra)} thêm từ USDA) → {SQL.name}")
    print(f"USDA lấp ô trống: {len(approved)} món đã duyệt, {pending} món có gợi ý chưa duyệt")
    for c in foods.GAP_FIELDS:
        vdd = [r for r in recs if r["source"] == foods.SOURCE_VDD]
        print(f"  {c}: {before[c]} → {coverage(vdd, c)} / {len(vdd)}")
    counts = {t: sum(1 for r in recs if t in r["tags"]) for t in foods.TAGS}
    print("tags:", ", ".join(f"{k} {v}" for k, v in counts.items()))


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")  # console Windows mặc định cp1252
    main()
