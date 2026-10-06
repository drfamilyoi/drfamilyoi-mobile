"""Tải dữ liệu nguồn về out/ một lần (chạy tay, không bao giờ chạy từ app):
  - API công khai sau trang "Tra cứu giá trị dinh dưỡng thực phẩm" của Viện Dinh dưỡng
    → out/vdd/page_<n>.json (100 món/trang, nghỉ 2 s giữa hai lần gọi);
  - USDA FoodData Central SR Legacy (CSV, CC0, ~6 MB) → out/usda_sr_legacy.zip.
Đã có file thì không tải lại; --refresh để tải lại dữ liệu Viện.
  python scripts/foods/fetch.py [--refresh]"""
import json
import sys
import time
import urllib.request
from pathlib import Path

OUT = Path(__file__).parent / "out"
VDD_API = "https://viendinhduong.vn/api/fe/foodNatunal/getPageFoodData?page={page}&pageSize=100"
USDA_ZIP = "https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_sr_legacy_food_csv_2018-04.zip"
UA = "DrFamilyOi capstone data import (one-off; contact anhkhoadovan@gmail.com)"


def get(url):
    req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept": "application/json"})
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.read()


def vdd(refresh=False):
    d = OUT / "vdd"
    d.mkdir(parents=True, exist_ok=True)
    page, seen, total = 1, 0, None
    while total is None or seen < total:
        f = d / f"page_{page}.json"
        if refresh or not f.exists():
            if page > 1 or refresh:
                time.sleep(2)  # lịch sự với máy chủ của Viện
            f.write_bytes(get(VDD_API.format(page=page)))
        j = json.loads(f.read_text(encoding="utf-8"))
        total, seen = j["total"], seen + len(j["data"])
        if not j["data"]:
            raise RuntimeError(f"trang {page} rỗng trước khi đủ {total} món")
        page += 1
    for stale in d.glob("page_*.json"):  # bớt trang thừa nếu Viện bớt món
        if int(stale.stem.split("_")[1]) >= page:
            stale.unlink()
    print(f"Viện Dinh dưỡng: {seen} món, {page - 1} trang → {d}")


def usda():
    f = OUT / "usda_sr_legacy.zip"
    if not f.exists():
        f.write_bytes(get(USDA_ZIP))
    print(f"USDA SR Legacy → {f} ({f.stat().st_size // 1024} KB)")


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")  # console Windows mặc định cp1252
    vdd(refresh="--refresh" in sys.argv)
    usda()
