"""python -m unittest discover -s scripts/foods -v"""
import json
import tempfile
import unittest
from pathlib import Path

import foods

OUT = Path(__file__).parent / "out"


def raw(**kw):
    base = {"code": "5001", "name_vi": "Bưởi, tươi", "name_en": "Pomelo, raw", "category": "Quả chín",
            "energy": 30, "nutrition": []}
    return {**base, **kw}


def nut(key, value, unit):
    return {"key": key, "value": value, "unit": unit}


def rec(**kw):
    base = {"food_group": 4, "name_vi": "", "name_en": "", **{f: None for f in foods.FIELDS}}
    return {**base, **kw}


class Normalize(unittest.TestCase):
    def test_columns(self):
        r = foods.normalize(raw(nutrition=[nut("k", 150, "mg"), nut("vit-k-phylloquinone", 0.5, "mcg"),
                                           nut("na", None, "mg")]))
        self.assertEqual((r["code"], r["food_group"], r["name_vi"]), ("5001", 5, "Bưởi, tươi"))
        self.assertEqual((r["energy_kcal"], r["potassium_mg"], r["vitamin_k_ug"]), (30.0, 150.0, 0.5))
        self.assertIsNone(r["sodium_mg"], "value null = chưa có số liệu")
        self.assertIsNone(r["fiber_g"], "không có key = chưa có số liệu")

    def test_whitespace_and_empty_english(self):
        r = foods.normalize(raw(name_vi=" Rau muống,  tươi ", name_en=""))
        self.assertEqual(r["name_vi"], "Rau muống, tươi")
        self.assertIsNone(r["name_en"])

    def test_group_from_category_not_code(self):
        self.assertEqual(foods.normalize(raw(code="1007014", category="Ngũ cốc và sản phẩm chế biến"))["food_group"], 1)
        self.assertEqual(foods.normalize(raw(category="Thức ăn truyền thống"))["food_group"], 15)
        with self.assertRaises(KeyError):
            foods.normalize(raw(category="Nhóm lạ"))

    def test_wrong_unit_stops(self):
        with self.assertRaises(ValueError):
            foods.normalize(raw(nutrition=[nut("k", 1.5, "g")]))


class Tags(unittest.TestCase):
    def test_thresholds(self):
        self.assertEqual(foods.tags_for(rec(potassium_mg=476, vitamin_k_ug=120)), ["giau_kali", "giau_vitamin_k"])
        self.assertEqual(foods.tags_for(rec(potassium_mg=299)), [])
        self.assertEqual(foods.tags_for(rec()), [], "ô trống không gắn nhãn")
        self.assertEqual(foods.tags_for(rec(food_group=10, name_vi="Sữa bò tươi")), ["giau_calci"])

    def test_names(self):
        self.assertIn("buoi", foods.tags_for(rec(name_vi="Bưởi, tươi")))
        self.assertIn("buoi", foods.tags_for(rec(name_vi="Nước ép bưởi", name_en="Grapefruit juice, white, raw")))
        self.assertIn("tyramin", foods.tags_for(rec(name_vi="Dưa cải bẹ")))
        self.assertIn("tyramin", foods.tags_for(rec(name_vi="Kiệu, muối")))
        self.assertIn("tyramin", foods.tags_for(rec(name_vi="Cà pháo, muối nén")))
        self.assertIn("tyramin", foods.tags_for(rec(name_vi="Tương nếp")))
        self.assertIn("tyramin", foods.tags_for(rec(name_vi="Phó mát")))
        self.assertNotIn("tyramin", foods.tags_for(rec(name_vi="Dưa hấu, tươi")))
        self.assertNotIn("tyramin", foods.tags_for(rec(name_vi="Đậu tương, đậu nành, hạt khô")))
        self.assertNotIn("tyramin", foods.tags_for(rec(name_vi="Muối")))
        self.assertNotIn("tyramin", foods.tags_for(rec(name_vi="Muối vừng")))
        self.assertIn("cafein", foods.tags_for(rec(name_vi="Cà phê sữa hòa tan")))
        self.assertIn("cafein", foods.tags_for(rec(name_vi="Trà túi lọc")))
        self.assertNotIn("cafein", foods.tags_for(rec(name_vi="Chè đỗ đen")), "chè ở đây là món ngọt")
        self.assertIn("dau_nanh", foods.tags_for(rec(name_vi="Đậu phụ, sống")))
        self.assertIn("co_con", foods.tags_for(rec(food_group=14, name_vi="Bia (cồn: 4,5 g)")))
        self.assertNotIn("co_con", foods.tags_for(rec(food_group=14, name_vi="Nước cam tươi")))


class Usda(unittest.TestCase):
    def test_fills_only_empty_gap_fields(self):
        r = rec(potassium_mg=100.0, sodium_mg=None, vitamin_k_ug=None, fiber_g=None)
        foods.apply_usda(r, 168462, "Spinach, raw",
                        {"potassium_mg": 558, "sodium_mg": 79, "vitamin_k_ug": 482.9, "fiber_g": 2.2})
        self.assertEqual(r["potassium_mg"], 100.0, "không đè số của Viện")
        self.assertEqual((r["sodium_mg"], r["vitamin_k_ug"]), (79, 482.9))
        self.assertIsNone(r["fiber_g"], "chỉ lấp kali / natri / vitamin K")
        self.assertEqual(r["usda_fields"], ["sodium_mg", "vitamin_k_ug"])
        self.assertEqual((r["usda_fdc_id"], r["usda_description"]), (168462, "Spinach, raw"))

    def test_nothing_to_fill(self):
        r = rec(potassium_mg=1.0, sodium_mg=1.0, vitamin_k_ug=1.0)
        foods.apply_usda(r, 1, "X", {"potassium_mg": 9})
        self.assertEqual((r["usda_fdc_id"], r["usda_description"], r["usda_fields"]), (None, None, []))

    def test_extra_row(self):
        r = foods.usda_row("US171890", "Cà phê đen (pha)", 14, 171890, "Beverages, coffee, brewed",
                           {"potassium_mg": 49, "energy_kcal": 1}, ["cà phê"])
        self.assertEqual((r["code"], r["source"], r["aliases"]), ("US171890", foods.SOURCE_USDA, ["cà phê"]))
        self.assertEqual(r["usda_fields"], ["energy_kcal", "potassium_mg"])
        self.assertIsNone(r["sodium_mg"])

    def test_citation(self):
        r = rec(code="5001", name_vi="Bưởi, tươi", potassium_mg=150.0, source=foods.SOURCE_VDD)
        foods.apply_usda(r, 167754, "Pummelo, raw", {"potassium_mg": 216, "vitamin_k_ug": 0, "sodium_mg": 1})
        self.assertEqual(foods.citation(r),
                         'Viện Dinh dưỡng Quốc gia — Bưởi, tươi (mã 5001); natri, vitamin K: '
                         'USDA FoodData Central SR Legacy #167754 "Pummelo, raw" (món tương ứng, Viện chưa có số liệu)')
        plain = rec(code="13023", name_vi="Mật ong", source=foods.SOURCE_VDD, usda_fields=[], usda_fdc_id=None,
                    usda_description=None)
        self.assertEqual(foods.citation(plain), "Viện Dinh dưỡng Quốc gia — Mật ong (mã 13023)")
        extra = foods.usda_row("US171890", "Cà phê đen (pha)", 14, 171890, "Beverages, coffee, brewed", {})
        self.assertEqual(foods.citation(extra), 'USDA FoodData Central SR Legacy #171890 "Beverages, coffee, brewed" '
                                                "(Viện Dinh dưỡng không có món này; tên Việt do nhóm đặt)")

    def test_needs_gap_fill(self):
        self.assertTrue(foods.needs_gap_fill(rec(food_group=4)))
        self.assertFalse(foods.needs_gap_fill(rec(food_group=13)), "gia vị không đem đi ghép")
        self.assertFalse(foods.needs_gap_fill(rec(food_group=4, potassium_mg=1, sodium_mg=1, vitamin_k_ug=1)))


class Sql(unittest.TestCase):
    def test_values(self):
        self.assertEqual(foods.sql_value(None), "null")
        self.assertEqual(foods.sql_value(74.0), "74")
        self.assertEqual(foods.sql_value(0.0), "0")
        self.assertEqual(foods.sql_value(111.33), "111.33")
        self.assertEqual(foods.sql_value(0.0000004), "0")
        self.assertEqual(foods.sql_value(171890), "171890")
        self.assertEqual(foods.sql_value("Milk goat's whole"), "'Milk goat''s whole'")
        self.assertEqual(foods.sql_value([]), "'{}'::text[]")
        self.assertEqual(foods.sql_value(["a", "b'c"]), "array['a', 'b''c']")

    def test_upsert(self):
        r = {c: None for c in foods.COLUMNS}
        r.update(code="1", food_group=1, name_vi="Gạo", aliases=[], tags=[], usda_fields=[], source="x")
        s = foods.to_sql([r])
        self.assertTrue(s.startswith("insert into public.foods (code, food_group,"))
        self.assertIn("on conflict (code) do update set food_group = excluded.food_group", s)
        self.assertNotIn("code = excluded.code", s)


class LoadVdd(unittest.TestCase):
    def test_pages_in_order_and_duplicates(self):
        with tempfile.TemporaryDirectory() as d:
            for page, codes in ((2, ["2"]), (10, ["10"]), (1, ["1"])):
                Path(d, f"page_{page}.json").write_text(
                    json.dumps({"data": [raw(code=c) for c in codes], "total": 3}), encoding="utf-8")
            self.assertEqual([r["code"] for r in foods.load_vdd(d)], ["1", "2", "10"])
            Path(d, "page_11.json").write_text(json.dumps({"data": [raw(code="1")]}), encoding="utf-8")
            with self.assertRaises(ValueError):
                foods.load_vdd(d)

    def test_missing(self):
        with tempfile.TemporaryDirectory() as d, self.assertRaises(FileNotFoundError):
            foods.load_vdd(d)


@unittest.skipUnless((OUT / "vdd").exists(), "chưa chạy fetch.py")
class RealData(unittest.TestCase):
    def test_all_rows_normalize(self):
        recs = foods.load_vdd(OUT / "vdd")
        self.assertGreaterEqual(len(recs), 850)
        by = {r["name_vi"]: r for r in recs}
        self.assertEqual(by["Sữa bò tươi"]["food_group"], 10)
        self.assertIn("giau_vitamin_k", foods.tags_for(by["Rau muống, tươi"]))


if __name__ == "__main__":
    unittest.main()
