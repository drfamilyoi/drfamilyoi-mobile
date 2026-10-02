# Vietnamese Food Data (Bảng thành phần thực phẩm VN 2007) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Đưa Bảng thành phần thực phẩm Việt Nam (Viện Dinh dưỡng 2007, 526 món) vào Supabase thành bảng `foods` có nhóm tương tác thuốc–thực phẩm và RPC `find_foods(names[])`, để plan sau nối vào trợ lý AI (S28).

**Architecture:** Một script Python đọc PDF của FAO **không cần OCR hay AI**: số liệu đọc theo toạ độ chữ (PyMuPDF), tên tiếng Việt lấy từ trang mục lục in mã TCVN3 rồi đổi sang Unicode. Script sinh `migrations/032_foods_data.sql`; `migrations/032_foods.sql` tạo bảng, RLS đọc công khai, `food_tags`, và `find_foods` theo khuôn `find_drugs` (025/026). Nối vào agent (tool `find_foods`, lưới cảnh báo thực phẩm trong `Verifier`) và DDID (thảo dược) là **plan sau**.

**Tech Stack:** Python 3.11 + PyMuPDF (`pymupdf`), `unittest` (có sẵn); Postgres/Supabase (pg_trgm, unaccent — đã bật ở 025); Node + PGlite 0.5.8 chỉ để test migration.

---

## Bối cảnh — đọc trước khi làm

**Vì sao không parse text thường.** PDF ở `https://www.fao.org/fileadmin/templates/food_composition/documents/pdf/VTN_FCT_2007.pdf` (567 trang, mỗi thực phẩm một trang). `pdftotext` cho ra:
- tên tiếng Việt trên trang thực phẩm là `G�o n�p m�y` — font không có bảng mã, ký tự đã mất, **không khôi phục được**;
- số liệu trượt cột vì bảng in hai cột.

**Cách đã kiểm là chạy được (02/10/2026):**
- Đọc theo **toạ độ** (`page.get_text("words")`): mỗi giá trị nằm cùng độ cao với nhãn của nó trong cột "Hàm lượng" → hết trượt cột.
- Trang **mục lục** của mỗi nhóm in tên bằng mã **TCVN3** (`G¹o nÕp c¸i` = "Gạo nếp cái") — đổi ngược được bằng bảng ký tự. Vài trang mục lục đã là Unicode → xét từng hàng.
- Đối chiếu với ảnh trang + Gemini đọc ảnh (STT 250 Quả bơ, STT 400 Mực tươi): **khớp từng số**.

**Bản 2017** (628 món) không có bản số hoá công khai: FAO ghi "print-only", thư viện HUIT chỉ cho đọc trong mạng nội bộ, Kidsoft nhúng trong phần mềm bán. Dùng bản 2007.

**Giới hạn của dữ liệu (ghi vào báo cáo, không sửa được ở đây):**
- Ô `-` = chưa có số liệu → `null`. Kali/natri chỉ có ở 249/526 món, vitamin K 161/526.
- Không có cà phê, chè dạng đồ uống (chỉ "Kẹo cà phê", "Bột ca cao") → `find_foods(['cà phê'])` sẽ ra "Kẹo cà phê". Plan nối agent bổ sung tay.
- Ngưỡng của `tags` là **tạm** — dược sĩ duyệt trước khi trợ lý dùng để cảnh báo.
- License: tài liệu của Viện Dinh dưỡng, FAO đăng công khai, không ghi license mở. Đồ án capstone, ghi nguồn ở cột `source`. **Không commit file PDF.**

**Đã kiểm trước khi bàn giao (02/10/2026, thư mục nháp, đúng đường dẫn repo):** `python -m unittest discover -s scripts/fct -v` → 16 OK; `python scripts/fct/build.py` → 526 món, không lỗi; `node scripts/fct/test032.mjs` → `032 OK`. Mọi khối code dưới đây được chép tự động từ đúng các file đã chạy xanh. **Chưa kiểm:** chạy trên Supabase thật (Task 5, người có quyền SQL editor).

**Đánh số migration:** 032 là số tiếp theo tại `mobile/dev` `b4319b4` (mới nhất 031). Nếu lúc làm đã có 032 (vd migration của DFOI-224), đổi **cả hai** file sang số tiếp theo và sửa các chỗ nhắc tên file (`build.py` hằng `SQL`, `test032.mjs`, đầu `032_foods.sql`, dòng CLAUDE.md).

## File

| File | Việc |
|---|---|
| `scripts/fct/fct.py` | Đọc PDF: TCVN3 → Unicode, mục lục → tên, trang thực phẩm → số liệu theo toạ độ, gắn `tags` |
| `scripts/fct/test_fct.py` | unittest: hàm thuần + kiểm trên PDF thật (khi đã tải) |
| `scripts/fct/build.py` | Tải PDF, chạy `fct`, dừng nếu có lỗi, ghi `out/foods.json`, `out/foods.csv`, `migrations/032_foods_data.sql` |
| `scripts/fct/.gitignore` | `out/` (PDF, JSON, CSV), `node_modules/`, `__pycache__/` |
| `migrations/032_foods.sql` | Bảng `foods`, `food_tags`, RLS, `food_key()`, index trigram, `find_foods()` |
| `migrations/032_foods_data.sql` | **Sinh tự động** — 526 dòng insert |
| `scripts/fct/test032.mjs` | Chạy 032 hai lần trên PGlite rồi kiểm `find_foods` + quyền |
| `CLAUDE.md` | Thêm dòng 032 vào bảng Migration |

---

### Task 0: Chuẩn bị

- [ ] **Step 1: Worktree** — làm trong `D:\Claudecode-android\drfamilyoi-food-data` (nhánh `feat/vn-food-data`, tách từ `mobile/dev` `b4319b4`, đã tạo sẵn; plan này đã commit ở đó). `git fetch mobile && git log --oneline -1 mobile/dev` — nếu `dev` đã đi tiếp, `git merge mobile/dev` trước.

- [ ] **Step 2: Cài PyMuPDF**

```bash
python -m pip install pymupdf
python -c "import pymupdf; print(pymupdf.__doc__)"
```
Expected: in ra dòng phiên bản PyMuPDF (đã kiểm với 1.27).

---

### Task 1: `fct.py` — đọc PDF (TDD)

**Files:** Create `scripts/fct/test_fct.py`, `scripts/fct/fct.py`

- [ ] **Step 1: Viết test trước** — `scripts/fct/test_fct.py`:

```python
"""python -m unittest discover -s scripts/fct -v

Các test trên PDF thật chỉ chạy khi scripts/fct/out/VTN_FCT_2007.pdf đã có
(build.py tải về). Giá trị kỳ vọng của STT 250 / 400 chép từ ảnh trang, và đã
khớp với bản Gemini đọc ảnh.
"""
import pathlib
import unittest

import fct

PDF = pathlib.Path(__file__).resolve().parent / "out" / "VTN_FCT_2007.pdf"


class Tcvn3(unittest.TestCase):
    def test_table_is_one_to_one(self):
        self.assertEqual(len(fct._TCVN3_FROM), len(fct._TCVN3_TO))

    def test_decodes_index_names(self):
        self.assertEqual(fct.tcvn3("G¹o nÕp c¸i"), "Gạo nếp cái")
        self.assertEqual(fct.tcvn3("G¹o nÕp m¸y(lo¹i th−êng)"), "Gạo nếp máy(loại thường)")
        self.assertEqual(fct.tcvn3("Cñ s¾n"), "Củ sắn")
        self.assertEqual(fct.tcvn3("Cμ rèt"), "Cà rốt")

    def test_kind(self):
        self.assertEqual(fct.kind("G¹o nÕp c¸i"), "tcvn3")
        self.assertEqual(fct.kind("Bia (cồn: 4,5 g)"), "unicode")
        self.assertEqual(fct.kind("Bia"), "ambiguous")


class IndexRows(unittest.TestCase):
    def test_single_column_row(self):
        self.assertEqual(fct.entries_in_row(["1001", "1001", "G¹o", "nÕp", "c¸i", "1"]), [("1001", "G¹o nÕp c¸i")])

    def test_two_entries_in_one_row(self):
        self.assertEqual(fct.entries_in_row(["4073", "4073", "Rau", "giền", "đỏ", "155", "4101", "4103", "Tỏi", "ta", "183"]),
                         [("4073", "Rau giền đỏ"), ("4103", "Tỏi ta")])

    def test_numbers_inside_a_name_are_not_the_page(self):
        row = ["14011", "14011", "Rượu", "nếp", "(80g/", "24", "ml)", "(cồn", "5", "g)", "521"]
        self.assertEqual(fct.entries_in_row(row), [("14011", "Rượu nếp (80g/ 24 ml) (cồn 5 g)")])

    def test_a_new_food_without_a_2000_code(self):
        self.assertEqual(fct.entries_in_row(["12026", "Mật", "ong", "488"]), [("12026", "Mật ong")])


class Tags(unittest.TestCase):
    def rec(self, **kw):
        base = {"food_group": 4, "name_vi": "", "name_en": "", **{f: None for f in fct.FIELDS}}
        return {**base, **kw}

    def test_thresholds(self):
        self.assertEqual(fct.tags_for(self.rec(potassium_mg=476, vitamin_k_ug=120)), ["giau_kali", "giau_vitamin_k"])
        self.assertEqual(fct.tags_for(self.rec(potassium_mg=299)), [])

    def test_empty_cells_never_tag(self):
        self.assertEqual(fct.tags_for(self.rec()), [])

    def test_dairy_group_is_calcium_even_without_a_value(self):
        self.assertEqual(fct.tags_for(self.rec(food_group=10, name_vi="Sữa bò tươi")), ["giau_calci"])

    def test_names(self):
        self.assertIn("buoi", fct.tags_for(self.rec(name_vi="Bưởi")))
        self.assertIn("tyramin", fct.tags_for(self.rec(name_vi="Dưa cải bẹ (dưa chua)")))
        self.assertNotIn("tyramin", fct.tags_for(self.rec(name_vi="Dưa hấu")))
        self.assertIn("tyramin", fct.tags_for(self.rec(name_vi="Kiệu muối")))
        self.assertIn("tyramin", fct.tags_for(self.rec(name_vi="Tương nếp")))
        self.assertIn("tyramin", fct.tags_for(self.rec(name_vi="Phó mát")))
        self.assertNotIn("tyramin", fct.tags_for(self.rec(name_vi="Đậu tương (đậu nành)")))
        self.assertNotIn("tyramin", fct.tags_for(self.rec(name_vi="Lạc chao dầu")))
        self.assertNotIn("tyramin", fct.tags_for(self.rec(name_vi="Muối")))
        self.assertIn("cafein", fct.tags_for(self.rec(name_vi="Cà phê bột")))
        self.assertIn("dau_nanh", fct.tags_for(self.rec(name_vi="Đậu phụ")))
        self.assertIn("co_con", fct.tags_for(self.rec(food_group=14, name_vi="Bia (cồn: 4,5 g)")))
        self.assertNotIn("co_con", fct.tags_for(self.rec(food_group=14, name_vi="Nước cam")))


@unittest.skipUnless(PDF.exists(), "run build.py first to download the PDF")
class RealPdf(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        import pymupdf
        cls.recs = {r["stt"]: r for r in fct.build_records(pymupdf.open(PDF))}

    def test_every_food_is_read_without_problems(self):
        self.assertEqual(sorted(self.recs), list(range(1, 527)))
        self.assertEqual([r["stt"] for r in self.recs.values() if r["problems"]], [])

    def test_avocado_page(self):
        r = self.recs[250]
        self.assertEqual((r["code"], r["name_vi"], r["name_en"]), ("5042", "Quả bơ vỏ xanh", "Avocado, green"))
        self.assertEqual((r["water_g"], r["energy_kcal"], r["protein_g"], r["fat_g"], r["carb_g"], r["fiber_g"]),
                         (85.4, 101, 1.9, 9.4, 2.3, 0.5))
        self.assertEqual((r["calcium_mg"], r["iron_mg"], r["potassium_mg"], r["sodium_mg"], r["vitamin_c_mg"]),
                         (60, 1.6, 351, 2, 17))
        self.assertIsNone(r["vitamin_k_ug"])  # in là "-"
        self.assertEqual(r["waste_pct"], 28.0)
        self.assertEqual(r["tags"], ["giau_kali"])

    def test_squid_page(self):
        r = self.recs[400]
        self.assertEqual((r["code"], r["name_vi"]), ("8040", "Mực tươi"))
        self.assertEqual((r["potassium_mg"], r["sodium_mg"], r["calcium_mg"], r["vitamin_k_ug"]), (273, 44, 14, 0))

    def test_names_from_both_index_encodings(self):
        by_code = {r["code"]: r for r in self.recs.values()}
        self.assertEqual(by_code["1001"]["name_vi"], "Gạo nếp cái")          # mục lục TCVN3
        self.assertEqual(by_code["14015"]["name_vi"], "Rượu vang trắng ngọt (cồn 10.2 g)")  # mục lục Unicode
        self.assertEqual(by_code["12026"]["name_vi"], "Mật ong")

    def test_names_wrapped_onto_a_second_index_line(self):
        by_code = {r["code"]: r for r in self.recs.values()}
        self.assertEqual(by_code["4106"]["name_vi"], "Trám xanh sống, trám trắng")
        self.assertEqual(by_code["4118"]["name_vi"], "Nhút (dưa muối từ mít non,lá đậu xanh non...)")
        self.assertEqual([r["code"] for r in self.recs.values() if r["name_vi"].count("(") != r["name_vi"].count(")")], [])


if __name__ == "__main__":
    unittest.main()
```

- [ ] **Step 2: Chạy, thấy hỏng**

Run: `python -m unittest discover -s scripts/fct -v`
Expected: lỗi `ModuleNotFoundError: No module named 'fct'`.

- [ ] **Step 3: Viết `scripts/fct/fct.py`**

```python
"""Đọc Bảng thành phần thực phẩm Việt Nam (Viện Dinh dưỡng, NXB Y học 2007).

Bản PDF trên FAO có 567 trang, mỗi thực phẩm một trang. Lớp chữ của nó có hai
cái bẫy, và cả file này tồn tại để né chúng mà không cần OCR hay AI:

- Tên tiếng Việt trên trang thực phẩm ra thành "G�o n�p m�y": font không có
  bảng mã, ký tự đã mất hẳn. Tên lấy từ trang MỤC LỤC của từng nhóm, nơi nó
  được in bằng mã TCVN3 ("G¹o nÕp c¸i") — mã này đổi ngược được.
- Đọc theo dòng thì số liệu trượt cột (bảng hai cột). Đọc theo TOẠ ĐỘ thì không:
  mỗi giá trị nằm cùng độ cao với nhãn của nó, trong cột "Hàm lượng".

Đã đối chiếu với ảnh trang (STT 250 Quả bơ, STT 400 Mực tươi): khớp từng số.
"""
import collections
import re

# TCVN3 (ABC) → Unicode. Chữ thường dùng font .VnTime, chữ hoa có dấu nằm ở
# 7 mã riêng. "−" (U+2212) và "μ" (U+03BC) là cách PDF này xuất ra 0xAD (ư)
# và 0xB5 (à).
_TCVN3_FROM = "¡¢£¤¥¦§¨©ª«¬­®µ¶·¸¹»¼½¾ÆÇÈÉÊËÌÎÏÐÑÒÓÔÕÖ×ØÜÝÞßáâãäåæçèéêëìíîïñòóôõö÷øùúûüýþ−μ"
_TCVN3_TO = "ĂÂÊÔƠƯĐăâêôơưđàảãáạằẳẵắặầẩẫấậèẻẽéẹềểễếệìỉĩíịòỏõóọồổỗốộờởỡớợùủũúụừửữứựỳỷỹýỵưà"
TCVN3 = dict(zip(_TCVN3_FROM, _TCVN3_TO))

# Ký tự chỉ có trong chữ TCVN3, không bao giờ có trong tiếng Việt Unicode.
_LEGACY_ONLY = set("¡¢£¤¥¦§¨©ª«¬®µ¶·¸¹»¼½¾ÆËÌÎÏÐÑÖ×ØÜÞßæçëîïñö÷øþ−μ­")

_CODE = re.compile(r"\d{4,5}")
_PAGE = re.compile(r"\d{1,3}")


def tcvn3(s):
    return "".join(TCVN3.get(c, c) for c in s)


def kind(s):
    """'tcvn3', 'unicode' hoặc 'ambiguous' (chỉ có chữ Latin-1 như á, ê — cả hai mã đều có)."""
    if any(c in _LEGACY_ONLY for c in s):
        return "tcvn3"
    if any(0x1EA0 <= ord(c) <= 0x1EF9 or c in "ơưđăƠƯĐĂ" for c in s):
        return "unicode"
    return "ambiguous"


def has_legacy(s):
    return any(c in _LEGACY_ONLY for c in s)


def rows(words, tol=3.5):
    """Gom các từ (x0, y0, x1, y1, text, …) thành hàng theo tâm y; mỗi hàng xếp theo x."""
    out = []
    for w in sorted(words, key=lambda w: ((w[1] + w[3]) / 2, w[0])):
        yc = (w[1] + w[3]) / 2
        if out and abs(out[-1][0] - yc) <= tol:
            out[-1][1].append(w)
        else:
            out.append([yc, [w]])
    return [sorted(ws, key=lambda w: w[0]) for _, ws in out]


def entries_in_row(toks):
    """Một hàng mục lục: '1001 1001 G¹o nÕp c¸i 1 1002 …' → [('1001', 'G¹o nÕp c¸i'), …].

    Mỗi mục là [mã 2000] mã 2007, tên, số trang. Trang mục lục có thể in một hoặc
    hai cột, nên một hàng có thể chứa nhiều mục. Số trang là 1–3 chữ số đứng cuối
    hàng hoặc ngay trước mã của mục sau — nhờ vậy "(80 g …)" trong tên không bị
    cắt nhầm thành số trang.
    """
    out, i = [], 0
    while i < len(toks):
        if not _CODE.fullmatch(toks[i]):
            i += 1
            continue
        codes = []
        while i < len(toks) and _CODE.fullmatch(toks[i]):
            codes.append(toks[i])
            i += 1
        name = []
        while i < len(toks):
            t = toks[i]
            if _PAGE.fullmatch(t) and (i + 1 == len(toks) or _CODE.fullmatch(toks[i + 1])):
                i += 1
                break
            name.append(t)
            i += 1
        if name:
            out.append((codes[-1], " ".join(name)))
    return out


def index_names(doc):
    """Mã 2007 → tên tiếng Việt, từ các trang mục lục (trang có chữ 'BTP')."""
    names = {}
    for page in doc:
        if "BTP" not in page.get_text():
            continue
        entries = []  # [code, name, x của chữ đầu tên]
        for r in rows(page.get_text("words")):
            toks = [w[4] for w in r]
            found = entries_in_row(toks)
            for code, name in found:
                j = max(k for k, t in enumerate(toks) if t == code)
                entries.append([code, name, r[j + 1][0]])
            # Tên dài xuống dòng ("Nhút (dưa muối từ" / "mít non,lá đậu xanh" / "non...)"):
            # hàng không có mã nối vào mục gần nhất cùng cột.
            if not found and entries and not any(_CODE.fullmatch(t) for t in toks):
                same_col = [e for e in entries if abs(e[2] - r[0][0]) < 40]
                if same_col:
                    same_col[-1][1] += " " + " ".join(toks)
        votes = collections.Counter(kind(s) for _, s, _ in entries)
        page_is_legacy = votes["tcvn3"] > votes["unicode"]
        for code, s, _ in entries:
            k = kind(s)
            names[code] = tcvn3(s) if k == "tcvn3" or (k == "ambiguous" and page_is_legacy) else s
    return names


# Trường → (đầu nhãn trong bảng trái, đơn vị in trong cột ĐV).
FIELDS = {
    "water_g": ("(Water", "g"),
    "energy_kcal": ("(Energy", "KCal"),
    "protein_g": ("Protein", "g"),
    "fat_g": ("(Fat)", "g"),
    "carb_g": ("(Carbohydrate)", "g"),
    "fiber_g": ("(Fiber)", "g"),
    "calcium_mg": ("(Calcium)", "mg"),
    "iron_mg": ("(Iron)", "mg"),
    "potassium_mg": ("(Potassium)", "mg"),
    "sodium_mg": ("(Sodium)", "mg"),
    "vitamin_c_mg": ("(Ascorbic", "mg"),
    "vitamin_k_ug": ("(Phylloquinone)", "µg"),
}


def _number(s):
    s = s.replace(",", ".")
    return float(s) if re.fullmatch(r"\d+(\.\d+)?", s) else None


def parse_food_page(page):
    """Một trang thực phẩm → dict, hoặc None nếu không phải trang thực phẩm (bìa, mục lục).

    'problems' liệt kê mọi chỗ không khớp kỳ vọng (thiếu nhãn, đơn vị lạ, ô không
    phải số); build.py dừng lại nếu có.
    """
    text = page.get_text()
    stt = re.search(r"STT:\s*(\d+)", text)
    if not stt:
        return None
    code = re.search(r"M\S*\s*s\S*:\s*(\d{4,5})", text)
    words = page.get_text("words")
    value_head = min((w for w in words if w[4] == "(Value)"), key=lambda w: w[0])
    unit_head = min((w for w in words if w[4] == "(Unit)"), key=lambda w: w[0])
    vx0, vx1 = value_head[0] - 8, value_head[2] + 8
    ux0, ux1 = unit_head[0] - 8, unit_head[2] + 8
    rec = {"stt": int(stt.group(1)), "code": code.group(1) if code else None,
           "name_en": name_en(page), "problems": []}
    waste = re.search(r"\(%\):\s*([\d.,]+)", text)
    rec["waste_pct"] = _number(waste.group(1)) if waste else None
    for field, (label, unit) in FIELDS.items():
        lab = [w for w in words if w[4].startswith(label) and w[0] < vx0 - 40]
        if not lab:
            rec[field] = None
            rec["problems"].append(f"no label for {field}")
            continue
        yc = (lab[0][1] + lab[0][3]) / 2
        same_row = [w for w in words if abs((w[1] + w[3]) / 2 - yc) < 4.5]
        val = [w[4] for w in same_row if vx0 <= (w[0] + w[2]) / 2 <= vx1]
        uni = [w[4] for w in same_row if ux0 <= (w[0] + w[2]) / 2 <= ux1]
        raw = val[0] if val else "-"
        rec[field] = _number(raw)
        if raw not in ("-", "") and rec[field] is None:
            rec["problems"].append(f"{field} is not a number: {raw!r}")
        if uni and uni[0].replace("μ", "µ") != unit:
            rec["problems"].append(f"{field} unit {uni[0]!r}, expected {unit}")
    return rec


def name_en(page):
    for r in rows(page.get_text("words"), tol=5):
        toks = [w[4] for w in r]
        if "(English):" in toks:
            s = " ".join(toks[toks.index("(English):") + 1:])
            return re.sub(r"\s*M\S*\s+s\S*:\s*\d+\s*$", "", s).strip() or None
    return None


# --- Nhóm tương tác thuốc–thực phẩm -----------------------------------------
# ponytail: ngưỡng tạm, theo 100 g phần ăn được — dược sĩ duyệt trước khi trợ lý
# dùng chúng để cảnh báo. monograph_terms là chữ cần tìm trong phần tương tác
# của chuyên luận (cho plan nối vào agent sau).
TAGS = {
    "giau_kali": ("Giàu kali", "kali ≥ 300 mg", ["kali"]),
    "giau_vitamin_k": ("Giàu vitamin K", "vitamin K ≥ 100 µg", ["vitamin k"]),
    "giau_natri": ("Nhiều muối (natri)", "natri ≥ 600 mg", ["natri", "muối"]),
    "giau_calci": ("Sữa / giàu calci", "nhóm 10 (sữa) hoặc calci ≥ 300 mg", ["calci", "sữa"]),
    "nhieu_chat_xo": ("Nhiều chất xơ", "chất xơ ≥ 3 g", ["chất xơ"]),
    "nhieu_chat_beo": ("Nhiều chất béo", "lipid ≥ 20 g", ["chất béo", "nhiều mỡ"]),
    "co_con": ("Có cồn", "nhóm 14 có cồn: bia, rượu", ["rượu", "ethanol", "alcol", "cồn"]),
    "buoi": ("Bưởi", "tên có 'bưởi' / grapefruit / pomelo", ["bưởi", "grapefruit"]),
    "cafein": ("Có cafein", "cà phê, chè, ca cao, sô-cô-la", ["cafein", "caffein", "cà phê"]),
    "tyramin": ("Lên men / ủ (tyramin)", "mắm, dưa muối, cà muối, phomat, tương, xì dầu, xúc xích, lạp xường",
                ["tyramin"]),
    "dau_nanh": ("Đậu nành", "đậu tương, đậu phụ, sữa đậu nành, tào phớ", ["đậu nành", "đậu tương"]),
}

_NAME_TAGS = {
    "buoi": (r"bưởi", r"grapefruit|pomelo"),
    "cafein": (r"cà phê|\bchè\b|\btrà\b|ca cao|sô ?cô ?la|socola", r"coffee|\btea\b|cocoa|chocolate"),
    # "tương" chỉ khi đứng đầu (Tương ngô) — "đậu tương" là hạt đậu. "muối" chỉ khi
    # không đứng đầu (Kiệu muối, Cà muối nén) — "Muối" đứng một mình là muối ăn.
    "tyramin": (r"mắm|phó mát|phô mai|pho mát|phomat|^tương (ngô|nếp|bần)|xì dầu|xúc xích|lạp x|dưa (cải|chua|góp|giá)|^\S.*\bmuối\b",
                r"pickled|bicled|fermented|cheese|sausage|fish sauce|shrimp sauce|soy sauce"),
    "dau_nanh": (r"đậu tương|đậu nành|đậu phụ|sữa đậu|tào phớ", r"\bsoy"),
}


def tags_for(rec):
    """Các nhóm tương tác của một thực phẩm, theo TAGS. Ô trống (None) không bao giờ gắn nhãn."""
    t = set()

    def at_least(field, limit):
        return rec.get(field) is not None and rec[field] >= limit

    if at_least("potassium_mg", 300):
        t.add("giau_kali")
    if at_least("vitamin_k_ug", 100):
        t.add("giau_vitamin_k")
    if at_least("sodium_mg", 600):
        t.add("giau_natri")
    if rec["food_group"] == 10 or at_least("calcium_mg", 300):
        t.add("giau_calci")
    if at_least("fiber_g", 3):
        t.add("nhieu_chat_xo")
    if at_least("fat_g", 20):
        t.add("nhieu_chat_beo")
    vi = (rec.get("name_vi") or "").lower()
    en = (rec.get("name_en") or "").lower()
    if rec["food_group"] == 14 and re.search(r"cồn|bia|rượu", vi):
        t.add("co_con")
    for tag, (vi_re, en_re) in _NAME_TAGS.items():
        if re.search(vi_re, vi) or re.search(en_re, en):
            t.add(tag)
    return sorted(t)


def build_records(doc):
    """Toàn bộ bảng → list dict đã có name_vi, food_group, tags; xếp theo STT."""
    names = index_names(doc)
    recs = []
    for page in doc:
        r = parse_food_page(page)
        if r is None:
            continue
        r["name_vi"] = names.get(r["code"])
        r["food_group"] = int(r["code"][:-3]) if r["code"] else None
        if r["name_vi"] is None:
            r["problems"].append("no Vietnamese name in the index")
        elif has_legacy(r["name_vi"]):
            r["problems"].append(f"name not fully decoded: {r['name_vi']!r}")
        r["tags"] = tags_for(r) if r["food_group"] else []
        recs.append(r)
    return sorted(recs, key=lambda r: r["stt"])
```

- [ ] **Step 4: Chạy lại**

Run: `python -m unittest discover -s scripts/fct -v`
Expected: các test `Tcvn3`, `IndexRows`, `Tags` OK; 5 test `RealPdf` **skipped** ("run build.py first") vì chưa có PDF — đúng.

- [ ] **Step 5: Commit**

```bash
git add scripts/fct/fct.py scripts/fct/test_fct.py
git commit -m "feat(food): đọc Bảng thành phần thực phẩm VN 2007 — tên từ mục lục TCVN3, số liệu theo toạ độ"
```

---

### Task 2: `build.py` — ra dữ liệu

**Files:** Create `scripts/fct/build.py`, `scripts/fct/.gitignore`; Generated `migrations/032_foods_data.sql`

- [ ] **Step 1: `scripts/fct/.gitignore`**

```
out/
node_modules/
__pycache__/
```

- [ ] **Step 2: `scripts/fct/build.py`**

```python
"""Bảng thành phần thực phẩm VN 2007 (PDF của FAO) → JSON + CSV + migrations/032_foods_data.sql.

    python -m pip install pymupdf
    python scripts/fct/build.py

Chạy lại bao nhiêu lần cũng ra cùng kết quả. PDF tải về scripts/fct/out/ (không
commit — 4.7 MB, bản quyền của Viện Dinh dưỡng).
"""
import csv
import json
import pathlib
import sys
import urllib.request

import pymupdf

import fct

HERE = pathlib.Path(__file__).resolve().parent
OUT = HERE / "out"
PDF_URL = "https://www.fao.org/fileadmin/templates/food_composition/documents/pdf/VTN_FCT_2007.pdf"
PDF = OUT / "VTN_FCT_2007.pdf"
SQL = HERE.parents[1] / "migrations" / "032_foods_data.sql"
COLUMNS = ["code", "stt", "food_group", "name_vi", "name_en", "waste_pct", *fct.FIELDS, "tags"]


def sql_value(v):
    if v is None:
        return "null"
    if isinstance(v, list):
        return "array[" + ", ".join(sql_value(x) for x in v) + "]::text[]" if v else "'{}'::text[]"
    if isinstance(v, (int, float)):
        return repr(int(v)) if float(v).is_integer() else repr(v)
    return "'" + str(v).replace("'", "''") + "'"


def write_sql(recs, path):
    lines = [
        "-- 032 · DỮ LIỆU cho bảng foods (chạy sau 032_foods.sql). SINH TỰ ĐỘNG bởi",
        "-- scripts/fct/build.py từ Bảng thành phần thực phẩm Việt Nam (Viện Dinh dưỡng,",
        "-- NXB Y học 2007). Đừng sửa tay — sửa fct.py rồi chạy lại build.py.",
        "-- Chạy lại được: on conflict cập nhật.",
        "",
        "insert into public.foods (" + ", ".join(COLUMNS) + ") values",
    ]
    rows = ["  (" + ", ".join(sql_value(r[c]) for c in COLUMNS) + ")" for r in recs]
    lines.append(",\n".join(rows))
    lines.append("on conflict (code) do update set " +
                 ", ".join(f"{c} = excluded.{c}" for c in COLUMNS if c != "code") + ";")
    lines.append("")
    lines.append(f"-- Kiểm tra: select count(*) from public.foods;  -- {len(recs)}")
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def main():
    OUT.mkdir(exist_ok=True)
    if not PDF.exists():
        print("downloading", PDF_URL)
        urllib.request.urlretrieve(PDF_URL, PDF)
    recs = fct.build_records(pymupdf.open(PDF))

    bad = [r for r in recs if r["problems"]]
    if bad:
        for r in bad[:20]:
            print(f"STT {r['stt']} ({r['code']}): {'; '.join(r['problems'])}", file=sys.stderr)
        sys.exit(f"{len(bad)} foods have problems — nothing written")
    if [r["stt"] for r in recs] != list(range(1, len(recs) + 1)):
        sys.exit("STT is not 1..n without gaps — a page was missed")
    if len({r["code"] for r in recs}) != len(recs):
        sys.exit("duplicate food codes")

    for r in recs:
        del r["problems"]
    (OUT / "foods.json").write_text(json.dumps(recs, ensure_ascii=False, indent=1), encoding="utf-8")
    # utf-8-sig: Excel mở thẳng ra đúng dấu tiếng Việt.
    with open(OUT / "foods.csv", "w", newline="", encoding="utf-8-sig") as f:
        w = csv.DictWriter(f, fieldnames=COLUMNS)
        w.writeheader()
        for r in recs:
            w.writerow({**r, "tags": " ".join(r["tags"])})
    write_sql(recs, SQL)

    filled = {k: sum(1 for r in recs if r[k] is not None) for k in fct.FIELDS}
    print(f"{len(recs)} foods → {OUT / 'foods.json'}, {OUT / 'foods.csv'}, {SQL}")
    print("non-empty:", ", ".join(f"{k} {v}" for k, v in filled.items()))
    tag_counts = {t: sum(1 for r in recs if t in r["tags"]) for t in fct.TAGS}
    print("tags:", ", ".join(f"{k} {v}" for k, v in tag_counts.items()))


if __name__ == "__main__":
    main()
```

- [ ] **Step 3: Chạy** (tải PDF 4.7 MB lần đầu)

Run: `python scripts/fct/build.py`
Expected (3 dòng cuối):
```
526 foods → …\scripts\fct\out\foods.json, …\foods.csv, …\migrations\032_foods_data.sql
non-empty: water_g 526, energy_kcal 526, protein_g 525, fat_g 451, carb_g 526, fiber_g 506, calcium_mg 479, iron_mg 427, potassium_mg 249, sodium_mg 249, vitamin_c_mg 426, vitamin_k_ug 161
tags: giau_kali 100, giau_vitamin_k 10, giau_natri 8, giau_calci 41, nhieu_chat_xo 72, nhieu_chat_beo 60, co_con 10, buoi 1, cafein 6, tyramin 29, dau_nanh 15
```
Trên Windows mà console báo lỗi encode tiếng Việt thì chạy với `PYTHONIOENCODING=utf-8`.

- [ ] **Step 4: Chạy lại test — giờ có PDF nên test trên PDF thật chạy**

Run: `python -m unittest discover -s scripts/fct -v`
Expected: `Ran 16 tests` … `OK` (không còn skipped).

- [ ] **Step 5: Mở `scripts/fct/out/foods.csv` bằng Excel, soát vài dòng với PDF** (cột `stt` = số trang trong phần thực phẩm; vd STT 250 Quả bơ vỏ xanh: kali 351, natri 2, calci 60, vitamin K trống).

- [ ] **Step 6: Commit** (PDF/JSON/CSV nằm trong `out/`, đã ignore; file SQL sinh ra thì commit)

```bash
git add scripts/fct/build.py scripts/fct/.gitignore migrations/032_foods_data.sql
git commit -m "feat(food): build.py sinh 032_foods_data.sql — 526 thực phẩm, nhóm tương tác thuốc–thực phẩm"
```

---

### Task 3: Migration `032_foods.sql` + test PGlite

**Files:** Create `migrations/032_foods.sql`, `scripts/fct/test032.mjs`

- [ ] **Step 1: `scripts/fct/test032.mjs`** (test trước)

```javascript
// Kiểm migrations/032 trên Postgres trong bộ nhớ (PGlite), không đụng Supabase.
//   cd scripts/fct && npm install --no-save @electric-sql/pglite@0.5.8 && node test032.mjs
import { PGlite } from '@electric-sql/pglite';
import { pg_trgm } from '@electric-sql/pglite/contrib/pg_trgm';
import { unaccent } from '@electric-sql/pglite/contrib/unaccent';
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';

const mig = f => readFileSync(new URL(`../../migrations/${f}`, import.meta.url), 'utf8');
const db = await PGlite.create({ extensions: { pg_trgm, unaccent } });

// Như Supabase: hai role, schema extensions, và mặc định cấp execute cho anon (025/032 phải tự thu lại).
await db.exec(`
  create schema if not exists extensions;
  create role anon nologin; create role authenticated nologin;
  grant usage on schema public, extensions to anon, authenticated;
  alter default privileges in schema public grant execute on functions to anon, authenticated;
  create extension if not exists pg_trgm with schema extensions;
  create extension if not exists unaccent with schema extensions;
  create or replace function public.f_unaccent(text) returns text
    language sql immutable parallel safe strict set search_path = ''
    as $$ select extensions.unaccent('extensions.unaccent'::regdictionary, $1) $$;`);

for (let i = 0; i < 2; i++) {          // chạy lại được
  await db.exec(mig('032_foods.sql'));
  await db.exec(mig('032_foods_data.sql'));
}

async function as(role, sql, params) {
  await db.exec(`begin; set local role ${role};`);
  try { return await db.query(sql, params); } finally { await db.exec('rollback;'); }
}
const find = async names => (await as('authenticated', 'select public.find_foods($1::text[]) j', [names])).rows[0].j;

assert.equal((await as('authenticated', 'select count(*)::int n from public.foods')).rows[0].n, 526);
assert.equal((await as('authenticated', 'select count(*)::int n from public.food_tags')).rows[0].n, 11);

const names = ['bưởi', 'Rau muống', 'rau muong', 'bia', 'phó mát', 'nước mắm', 'mật ong', 'xyz123', ' ', 'x'];
const res = await find(names);
for (const r of res) console.log(r.query.padEnd(12), r.match.padEnd(5), r.food?.name_vi ?? '', r.food ? JSON.stringify(r.food.tags) : '');
const by = Object.fromEntries(res.map(r => [r.query, r]));
assert.deepEqual(res.map(r => r.query), names.slice(0, -2), 'giữ thứ tự, bỏ tên rỗng / 1 ký tự');
assert.equal(by['bưởi'].food.name_vi, 'Bưởi');
assert.deepEqual(by['bưởi'].food.tags, ['buoi']);
assert.equal(by['Rau muống'].food.name_vi, 'Rau muống', 'đúng khoá thắng "Rau muống khô"');
assert.equal(by['rau muong'].food.name_vi, 'Rau muống', 'không dấu vẫn ra');
assert.ok(by['Rau muống'].food.tags.includes('giau_vitamin_k'));
assert.equal(by['bia'].food.name_vi, 'Bia (cồn: 4,5 g)');
assert.ok(by['bia'].food.tags.includes('co_con'));
assert.equal(by['phó mát'].food.name_vi, 'Phó mát');
assert.ok(by['phó mát'].food.tags.includes('tyramin'));
assert.ok(by['nước mắm'].food.name_vi.startsWith('Nước mắm'));
assert.equal(by['mật ong'].food.name_vi, 'Mật ong');
assert.equal(by['xyz123'].match, 'none');
assert.equal(by['xyz123'].food, null);
assert.deepEqual(Object.keys(by['bưởi'].food).sort(),
  ['calcium_mg', 'code', 'fat_g', 'fiber_g', 'name_en', 'name_vi', 'potassium_mg', 'sodium_mg', 'tags', 'vitamin_k_ug']);

// alias: thêm tay một tên gọi khác thì tìm theo tên đó cũng ra.
await db.exec(`update public.foods set aliases = array['phô mai'] where code = '10009'`);
assert.equal((await find(['phô mai']))[0].food.name_vi, 'Phó mát');

assert.deepEqual((await as('authenticated', 'select public.find_foods(null) j')).rows[0].j, []);
assert.deepEqual((await as('authenticated', "select public.find_foods('{}') j")).rows[0].j, []);
for (const f of ["public.find_foods(array['bưởi'])", "public.food_key('x')"])
  await assert.rejects(as('anon', `select ${f}`), /permission denied/, f);
await assert.rejects(as('anon', 'select count(*) from public.foods'), /permission denied/);

console.log('032 OK');
```

- [ ] **Step 2: Chạy, thấy hỏng**

```bash
cd scripts/fct
npm install --no-save @electric-sql/pglite@0.5.8
node test032.mjs
```
Expected: lỗi `ENOENT … migrations/032_foods.sql`.

- [ ] **Step 3: `migrations/032_foods.sql`**

```sql
-- 032 · Bảng thành phần thực phẩm Việt Nam (Viện Dinh dưỡng, NXB Y học 2007) cho trợ lý AI.
--
-- Hai bảng tra cứu, đọc công khai cho người đã đăng nhập (như commercial_drugs):
--   foods      526 thực phẩm, giá trị trên 100 g phần ăn được; null = bảng gốc ghi "-"
--              (chưa có số liệu), 0 = bảng gốc ghi 0. tags = nhóm tương tác thuốc–thực phẩm.
--   food_tags  nghĩa của từng tag + chữ cần tìm trong phần tương tác của chuyên luận.
-- RPC find_foods(names[]) — cùng khuôn với find_drugs (025/026).
--
-- Dữ liệu nằm ở 032_foods_data.sql (sinh bởi scripts/fct/build.py). Thứ tự chạy:
-- 025 (cần f_unaccent) → 032_foods.sql → 032_foods_data.sql. Cả hai chạy lại được.
--
-- ponytail: ngưỡng của tags là tạm (xem scripts/fct/fct.py TAGS) — dược sĩ duyệt
-- trước khi trợ lý dùng chúng để cảnh báo. Bảng gốc không có cà phê, chè dạng
-- đồ uống (chỉ có kẹo cà phê, bột ca cao) — bổ sung bằng tay ở plan nối agent.

create table if not exists public.foods (
  code         text primary key,            -- Mã số BTP 2007, vd 5042
  stt          integer not null unique,
  food_group   integer not null check (food_group between 1 and 14),
  name_vi      text not null,
  name_en      text,
  aliases      text[] not null default '{}', -- tên gọi khác, thêm bằng tay ("phô mai" cho Phó mát…)
  waste_pct    numeric,
  water_g      numeric,
  energy_kcal  numeric,
  protein_g    numeric,
  fat_g        numeric,
  carb_g       numeric,
  fiber_g      numeric,
  calcium_mg   numeric,
  iron_mg      numeric,
  potassium_mg numeric,
  sodium_mg    numeric,
  vitamin_c_mg numeric,
  vitamin_k_ug numeric,
  tags         text[] not null default '{}',
  source       text not null default 'Bảng thành phần thực phẩm Việt Nam, Viện Dinh dưỡng, NXB Y học 2007'
);

create table if not exists public.food_tags (
  tag             text primary key,
  label_vi        text not null,
  rule            text not null,
  monograph_terms text[] not null
);

insert into public.food_tags (tag, label_vi, rule, monograph_terms) values
  ('giau_kali',      'Giàu kali',             'kali ≥ 300 mg',                                   array['kali']),
  ('giau_vitamin_k', 'Giàu vitamin K',        'vitamin K ≥ 100 µg',                              array['vitamin k']),
  ('giau_natri',     'Nhiều muối (natri)',    'natri ≥ 600 mg',                                  array['natri', 'muối']),
  ('giau_calci',     'Sữa / giàu calci',      'nhóm 10 (sữa) hoặc calci ≥ 300 mg',               array['calci', 'sữa']),
  ('nhieu_chat_xo',  'Nhiều chất xơ',         'chất xơ ≥ 3 g',                                   array['chất xơ']),
  ('nhieu_chat_beo', 'Nhiều chất béo',        'lipid ≥ 20 g',                                    array['chất béo', 'nhiều mỡ']),
  ('co_con',         'Có cồn',                'nhóm 14 có cồn: bia, rượu',                       array['rượu', 'ethanol', 'alcol', 'cồn']),
  ('buoi',           'Bưởi',                  'tên có ''bưởi'' / grapefruit / pomelo',           array['bưởi', 'grapefruit']),
  ('cafein',         'Có cafein',             'cà phê, chè, ca cao, sô-cô-la',                   array['cafein', 'caffein', 'cà phê']),
  ('tyramin',        'Lên men / ủ (tyramin)', 'mắm, dưa muối, cà muối, phomat, tương, xì dầu, xúc xích, lạp xường', array['tyramin']),
  ('dau_nanh',       'Đậu nành',              'đậu tương, đậu phụ, sữa đậu nành, tào phớ',       array['đậu nành', 'đậu tương'])
on conflict (tag) do update set label_vi = excluded.label_vi, rule = excluded.rule,
  monograph_terms = excluded.monograph_terms;

alter table public.foods enable row level security;
alter table public.food_tags enable row level security;
drop policy if exists "foods read all" on public.foods;
create policy "foods read all" on public.foods for select to authenticated using (true);
drop policy if exists "food tags read all" on public.food_tags;
create policy "food tags read all" on public.food_tags for select to authenticated using (true);
grant select on public.foods, public.food_tags to authenticated;

-- Khoá tìm: bỏ dấu, chữ thường, bỏ phần trong ngoặc ("Bia (cồn: 4,5 g)" → "bia").
create or replace function public.food_key(text)
returns text
language sql immutable parallel safe strict
set search_path = ''
as $$ select btrim(regexp_replace(public.f_unaccent(lower($1)), '\([^()]*\)?', '', 'g')) $$;

create index if not exists foods_name_trgm on public.foods
  using gin (public.food_key(name_vi) extensions.gin_trgm_ops);

-- names → [{query, match: 'food' | 'none', food}], giữ thứ tự, bỏ tên rỗng / 1 ký tự.
-- Khớp đúng khoá (tên hoặc alias) trước; không có thì tên chứa trọn cụm từ hỏi
-- (word_similarity ≥ 0.6), ưu tiên tên ngắn — "bưởi" ra "Bưởi", "rau muống" ra
-- "Rau muống" chứ không ra "Rau muống khô".
create or replace function public.find_foods(names text[])
returns jsonb
language sql stable
security invoker
set search_path = public, extensions
as $$
  with q as (
    select btrim(n) as query, food_key(n) as k, ord
      from unnest(coalesce(names, '{}')) with ordinality as u(n, ord)
     where length(btrim(n)) >= 2
  )
  select coalesce(jsonb_agg(
           case when f.code is null
             then jsonb_build_object('query', q.query, 'match', 'none', 'food', null)
             else jsonb_build_object('query', q.query, 'match', 'food', 'food', jsonb_build_object(
               'code', f.code, 'name_vi', f.name_vi, 'name_en', f.name_en, 'tags', f.tags,
               'potassium_mg', f.potassium_mg, 'sodium_mg', f.sodium_mg, 'calcium_mg', f.calcium_mg,
               'vitamin_k_ug', f.vitamin_k_ug, 'fat_g', f.fat_g, 'fiber_g', f.fiber_g))
           end order by q.ord), '[]'::jsonb)
    from q
    left join lateral (
      select fo.*
        from foods fo
       where food_key(fo.name_vi) = q.k
          or q.k = any (select food_key(a) from unnest(fo.aliases) a)
          or word_similarity(q.k, food_key(fo.name_vi)) >= 0.6
       order by (food_key(fo.name_vi) = q.k or q.k = any (select food_key(a) from unnest(fo.aliases) a)) desc,
                word_similarity(q.k, food_key(fo.name_vi)) desc,
                length(fo.name_vi), fo.stt
       limit 1
    ) f on true
$$;

revoke execute on function public.find_foods(text[]) from public, anon;
grant  execute on function public.find_foods(text[]) to authenticated;
revoke execute on function public.food_key(text) from public, anon;
grant  execute on function public.food_key(text) to authenticated;

-- Kiểm tra (sau khi chạy 032_foods_data.sql):
--   select count(*) from public.foods;                                   -- 526
--   select public.find_foods(array['bưởi', 'rau muống', 'bia', 'xyz']);  -- Bưởi, Rau muống, Bia (cồn: 4,5 g), none
--   select tag, count(*) from public.foods, unnest(tags) tag group by 1 order by 2 desc;
```

- [ ] **Step 4: Chạy lại** (vẫn trong `scripts/fct`)

Run: `node test032.mjs`
Expected:
```
bưởi         food  Bưởi ["buoi"]
Rau muống    food  Rau muống ["giau_kali","giau_vitamin_k"]
rau muong    food  Rau muống ["giau_kali","giau_vitamin_k"]
bia          food  Bia (cồn: 4,5 g) ["co_con"]
phó mát      food  Phó mát ["giau_calci","giau_natri","nhieu_chat_beo","tyramin"]
nước mắm     food  Nước mắm cá ["giau_natri","tyramin"]
mật ong      food  Mật ong []
xyz123       none
032 OK
```

- [ ] **Step 5: Commit** (`node_modules/` đã ignore)

```bash
cd ../..
git add migrations/032_foods.sql scripts/fct/test032.mjs
git commit -m "feat(db): 032 — bảng foods, food_tags, find_foods() cho trợ lý AI"
```

---

### Task 4: Tài liệu, đẩy lên

**Files:** Modify `CLAUDE.md` (bảng Migration)

- [ ] **Step 1: CLAUDE.md** — ngay sau dòng bắt đầu bằng `| 031 |`, thêm:

```
| 032 | **Chưa chạy.** Bảng thành phần thực phẩm VN 2007 cho trợ lý AI: `foods` (526 món, giá trị /100 g phần ăn được, `tags` = nhóm tương tác thuốc–thực phẩm), `food_tags`, RPC `find_foods(names[])` (security invoker, chỉ `authenticated`). Chạy `032_foods.sql` rồi `032_foods_data.sql`, sau 025 (cần `f_unaccent`). File data **sinh bởi `scripts/fct/build.py`** — đừng sửa tay. Ngưỡng tag là tạm, chờ dược sĩ duyệt |
```

- [ ] **Step 2: Commit**

```bash
git add CLAUDE.md
git commit -m "docs: 032 trong bảng migration"
```

- [ ] **Step 3: Hỏi Khoa trước khi push.** Rồi:

```bash
git push -u mobile feat/vn-food-data
gh pr create --repo drfamilyoi/drfamilyoi-mobile --base dev --head feat/vn-food-data --title "feat(food): Bảng thành phần thực phẩm VN 2007 → foods + find_foods (032)" --body "Đọc PDF của FAO bằng PyMuPDF — tên từ mục lục TCVN3, số liệu theo toạ độ, không OCR/AI. 526 món, tags nhóm tương tác thuốc–thực phẩm (ngưỡng tạm, chờ dược sĩ duyệt). Test: unittest 16 OK, PGlite 032 OK. Plan: docs/superpowers/plans/2026-10-02-vn-food-data.md. Chưa chạy trên Supabase.

🤖 Generated with [Claude Code](https://claude.com/claude-code)"
```

---

### Task 5: Chạy trên Supabase (người có quyền SQL editor)

- [ ] **Step 1:** SQL editor → dán và chạy **`migrations/032_foods.sql`**, rồi **`migrations/032_foods_data.sql`** (≈80 KB, một câu insert).
- [ ] **Step 2:** Chạy 3 câu kiểm tra ở cuối `032_foods.sql`. Expected: `526`; `find_foods` ra Bưởi / Rau muống / Bia (cồn: 4,5 g) / `none`; bảng đếm tag như ở Task 2 Step 3.
- [ ] **Step 3:** Đổi dòng 032 trong CLAUDE.md thành `**Đã chạy <ngày>.**`, commit.

---

## Sau plan này (không làm ở đây)

1. **Nối agent:** tool `find_foods` trong `AgentLoop` (BE), lưới cảnh báo thực phẩm trong `Verifier` — tag của món đã tra mà `food_tags.monograph_terms` có trong phần tương tác của chuyên luận đã tra → CAUTION + dòng ⚠ cố định; bổ sung tay cà phê, chè, nước bưởi, aliases ("phô mai"…); ca eval.
2. **Dược sĩ duyệt** ngưỡng tag + danh sách món tyramin.
3. **DDID** (thảo dược, CC BY 4.0 theo bài báo) — server `bddg.hznu.edu.cn` ngày 02/10 từ chối kết nối; tải CSV bằng trình duyệt, xác nhận license trong file.
