-- 026 · find_drugs khớp tên hoạt chất theo khoá chính tả (Amoxicillin = Amoxicilin).
--
-- VÌ SAO CẦN
-- Chạy thử trợ lý AI trên dữ liệu thật, 025 hỏng đúng chỗ kiểm dị ứng cần nhất:
--   · find_drugs(['Augmentin'])   → thuốc Augmentin 1g, monographs = [] — trợ lý không
--     biết Augmentin có amoxicilin, người dị ứng penicilin không được cảnh báo.
--   · find_drugs(['Amoxicillin']) → chuyên luận "Amoxicillin + acid clavunanic" chứ
--     không phải "Amoxicilin".
-- commercial_drugs.monograph_id rỗng ở mọi dòng, nên hoạt chất của một thuốc chỉ có
-- được bằng cách tách hoat_chat_chinh. Thuốc viết kiểu quốc tế ("Amoxicillin (dưới dạng
-- Amoxicillin trihydrate) 875mg"), chuyên luận viết kiểu Dược thư ("Amoxicilin"):
-- trigram cho 0.5–0.8, dưới ngưỡng 0.8 của 025.
--
-- CÁCH KHỚP MỚI (số liệu: 1194 chuyên luận, 54 387 thuốc, đọc ngày 30/09/2026)
-- drug_key(): bỏ dấu, chữ thường, ph→f, y→i, chl→cl, gộp chữ lặp; rồi potassium/
--   sodium/magnesium → kali/natri/magnesi. "Amoxycillin", "Amoxicillin", "Amoxicilin"
--   cùng một khoá. Phần đầu giống Verifier.key bên BE; phần thêm đều có số liệu:
--     y→i      trên 1194 chuyên luận chỉ thêm 3 cặp trùng khoá, cả 3 cùng một chất
--              (peroxyd/peroxid, acidophylus/acidophilus); nối thêm 236 thành phần
--              thuốc, đều đúng (acyclovir → Aciclovir, gentamicin → Gentamycin…).
--     chl→cl   Dược thư viết "clor": nối thêm 1108 thành phần, đều đúng
--              (metformin hydrochloride, chlorpheniramine…).
--     muối     "Clavulanat potassium" → Kali clavulanat. KHÔNG có calcium→calci: có
--              chuyên luận "Calci" trơn, nó sẽ nuốt "pitavastatin calcium",
--              "calcium folinate".
-- ingredient_parts(hoat_chat_chinh): bỏ ngoặc (lồng một tầng, ngoặc không đóng, ngoặc
--   dính chữ), tách theo ; , + / & : và " và ", bỏ hàm lượng (từ con số đầu một từ).
--   Thêm cụm đầu của mỗi "(dưới dạng …)" — dạng muối của chính hoạt chất đó, chỗ duy
--   nhất nhiều thuốc ghi "Kali clavulanat", "Cefpodoxim proxetil".
-- match_monographs(terms): mỗi tên → một chuyên luận:
--   1. khoá bằng khoá tên chuyên luận (bỏ ngoặc và dấu *), hoặc khoá tên trong ngoặc
--      ("Thiamin (Vitamin B1)" nhận "vitamin b1"). Trùng khoá thì tên ngắn nhất.
--   2. không thì word_similarity(khoá chuyên luận, khoá tên) ≥ 0.85 — tên chuyên luận
--      nằm trong tên thành phần: muối, đuôi -e ("losartan kali", "omeprazole").
--      Ngưỡng từ dữ liệu: ≥ 0.85 gần như chỉ còn muối và cách viết quốc tế;
--      0.80–0.85 đã lẫn cặp sai (acid folinic → Acid folic, isotretinoin →
--      Tretinoin); dưới 0.80 sai nhiều (vitamin b12 → vitamin B6, glucosamin sulfat
--      → Sắt (II) sulfat).
--   Tính khoá 1194 chuyên luận một lần cho cả lượt gọi.
-- find_drugs(): tên hỏi trùng khoá một chuyên luận → ingredient, thắng cả thuốc trùng
--   tên. Không thì như 025, trừ một chỗ: ingredient và product so bằng
--   strict_word_similarity (cả từ), để "Amoxcilin" (gõ sai) không thua "Clamoxcilin"
--   chỉ vì chuỗi đó nằm lọt trong tên thuốc. Hoạt chất của thuốc = monograph_id +
--   match_monographs(ingredient_parts(hoat_chat_chinh)).
--
-- Không đổi: hình dạng kết quả, security invoker, chỉ authenticated gọi được,
-- monograph_names(), index của 025 (vẫn là bộ lọc ứng viên).
--
-- HỆ QUẢ CHO CODE
-- Không cần deploy lại BE. Chưa chạy file này thì phần kiểm dị ứng của trợ lý không
-- thấy hoạt chất của thuốc biệt dược (Augmentin, Klamentin…).
--
-- Chạy SAU 025, trong Supabase SQL editor. Chạy lại được.

begin;

create or replace function public.drug_key(text)
returns text
language sql immutable parallel safe strict
set search_path = ''
as $$
  select regexp_replace(regexp_replace(regexp_replace(
           regexp_replace(replace(replace(replace(public.f_unaccent(lower($1)), 'ph', 'f'), 'y', 'i'), 'chl', 'cl'),
                          '([[:alpha:]])\1+', '\1', 'g'),
           '\mpotasium\M', 'kali', 'g'), '\msodium\M', 'natri', 'g'), '\mmagnesium\M', 'magnesi', 'g')
$$;

-- hoat_chat_chinh → các tên thành phần, đã qua drug_key.
create or replace function public.ingredient_parts(hoat_chat text)
returns setof text
language sql immutable parallel safe strict
set search_path = public
as $$
  with s as (select drug_key(hoat_chat) as s)
  select distinct part from (
    select btrim(regexp_replace(regexp_replace(x, '\(.*$|\)', '', 'g'), '(^|\s)\d.*$', '')) as part
      from s, regexp_split_to_table(
                regexp_replace(regexp_replace(s.s, '\([^()]*\)', ' ', 'g'), '\([^()]*\)', ' ', 'g'),
                '\s*(?:[;,+/&:]|\sva\s)\s*') as x
    union all
    -- "(dưới dạng Kali clavulanat)": dạng muối của chính hoạt chất đứng trước ngoặc.
    -- Chỉ lấy cụm đầu — sau "&", "kết hợp", "tương đương" là tá dược hoặc lặp lại.
    select btrim(regexp_replace(regexp_replace(a[1], '(&|;|,|:|\sva\s|\sket hop|\stuong).*$', ''), '(^|\s)\d.*$', ''))
      from s, regexp_matches(s.s, '\(\s*duoi dang\s+([^()]*)', 'g') as a
  ) p
  where length(part) >= 3
$$;

-- Mỗi tên → chuyên luận khớp nhất (bỏ qua tên không khớp gì).
create or replace function public.match_monographs(terms text[])
returns table (term text, monograph_id uuid, exact boolean)
language sql stable
security invoker
set search_path = public, extensions
as $$
  with names as materialized (
    select m.id, m.active_ingredient_name as full_name, true as base,
           btrim(drug_key(regexp_replace(m.active_ingredient_name, '\([^()]*\)|\*', '', 'g'))) as k
      from clinical_monographs m
    union all
    select m.id, m.active_ingredient_name, false, btrim(drug_key(a[1]))
      from clinical_monographs m, regexp_matches(m.active_ingredient_name, '\(([^()]*)\)', 'g') as a
  ),
  t as (
    select distinct w, btrim(drug_key(w)) as k from unnest(terms) as u(w)
  )
  select t.w, h.id, h.exact
    from t
    cross join lateral (
      select n.id, n.k = t.k as exact
        from names n
       where n.k = t.k
          or (n.base and length(n.k) >= 4 and word_similarity(n.k, t.k) >= 0.85)
       order by n.k = t.k desc, word_similarity(n.k, t.k) desc, n.base desc, length(n.k) desc,
                length(n.full_name), n.id
       limit 1) h
   where length(t.k) >= 3
$$;

create or replace function public.find_drugs(names text[])
returns jsonb
language sql stable
security invoker
set search_path = public, extensions
as $$
  with q as (
    select btrim(n) as query, f_unaccent(lower(btrim(n))) as k, ord
      from unnest(names) with ordinality as t(n, ord)
     where length(btrim(n)) >= 2
  ),
  prod as (
    select q.ord, d.*
      from q
      cross join lateral (
        select d.*, strict_word_similarity(q.k, f_unaccent(lower(d.ten_thuoc))) as score
          from commercial_drugs d
         where q.k <% f_unaccent(lower(d.ten_thuoc))
         order by word_similarity(q.k, f_unaccent(lower(d.ten_thuoc))) desc,
                  coalesce(d.is_da_rut_so_dang_ky, false), coalesce(d.is_het_han, false),
                  length(d.ten_thuoc)
         limit 1) d
  ),
  parts as (
    select p.ord, x.part from prod p, ingredient_parts(p.hoat_chat_chinh) as x(part)
  ),
  hits as materialized (
    select * from match_monographs(array(select query from q union select part from parts))
  )
  select coalesce(jsonb_agg(
    case
      when ing.id is not null and (ing.exact or ing.score >= coalesce(prod.score, 0)) then
        jsonb_build_object('query', q.query, 'match', 'ingredient', 'product', null,
          'monographs', (select jsonb_agg(to_jsonb(m) - 'created_at')
                           from clinical_monographs m where m.id = ing.id))
      when prod.id is not null then
        jsonb_build_object('query', q.query, 'match', 'product',
          'product', jsonb_build_object(
            'id', prod.id,
            'ten_thuoc', prod.ten_thuoc,
            'hoat_chat_chinh', prod.hoat_chat_chinh,
            'ham_luong', prod.ham_luong,
            'dang_bao_che', prod.dang_bao_che,
            'so_dang_ky', prod.so_dang_ky,
            'is_da_rut_so_dang_ky', coalesce(prod.is_da_rut_so_dang_ky, false),
            'is_het_han', coalesce(prod.is_het_han, false)),
          'monographs', coalesce((
            select jsonb_agg(to_jsonb(m) - 'created_at' order by m.active_ingredient_name)
              from clinical_monographs m
             where m.id = prod.monograph_id
                or m.id in (select h.monograph_id from parts pt join hits h on h.term = pt.part
                             where pt.ord = q.ord)), '[]'::jsonb))
      else
        jsonb_build_object('query', q.query, 'match', 'none', 'product', null, 'monographs', '[]'::jsonb)
    end
    order by q.ord), '[]'::jsonb)
  from q
  left join prod on prod.ord = q.ord
  left join lateral (
    select * from (
      (select h.monograph_id as id, true as exact, 1::real as score
         from hits h where h.term = q.query and h.exact)
      union all
      (select m.id, false, strict_word_similarity(q.k, f_unaccent(lower(m.active_ingredient_name)))
         from clinical_monographs m
        where q.k <% f_unaccent(lower(m.active_ingredient_name))
        order by word_similarity(q.k, f_unaccent(lower(m.active_ingredient_name))) desc,
                 length(m.active_ingredient_name)
        limit 1)) u
     order by exact desc
     limit 1) ing on true
$$;

revoke execute on function public.drug_key(text) from public, anon;
grant  execute on function public.drug_key(text) to authenticated;
revoke execute on function public.ingredient_parts(text) from public, anon;
grant  execute on function public.ingredient_parts(text) to authenticated;
revoke execute on function public.match_monographs(text[]) from public, anon;
grant  execute on function public.match_monographs(text[]) to authenticated;
revoke execute on function public.find_drugs(text[]) from public, anon;
grant  execute on function public.find_drugs(text[]) to authenticated;

commit;

-- ---------------------------------------------------------------------------
-- Kiểm tra.
--
-- 1. Tra thử như một người dùng bất kỳ (thay <uid> bằng một id trong auth.users):
--   begin;
--   set local role authenticated;
--   set local request.jwt.claims = '{"sub": "<uid>", "role": "authenticated"}';
--   select i->>'query' q, i->>'match' m, i->'product'->>'ten_thuoc' p,
--          (select string_agg(x->>'active_ingredient_name', ' | ')
--             from jsonb_array_elements(i->'monographs') x) monographs
--     from jsonb_array_elements(public.find_drugs(array[
--            'Amoxicillin', 'Amoxcilin', 'Augmentin', 'Panadol', 'Tamoxifen', 'xyz123'])) i;
--   → Amoxicillin: ingredient, Amoxicilin      (025: "Amoxicillin + acid clavunanic")
--     Amoxcilin:   ingredient, Amoxicilin      (025: thuốc Clamoxcilin, không hoạt chất)
--     Augmentin:   product Augmentin 1g, Amoxicilin | Kali clavulanat   (025: rỗng)
--     Panadol:     product, Paracetamol
--     Tamoxifen:   ingredient, Tamoxifen
--     xyz123:      none
--   rollback;
--
-- 2. Tỉ lệ thuốc có ít nhất một chuyên luận, trên một mẫu 2000 thuốc:
--   begin; set local search_path = public, extensions;
--   with s as (select id, hoat_chat_chinh from commercial_drugs order by md5(id::text) limit 2000),
--        p as (select s.id, x.part from s, ingredient_parts(s.hoat_chat_chinh) x(part)),
--        m as (select * from match_monographs(array(select distinct part from p)))
--   select round(100.0 * count(distinct p.id) filter (where m.monograph_id is not null)
--                / (select count(*) from s), 1) as pct
--     from p left join m on m.term = p.part;
--   rollback;
--   → ≈ 72.3 (PGlite, dữ liệu thật đọc ngày 30/09/2026)
--
-- 3. Một thuốc khớp sai hay bỏ sót: xem nó tách ra gì và mỗi phần khớp gì.
--   begin; set local search_path = public, extensions;
--   select x.part, m.active_ingredient_name, h.exact
--     from ingredient_parts('<hoat_chat_chinh của thuốc>') x(part)
--     left join match_monographs(array(select ingredient_parts('<như trên>'))) h on h.term = x.part
--     left join clinical_monographs m on m.id = h.monograph_id;
--   rollback;
--
-- 4. anon không gọi được:
--   begin; set local role anon;
--   select public.find_drugs(array['amoxicillin']);
--   → ERROR: permission denied for function find_drugs
--   rollback;
