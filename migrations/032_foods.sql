-- 032 · Thực phẩm cho trợ lý AI: thành phần dinh dưỡng + nhóm tương tác thuốc–thực phẩm.
--
-- VÌ SAO CẦN
-- Trợ lý (S28) phải trả lời "uống X với sữa / bưởi / rượu được không" bằng dữ liệu tra
-- được, và khớp tên món tiếng Việt như find_drugs khớp tên thuốc (025/026).
--
-- NGUỒN (bản chụp một lần, không gọi API lúc chạy)
--   foods      853 món của Viện Dinh dưỡng Quốc gia (viendinhduong.vn, Tra cứu giá trị dinh
--              dưỡng thực phẩm), giá trị trên 100 g phần ăn được; null = Viện chưa có số liệu.
--              Kali / natri / vitamin K còn trống ở món thô được lấp bằng USDA SR Legacy (CC0)
--              khi người duyệt đã đồng ý cặp ghép — usda_fields ghi cột nào là số của USDA.
--              Vài món Viện không có (cà phê pha, trà, nước bưởi, cải bó xôi…) lấy nguyên từ USDA,
--              mã 'US<fdc_id>'.
--              citation: câu trích nguồn của món — món gốc của Viện, và với từng số lấy từ
--              USDA thì đúng món USDA (#fdc_id + mô tả). TRỢ LÝ DÙNG SỐ CỦA MÓN NÀO THÌ PHẢI
--              TRÍCH NGUYÊN citation CỦA MÓN ĐÓ.
--   food_tags  nghĩa của từng tag + chữ cần tìm trong phần tương tác của chuyên luận.
-- RPC find_foods(names[]) — cùng khuôn với find_drugs.
--
-- HỆ QUẢ CHO CODE
-- Dữ liệu ở 035_foods_data.sql, SINH bởi scripts/foods/build.py — sửa nguồn (usda_map.csv,
-- usda_extra.csv, aliases.csv) rồi build lại, đừng sửa tay trong DB. Thứ tự chạy: 025 (cần
-- f_unaccent) → 032_foods.sql → 035_foods_data.sql. Cả hai chạy lại được.
--
-- ponytail: ngưỡng của tags là tạm (scripts/foods/foods.py TAGS) — dược sĩ duyệt trước
-- khi trợ lý dùng chúng để cảnh báo.

begin;

create table if not exists public.foods (
  code         text primary key,            -- mã của Viện (5042, 1007014…) hoặc 'US<fdc_id>'
  food_group   integer not null check (food_group between 1 and 15),
  name_vi      text not null,
  name_en      text,
  aliases      text[] not null default '{}',
  energy_kcal  numeric,
  water_g      numeric,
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
  usda_fdc_id  integer,                     -- món USDA đã dùng để lấp / lấy số
  usda_description text,                   -- mô tả của món USDA đó
  usda_fields  text[] not null default '{}', -- cột nào là số của USDA
  source       text not null,
  citation     text not null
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
  ('cafein',         'Có cafein',             'cà phê, trà, ca cao, sô-cô-la',                   array['cafein', 'caffein', 'cà phê']),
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

-- names → [{query, match: 'food' | 'none', food}], giữ thứ tự, bỏ tên rỗng / 1 ký tự.
-- Thứ tự ưu tiên: đúng khoá cả tên hoặc alias; đúng phần trước dấu phẩy ("bưởi" =
-- "Bưởi, tươi", không phải "Chè bưởi"); món tươi/sống trước món luộc/khô ("Rau muống,
-- tươi"); rồi tên chứa trọn cụm từ hỏi (word_similarity ≥ 0.6) — cả tên tiếng Anh, để
-- trợ lý hỏi lại bằng tiếng Anh khi tên Việt không ra; tên ngắn trước.
-- ponytail: không index — ~860 dòng, quét tuần tự đủ nhanh.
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
               'vitamin_k_ug', f.vitamin_k_ug, 'fat_g', f.fat_g, 'fiber_g', f.fiber_g,
               'usda_fields', f.usda_fields, 'citation', f.citation))
           end order by q.ord), '[]'::jsonb)
    from q
    left join lateral (
      select fo.*
        from foods fo
       cross join lateral (
         select food_key(fo.name_vi) = q.k
                  or q.k = any (select food_key(a) from unnest(fo.aliases) a) as exact,
                food_key(split_part(fo.name_vi, ',', 1)) = q.k as head,
                greatest(word_similarity(q.k, food_key(fo.name_vi)),
                         word_similarity(q.k, food_key(coalesce(fo.name_en, '')))) as sim
       ) s
       where s.exact or s.head or s.sim >= 0.6
       order by s.exact desc, s.head desc, (fo.name_vi ~* ',\s*(tươi|sống)') desc, s.sim desc,
                length(fo.name_vi), fo.code
       limit 1
    ) f on true
$$;

revoke execute on function public.find_foods(text[]) from public, anon;
grant  execute on function public.find_foods(text[]) to authenticated;
revoke execute on function public.food_key(text) from public, anon;
grant  execute on function public.food_key(text) to authenticated;

commit;

-- KIỂM TRA (sau khi chạy 035_foods_data.sql):
--   select count(*) from public.foods;                                          -- 859
--   select public.find_foods(array['bưởi', 'rau muống', 'bia', 'cà phê', 'xyz']);
--     -- Bưởi, tươi · Rau muống, tươi · Bia (cồn: 4,5 g) · Cà phê đen (pha) · none
--   select tag, count(*) from public.foods, unnest(tags) tag group by 1 order by 2 desc;
--   select count(*) filter (where usda_fields <> '{}') from public.foods;      -- số món có số USDA
