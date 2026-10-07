-- 054 · DFOI-50 indexed, lightweight dictionary search.
-- Run manually in Supabase SQL Editor AFTER 053. No CSV import is needed.
-- Historical 052/053 remain unchanged. Re-running them afterwards restores the
-- old search implementation: reapply 054 after any future enrichment via 053.
-- Product identity/content, get_drug_dictionary_entry and find_drugs are unchanged.
-- Search returns product metadata only; clinical sections are loaded by the
-- existing ID-based detail RPC. Keep the original return signature for clients.

begin;

-- Expressions exactly match the indexed predicates below.
create index if not exists commercial_drugs_name_trgm
  on public.commercial_drugs using gin
  (public.f_unaccent(lower(ten_thuoc)) extensions.gin_trgm_ops);
create index if not exists commercial_drugs_active_ingredient_trgm
  on public.commercial_drugs using gin
  (public.f_unaccent(lower(coalesce(hoat_chat_chinh, ''))) extensions.gin_trgm_ops);
create index if not exists commercial_drugs_registration_normalized_idx
  on public.commercial_drugs
  (upper(regexp_replace(btrim(so_dang_ky), '\s+', '', 'g')));

-- A two-character '%xy%' pattern has no internal trigram. Use prefix lookup
-- for two characters, then substring/typo matching starting at three characters.
create index if not exists drug_dictionary_name_prefix_idx
  on public.commercial_drugs
  (public.f_unaccent(lower(ten_thuoc)) text_pattern_ops)
  where coalesce(is_active, true);
create index if not exists drug_dictionary_ingredient_prefix_idx
  on public.commercial_drugs
  (public.f_unaccent(lower(coalesce(hoat_chat_chinh, ''))) text_pattern_ops)
  where coalesce(is_active, true);

create or replace function public.search_drug_dictionary(
  p_query text,
  p_limit integer default 20,
  p_offset integer default 0
)
returns table (
  total_count bigint, id uuid, ten_thuoc text, hoat_chat_chinh text,
  ham_luong text, dang_bao_che text, duong_dung text, so_dang_ky text,
  cong_ty_san_xuat text, is_da_rut_so_dang_ky boolean, is_het_han boolean,
  indications text, dosage_instructions text, administration_instructions text,
  contraindications text, side_effects text, interactions text, precautions text,
  source_url text, monographs jsonb
)
language plpgsql
stable
security invoker
set search_path = public, extensions
as $$
declare
  query_key text := public.f_unaccent(lower(btrim(coalesce(p_query, ''))));
  registration_key text := upper(regexp_replace(btrim(coalesce(p_query, '')), '\s+', '', 'g'));
  escaped_key text;
  name_predicate text;
  ingredient_predicate text;
  session_threshold real;
begin
  if length(query_key) < 2 then return; end if;
  -- Treat LIKE metacharacters as literal user input.
  escaped_key := replace(replace(replace(query_key, E'\\', E'\\\\'), '%', E'\\%'), '_', E'\\_');
  if length(query_key) = 2 then
    name_predicate := 'public.f_unaccent(lower(d.ten_thuoc)) like $4';
    ingredient_predicate := 'public.f_unaccent(lower(coalesce(d.hoat_chat_chinh, ''''))) like $4';
  else
    -- Load pg_trgm before reading its setting, without changing any setting.
    -- Hosted roles can reject function-level SET for extension parameters.
    perform extensions.similarity('', '');
    session_threshold := current_setting('pg_trgm.similarity_threshold')::real;
    name_predicate := '(public.f_unaccent(lower(d.ten_thuoc)) like $3
      or (public.f_unaccent(lower(d.ten_thuoc)) operator(extensions.%) $1
        and similarity(public.f_unaccent(lower(d.ten_thuoc)), $1) >= 0.3))';
    ingredient_predicate := '(public.f_unaccent(lower(coalesce(d.hoat_chat_chinh, ''''))) like $3
      or (public.f_unaccent(lower(coalesce(d.hoat_chat_chinh, ''''))) operator(extensions.%) $1
        and similarity(public.f_unaccent(lower(coalesce(d.hoat_chat_chinh, ''''))), $1) >= 0.35))';
    -- If an administrator chose a stricter session threshold, the % prefilter
    -- would exclude valid dictionary matches. Keep correctness in that case;
    -- the usual default 0.3 still takes the fast indexed path above.
    if session_threshold > 0.3::real then
      name_predicate := '(public.f_unaccent(lower(d.ten_thuoc)) like $3
        or similarity(public.f_unaccent(lower(d.ten_thuoc)), $1) >= 0.3)';
      ingredient_predicate := '(public.f_unaccent(lower(coalesce(d.hoat_chat_chinh, ''''))) like $3
        or similarity(public.f_unaccent(lower(coalesce(d.hoat_chat_chinh, ''''))), $1) >= 0.35)';
    end if;
  end if;

  -- EXECUTE USING builds a custom plan for each query, allowing parameterized
  -- prefix bounds. Only the two internal predicate strings enter format();
  -- every user value stays bound, never interpolated into SQL text.
  return query execute format($query$
    with candidates as materialized (
      select d.id from public.commercial_drugs d
       where coalesce(d.is_active, true) and %s
      union
      select d.id from public.commercial_drugs d
       where coalesce(d.is_active, true) and %s
      union
      select d.id from public.commercial_drugs d
       where coalesce(d.is_active, true)
         and upper(regexp_replace(btrim(d.so_dang_ky), '\s+', '', 'g')) = $2
    ), ranked as (
      select d.id, d.ten_thuoc, d.hoat_chat_chinh, d.ham_luong,
             d.dang_bao_che, d.duong_dung, d.so_dang_ky, d.cong_ty_san_xuat,
             d.is_da_rut_so_dang_ky, d.is_het_han,
             case
               when upper(regexp_replace(btrim(d.so_dang_ky), '\s+', '', 'g')) = $2 then 1000.0
               when public.f_unaccent(lower(d.ten_thuoc)) = $1 then 900.0
               when public.f_unaccent(lower(d.ten_thuoc)) like $4 then 800.0
               when public.f_unaccent(lower(d.ten_thuoc)) like $3 then 700.0
               when public.f_unaccent(lower(coalesce(d.hoat_chat_chinh, ''))) like $3 then 600.0
               else greatest(
                 similarity(public.f_unaccent(lower(d.ten_thuoc)), $1),
                 similarity(public.f_unaccent(lower(coalesce(d.hoat_chat_chinh, ''))), $1)
               ) * 100.0
             end as relevance
        from candidates c join public.commercial_drugs d on d.id = c.id
    )
    select count(*) over(), r.id, r.ten_thuoc::text, r.hoat_chat_chinh::text,
           r.ham_luong::text, r.dang_bao_che::text, r.duong_dung::text,
           r.so_dang_ky::text, r.cong_ty_san_xuat::text,
           r.is_da_rut_so_dang_ky, r.is_het_han,
           null::text, null::text, null::text, null::text,
           null::text, null::text, null::text, null::text, '[]'::jsonb
      from ranked r
     order by r.relevance desc, r.ten_thuoc, r.so_dang_ky, r.id
     limit $5 offset $6
  $query$, name_predicate, ingredient_predicate)
  using query_key, registration_key, '%' || escaped_key || '%', escaped_key || '%',
        least(greatest(coalesce(p_limit, 20), 1), 50), greatest(coalesce(p_offset, 0), 0);
end;
$$;

revoke execute on function public.search_drug_dictionary(text, integer, integer)
  from public, anon;
grant execute on function public.search_drug_dictionary(text, integer, integer)
  to authenticated;

analyze public.commercial_drugs;
commit;

-- Read-only checks: run manually after applying 054, and share timings/plans.
-- explain (analyze, buffers) select * from public.search_drug_dictionary('Panadol', 20, 0);
-- explain (analyze, buffers) select * from public.search_drug_dictionary('Paracetamol', 20, 0);
-- explain (analyze, buffers) select * from public.search_drug_dictionary('pa', 20, 0);
-- explain (analyze, buffers) select * from public.search_drug_dictionary('panadl', 20, 0);
-- select * from public.search_drug_dictionary('Panadol', 20, 0);
-- select * from public.search_drug_dictionary('Paracetamol', 20, 20);
-- select public.get_drug_dictionary_entry(id)
--   from public.search_drug_dictionary('Panadol', 1, 0);
-- select indexname from pg_indexes where tablename = 'commercial_drugs';
