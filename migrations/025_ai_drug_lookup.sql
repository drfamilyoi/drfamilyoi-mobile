-- 025 · Tra thuốc cho trợ lý AI (S28): find_drugs(), monograph_names().
--
-- VÌ SAO CẦN
-- POST /ai/chat (Spring Boot) phải tra dữ liệu thuốc trước khi trả lời. BE không
-- có JDBC — cố ý, để mọi truy vấn đi qua PostgREST bằng JWT người dùng và RLS vẫn
-- quyết định. PostgREST không lọc được kiểu "gần giống" (trigram), nên việc tra
-- nằm trong hàm RPC.
--
-- Ba phần:
--   1. Mở đọc commercial_drugs + clinical_monographs cho người đã đăng nhập —
--      nguyên văn block 6 của 005 (bảng tra cứu; CLAUDE.md đã cho chạy).
--   2. pg_trgm + unaccent, index trigram trên tên đã bỏ dấu.
--   3. find_drugs(names text[]) và monograph_names(), security invoker: hàm không
--      có quyền gì hơn người gọi.
--
-- medicine_knowledge_vectors không đụng tới — vẫn deny-all như 005 định.
--
-- HỆ QUẢ CHO CODE
-- BE phải deploy SAU khi chạy file này; thiếu find_drugs thì mọi câu hỏi AI trả
-- 502. Ngưỡng khớp là pg_trgm.word_similarity_threshold (mặc định 0.6); câu 4 ở
-- phần kiểm tra cho thấy điểm thật nếu cần chỉnh.
--
-- Chạy trong Supabase SQL editor. Chạy lại được.

begin;

-- 1 · Đọc bảng tra cứu (block 6 của 005, nguyên văn)
alter table public.clinical_monographs enable row level security;
drop policy if exists "monographs read all" on public.clinical_monographs;
create policy "monographs read all" on public.clinical_monographs
  for select to authenticated using ( true );

alter table public.commercial_drugs enable row level security;
drop policy if exists "drugs read all" on public.commercial_drugs;
create policy "drugs read all" on public.commercial_drugs
  for select to authenticated using ( true );

-- 2 · So khớp mờ, không dấu
create extension if not exists pg_trgm with schema extensions;
create extension if not exists unaccent with schema extensions;

-- unaccent() tự nó là STABLE nên không dựng index được; bọc lại với từ điển ghi
-- rõ thì IMMUTABLE là đúng.
create or replace function public.f_unaccent(text)
returns text
language sql immutable parallel safe strict
set search_path = ''
as $$ select extensions.unaccent('extensions.unaccent'::regdictionary, $1) $$;

create index if not exists clinical_monographs_name_trgm on public.clinical_monographs
  using gin (public.f_unaccent(lower(active_ingredient_name)) extensions.gin_trgm_ops);
create index if not exists commercial_drugs_name_trgm on public.commercial_drugs
  using gin (public.f_unaccent(lower(ten_thuoc)) extensions.gin_trgm_ops);

-- 3 · Tra thuốc
--
-- Mỗi tên → một phần tử {query, match, product, monographs}:
--   ingredient  khớp tên một chuyên luận (hoạt chất); thắng khi bằng điểm
--   product     khớp tên một thuốc đăng ký; hoạt chất = monograph_id + từng phần
--               của hoat_chat_chinh (bỏ ngoặc, bỏ hàm lượng, tách theo ; , +)
--   none        không gì đạt ngưỡng
-- Thuốc trùng tên thì ưu tiên số đăng ký còn hiệu lực.
create or replace function public.find_drugs(names text[])
returns jsonb
language sql stable
security invoker
set search_path = public, extensions
as $$
  select coalesce(jsonb_agg(
    case
      when ing.id is not null and ing.score >= coalesce(prod.score, 0) then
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
                or m.id in (
                  select (select m2.id
                            from clinical_monographs m2
                           where word_similarity(f_unaccent(lower(m2.active_ingredient_name)), p.part) >= 0.8
                           order by word_similarity(f_unaccent(lower(m2.active_ingredient_name)), p.part) desc,
                                    length(m2.active_ingredient_name) desc
                           limit 1)
                    from (select btrim(regexp_replace(x, '\s*\d.*$', '')) as part
                            from regexp_split_to_table(
                                   f_unaccent(lower(regexp_replace(coalesce(prod.hoat_chat_chinh, ''), '\([^)]*\)', '', 'g'))),
                                   '\s*[;,+]\s*') as x) p
                   where length(p.part) >= 3)), '[]'::jsonb))
      else
        jsonb_build_object('query', q.query, 'match', 'none', 'product', null, 'monographs', '[]'::jsonb)
    end
    order by q.ord), '[]'::jsonb)
  from (select btrim(n) as query, f_unaccent(lower(btrim(n))) as k, ord
          from unnest(names) with ordinality as t(n, ord)
         where length(btrim(n)) >= 2) q
  left join lateral (
    select m.id, word_similarity(q.k, f_unaccent(lower(m.active_ingredient_name))) as score
      from clinical_monographs m
     where q.k <% f_unaccent(lower(m.active_ingredient_name))
     order by score desc, length(m.active_ingredient_name)
     limit 1) ing on true
  left join lateral (
    select d.*, word_similarity(q.k, f_unaccent(lower(d.ten_thuoc))) as score
      from commercial_drugs d
     where q.k <% f_unaccent(lower(d.ten_thuoc))
     order by score desc, coalesce(d.is_da_rut_so_dang_ky, false), coalesce(d.is_het_han, false),
              length(d.ten_thuoc)
     limit 1) prod on true
$$;

-- Cho Verifier bên BE dò tên thuốc trong câu trả lời. Trả một mảng, nên không vướng
-- giới hạn số dòng của PostgREST.
create or replace function public.monograph_names()
returns text[]
language sql stable
security invoker
set search_path = public
as $$
  select coalesce(array_agg(active_ingredient_name order by active_ingredient_name), '{}')
    from clinical_monographs
$$;

revoke execute on function public.find_drugs(text[]) from public, anon;
grant  execute on function public.find_drugs(text[]) to authenticated;
revoke execute on function public.monograph_names() from public, anon;
grant  execute on function public.monograph_names() to authenticated;

commit;

-- ---------------------------------------------------------------------------
-- Kiểm tra.
--
-- 0. Hai extension nằm ở schema extensions (hàm f_unaccent và index gọi đúng tên đó):
--   select extname, extnamespace::regnamespace from pg_extension
--    where extname in ('pg_trgm', 'unaccent');
--   → 2 dòng, cột thứ hai = extensions
--   Nếu một cái nằm ở public (bật tay từ trước): đổi `extensions.` thành `public.`
--   trong f_unaccent và trong hai dòng create index, rồi chạy lại cả file.
--
-- 1. Hai policy đọc:
--   select tablename, policyname, cmd from pg_policies
--    where tablename in ('clinical_monographs', 'commercial_drugs');
--   → 2 dòng, cmd = SELECT
--
-- 2. Tra thử như một người dùng bất kỳ (thay <uid> bằng một id trong auth.users):
--   begin;
--   set local role authenticated;
--   set local request.jwt.claims = '{"sub": "<uid>", "role": "authenticated"}';
--   select jsonb_pretty(public.find_drugs(array['amoxicillin', 'amoxcilin', 'Augmentin', 'Panadol', 'xyz123']));
--   → amoxicillin, amoxcilin: match = ingredient, chuyên luận Amoxicilin
--     Augmentin: match = product, monographs có Amoxicilin (và acid clavulanic nếu có chuyên luận)
--     Panadol:   match = product, monographs có Paracetamol
--     xyz123:    match = none
--   select array_length(public.monograph_names(), 1);
--   → bằng select count(*) from clinical_monographs
--   rollback;
--
-- 3. anon không gọi được:
--   begin; set local role anon;
--   select public.find_drugs(array['amoxicillin']);
--   → ERROR: permission denied for function find_drugs
--   rollback;
--
-- 4. Điểm thật, khi khớp sai hoặc bỏ sót:
--   begin; set local search_path = public, extensions;
--   select ten_thuoc, word_similarity(f_unaccent(lower('augmentin')), f_unaccent(lower(ten_thuoc))) as s
--     from commercial_drugs order by s desc limit 5;
--   rollback;
--   Dưới 0.6 là không khớp. Hạ ngưỡng cho cả database:
--   alter database postgres set pg_trgm.word_similarity_threshold = 0.5;
--
-- 5. Index được dùng:
--   begin; set local search_path = public, extensions;
--   explain select 1 from commercial_drugs
--    where f_unaccent(lower('augmentin')) <% f_unaccent(lower(ten_thuoc));
--   rollback;
--   → có dòng "Bitmap Index Scan on commercial_drugs_name_trgm"
