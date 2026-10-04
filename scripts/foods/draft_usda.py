"""Nháp ghép thực phẩm của Viện ↔ USDA bằng Gemini → usda_map.csv để NGƯỜI duyệt.

Chỉ các món thô (foods.GAP_GROUPS) còn thiếu kali / natri / vitamin K. Gemini dịch và
chọn trong danh sách USDA gửi kèm — USDA hay dùng tên khác ("Swamp cabbage" là rau
muống, "Pummelo" là bưởi), nên so chữ không đủ. fdc_id ngoài danh sách thì bỏ.

Cột ok để trống: người duyệt ghi y cho dòng đúng. build.py chỉ dùng dòng ok = y.
Chạy lại thì giữ các dòng đã có (kể cả ok), chỉ hỏi những món chưa có.
  GEMINI_API_KEY=... [GEMINI_MODEL=gemini-3.8-flash] python scripts/foods/draft_usda.py"""
import csv
import json
import os
import sys
import urllib.request
from pathlib import Path

import foods

HERE = Path(__file__).parent
MAP = HERE / "usda_map.csv"
HEADER = ["code", "name_vi", "name_en", "fdc_id", "usda_description", "note", "ok"]
BATCH = 40

PROMPT = """Ghép mỗi thực phẩm Việt Nam với MỘT mục USDA SR Legacy là cùng thực phẩm và cùng
trạng thái chế biến: tươi/sống ↔ raw; luộc ↔ boiled/cooked; khô/sấy ↔ dried; bột ↔ flour;
rang ↔ roasted; dầu ↔ oil. USDA có thể dùng tên khác (tên thông dụng ở Mỹ, tên vùng, tên
khoa học) — dựa vào loài thật, không dựa vào chữ giống nhau. Chỉ chọn fdc_id có trong danh
sách USDA bên dưới. Không có mục đúng loài và đúng trạng thái thì fdc_id = null; không đoán.
note: một câu tiếng Việt ngắn — lý do chọn (vd "cùng loài Ipomoea aquatica"), hoặc vì sao null.
Trả về đúng một phần tử cho mỗi mã thực phẩm."""

SCHEMA = {
    "type": "ARRAY",
    "items": {
        "type": "OBJECT",
        "properties": {
            "code": {"type": "STRING"},
            "fdc_id": {"type": "INTEGER", "nullable": True},
            "note": {"type": "STRING"},
        },
        "required": ["code", "fdc_id", "note"],
    },
}


def ask(foods_batch, catalog):
    key = os.environ["GEMINI_API_KEY"]
    model = os.environ.get("GEMINI_MODEL", "gemini-3.8-flash")
    text = (PROMPT
            + "\n\nUSDA (fdc_id<TAB>mô tả):\n" + "\n".join(f"{i}\t{d}" for i, d in catalog.items())
            + "\n\nThực phẩm (mã<TAB>tên Việt<TAB>tên Anh của Viện):\n"
            + "\n".join(f"{r['code']}\t{r['name_vi']}\t{r['name_en'] or ''}" for r in foods_batch))
    body = {
        "contents": [{"role": "user", "parts": [{"text": text}]}],
        "generationConfig": {"temperature": 0, "responseMimeType": "application/json", "responseSchema": SCHEMA},
    }
    req = urllib.request.Request(
        f"https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent",
        data=json.dumps(body).encode(), headers={"Content-Type": "application/json", "x-goog-api-key": key})
    with urllib.request.urlopen(req, timeout=600) as r:
        j = json.load(r)
    parts = j["candidates"][0]["content"]["parts"]
    return json.loads("".join(p["text"] for p in parts if not p.get("thought")))


def main():
    out = HERE / "out"
    recs = [r for r in foods.load_vdd(out / "vdd") if foods.needs_gap_fill(r)]
    catalog = foods.usda_foods(out / "usda_sr_legacy.zip")
    old = {}
    if MAP.exists():
        with MAP.open(encoding="utf-8", newline="") as f:
            old = {row["code"]: row for row in csv.DictReader(f)}
    todo = [r for r in recs if r["code"] not in old]
    print(f"{len(recs)} món cần lấp, {len(old)} đã có trong {MAP.name}, hỏi {len(todo)}; USDA {len(catalog)} mục")
    for i in range(0, len(todo), BATCH):
        batch = todo[i:i + BATCH]
        got = {str(a["code"]): a for a in ask(batch, catalog)}
        for r in batch:
            a = got.get(r["code"]) or {"fdc_id": None, "note": "Gemini không trả dòng này"}
            fdc = a.get("fdc_id")
            if fdc is not None and fdc not in catalog:
                fdc, a["note"] = None, f"Gemini trả fdc_id {fdc} không có trong danh sách — bỏ"
            old[r["code"]] = {"code": r["code"], "name_vi": r["name_vi"], "name_en": r["name_en"] or "",
                              "fdc_id": fdc or "", "usda_description": catalog.get(fdc, ""),
                              "note": a.get("note", ""), "ok": ""}
        print(f"  {min(i + BATCH, len(todo))}/{len(todo)}")
    order = {r["code"]: n for n, r in enumerate(recs)}
    with MAP.open("w", encoding="utf-8", newline="") as f:
        w = csv.DictWriter(f, HEADER)
        w.writeheader()
        w.writerows(sorted(old.values(), key=lambda row: order.get(row["code"], len(order))))
    matched = sum(1 for row in old.values() if row["fdc_id"])
    print(f"{MAP.name}: {len(old)} dòng, {matched} có fdc_id, {len(old) - matched} null — duyệt cột ok rồi chạy build.py")


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")  # console Windows mặc định cp1252
    main()
