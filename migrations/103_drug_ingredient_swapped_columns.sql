-- 103 · Hoạt chất ghi nhầm cột trong commercial_drugs (bản dump DAV của 041).
--
-- VÌ SAO CẦN
-- Chọn "Warfarin 1" trong dược thư ở S19 rồi thêm Aspirin: /ai/medication-check báo
-- "Không thấy xung đột", S24 ghi "Warfarin 1 · chưa kiểm" — cặp vka-nsaid của 044 không
-- bao giờ chạy. Gõ tay "Warfarin" thì S23 báo "Mức độ cao".
-- Không phải do muối: find_drugs đã khớp "Warfarin natri" → Warfarin từ 026
-- (word_similarity, xem "Warfarin 4"). Lỗi ở dữ liệu: dòng Warfarin 1/2/5 có
-- hoat_chat_chinh = '1mg', ham_luong = 'Warfarin natri' — DAV ghi đổi chỗ hai cột, và
-- find_drugs chỉ tách hoat_chat_chinh.
--
-- Đếm trên live ngày 09/11/2026 (55 005 thuốc):
--   · 229 dòng hoat_chat_chinh chỉ là hàm lượng ("1mg", "80mg/100ml", "3MIU",
--     "4200 đơn vị USP"), tên nằm ở ham_luong (Warfarin 1/2/5, Verapamil, Lisinopril,
--     Itraconazol, Tobramycin, Fenofibrat…) → đổi chỗ hai cột.
--   · 196 dòng hoat_chat_chinh rỗng hoặc "--", ham_luong ghi cả tên lẫn hàm lượng
--     (Lovenox = enoxaparin, Natrixam, Mebines…) → chép ham_luong sang, giữ nguyên
--     ham_luong. ingredient_parts (026) tự bỏ phần hàm lượng.
--   Tổng 425 dòng; 337 trong số đó ra chuyên luận sau khi sửa (trước đó 0).
-- Sửa dữ liệu, không sửa find_drugs: dược thư S19 (053/056) cũng đọc hoat_chat_chinh —
-- tìm theo hoạt chất "warfarin" không ra Warfarin 1, và chi tiết ghi "Hoạt chất: 1mg".
--
-- "Chỉ là hàm lượng": bỏ dấu, bỏ mọi thứ không phải chữ, bỏ các từ đơn vị — không còn
-- gì. ham_luong cũng chỉ là hàm lượng (hoặc "--") thì không đụng tới.
--
-- HỆ QUẢ CHO CODE
-- Không đổi hàm nào, không cần deploy BE hay cài app mới. Nạp lại bản dump DAV (như
-- 041) thì chạy lại file này.
--
-- Chạy sau 041 + 053. Chạy lại được: lần hai sửa 0 dòng.

begin;

with k as (
  select id,
         btrim(regexp_replace(regexp_replace(public.f_unaccent(lower(coalesce(hoat_chat_chinh, ''))),
                 '[^a-z]+', ' ', 'g'),
               '\m(mg|g|mcg|ug|ml|l|dl|iu|miu|ui|don|vi|usp|unit|units|kl|tt|gam|mci)\M', '', 'g')) = '' as h_strength,
         btrim(regexp_replace(regexp_replace(public.f_unaccent(lower(coalesce(ham_luong, ''))),
                 '[^a-z]+', ' ', 'g'),
               '\m(mg|g|mcg|ug|ml|l|dl|iu|miu|ui|don|vi|usp|unit|units|kl|tt|gam|mci)\M', '', 'g')) = '' as l_strength
    from public.commercial_drugs
)
update public.commercial_drugs d
   set hoat_chat_chinh = d.ham_luong,
       ham_luong = case when d.hoat_chat_chinh ~ '\d' then d.hoat_chat_chinh else d.ham_luong end
  from k
 where k.id = d.id
   and k.h_strength
   and not k.l_strength;

commit;

-- ---------------------------------------------------------------------------
-- Kiểm tra.
--
-- 1. Warfarin 1 ra hoạt chất (trước đó: monographs rỗng):
--   set search_path = public, extensions;
--   select i->>'query' q, i->'product'->>'hoat_chat_chinh' hc,
--          (select string_agg(x->>'active_ingredient_name', ' | ')
--             from jsonb_array_elements(i->'monographs') x) monographs
--     from jsonb_array_elements(public.find_drugs(array['Warfarin 1', 'Lovenox', 'Warfarin 4'])) i;
--   → Warfarin 1: Warfarin natri, Warfarin
--     Lovenox:    Enoxaparin natri …, Enoxaparin
--     Warfarin 4: không đổi, Warfarin
--
-- 2. Không còn dòng nào hoạt chất rỗng/chỉ hàm lượng mà ham_luong có tên → 0.
--   Chạy lại phần `with k … update` ở trên trong begin/rollback: "UPDATE 0".
