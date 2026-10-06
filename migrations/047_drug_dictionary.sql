-- 047 · DFOI-50 Drug Dictionary: detail storage, safe source enrichment,
--       high-confidence route inference, and paginated search.
--
-- IMPORTANT
--   · Renamed from the updated 046 at the user's request. Safe to run after
--     the previously applied 046; existing tables and populated values are preserved.
--   · This file is run manually in Supabase SQL Editor.
--   · Codex created and reviewed it but DID NOT execute it.
--   · Run it once to create the schema/RPC, import the prepared CSV into
--     public.thuocbietduoc_import, then run this whole file a second time.
--
-- WHY THE SCRAPED LIST IS NOT A REPLACEMENT FOR DAV
-- Read-only comparison on 06/10/2026:
--   scraped rows / URLs                    49 729 / 49 729
--   scraped rows without registration        599
--   safe one-to-one DAV matches            24 816
--   scraped-only registration keys         23 773
--   duplicate registration groups             285 scraped / 122 DAV
-- The scraped-only set contains old registrations, supplements, and cosmetics.
-- Therefore 047 never inserts a new commercial_drugs row and never merges an
-- ambiguous registration. DAV remains the source of truth for product identity.
--
-- MANUAL STEPS
--   1. Run this file once. The staging table is empty, so no source data merges.
--   2. Generate the CSV locally:
--        python scripts/thuocbietduoc/prepare_supabase_import.py \
--          --input C:\Users\LEGION\Downloads\thuocbietduoc_medicines.csv \
--          --output C:\Users\LEGION\Downloads\thuocbietduoc_supabase_import.csv
--   3. Supabase Table Editor → thuocbietduoc_import → Import data from CSV.
--   4. Run this entire file again. It merges safe matches then truncates staging.
--
-- A future full scrape_details.py output can use the same preparation/import
-- procedure to fill clinical text. Blank fields never mean "no interaction" or
-- "no contraindication"; the UI must say that data is unavailable.

begin;

-- =====================================================================================
-- 1. Product-specific detail storage and private import staging
-- =====================================================================================

create table if not exists public.commercial_drug_details (
  commercial_drug_id           uuid primary key
                               references public.commercial_drugs(id) on delete cascade,
  indications                  text,
  dosage_instructions          text,
  administration_instructions text,
  contraindications            text,
  side_effects                 text,
  interactions                 text,
  precautions                  text,
  source_url                   text,
  source_name                  text not null default 'thuocbietduoc.com.vn',
  source_retrieved_at          timestamptz not null default now(),
  updated_at                   timestamptz not null default now()
);

alter table public.commercial_drug_details enable row level security;
drop policy if exists "commercial drug details read all" on public.commercial_drug_details;
create policy "commercial drug details read all"
  on public.commercial_drug_details for select to authenticated using (true);
revoke all on public.commercial_drug_details from anon;
grant select on public.commercial_drug_details to authenticated;

create table if not exists public.thuocbietduoc_import (
  registration_number          text,
  medicine_name                text,
  active_ingredient            text,
  strength                     text,
  dosage_form                  text,
  manufacturer                 text,
  indications                  text,
  dosage_instructions          text,
  administration_instructions text,
  contraindications            text,
  side_effects                 text,
  interactions                 text,
  precautions                  text,
  medicine_url                 text primary key
);

alter table public.thuocbietduoc_import enable row level security;
revoke all on public.thuocbietduoc_import from public, anon, authenticated;

-- =====================================================================================
-- 2. Merge a staged batch, if present
--    Only one source row ↔ one DAV row is eligible. Everything ambiguous is skipped.
-- =====================================================================================

do $$
declare
  staged_count             integer;
  safe_match_count         integer;
  unmatched_count          integer;
  blank_registration_count integer;
  ambiguous_source_count   integer;
  ambiguous_dav_count      integer;
  basic_rows_updated       integer := 0;
  detail_rows_affected     integer := 0;
begin
  select count(*) into staged_count from public.thuocbietduoc_import;

  if staged_count = 0 then
    raise notice '047: staging is empty. Schema, route inference, and search RPC will still be applied.';
    return;
  end if;

  with staged as (
    select upper(regexp_replace(btrim(registration_number), '\s+', '', 'g')) as registration_key,
           count(*) as source_count
      from public.thuocbietduoc_import
     where nullif(btrim(registration_number), '') is not null
     group by 1
  ), drugs as (
    select upper(regexp_replace(btrim(so_dang_ky), '\s+', '', 'g')) as registration_key,
           count(*) as dav_count
      from public.commercial_drugs
     where nullif(btrim(so_dang_ky), '') is not null
     group by 1
  )
  select count(*) filter (where s.source_count = 1 and d.dav_count = 1),
         count(*) filter (where d.registration_key is null),
         count(*) filter (where s.source_count > 1),
         count(*) filter (where coalesce(d.dav_count, 0) > 1)
    into safe_match_count, unmatched_count, ambiguous_source_count, ambiguous_dav_count
    from staged s
    left join drugs d using (registration_key);

  select count(*) into blank_registration_count
    from public.thuocbietduoc_import
   where nullif(btrim(registration_number), '') is null;

  with staged_base as (
    select i.*,
           upper(regexp_replace(btrim(i.registration_number), '\s+', '', 'g')) as registration_key
      from public.thuocbietduoc_import i
     where nullif(btrim(i.registration_number), '') is not null
  ), staged as (
    select s.*, count(*) over (partition by registration_key) as source_count
      from staged_base s
  ), drug_base as (
    select d.id,
           upper(regexp_replace(btrim(d.so_dang_ky), '\s+', '', 'g')) as registration_key
      from public.commercial_drugs d
     where nullif(btrim(d.so_dang_ky), '') is not null
  ), drugs as (
    select d.*, count(*) over (partition by registration_key) as dav_count
      from drug_base d
  ), safe_matches as (
    select d.id as commercial_drug_id, s.*
      from drugs d
      join staged s using (registration_key)
     where d.dav_count = 1 and s.source_count = 1
  )
  update public.commercial_drugs d
     set hoat_chat_chinh = case when nullif(btrim(d.hoat_chat_chinh), '') is null then nullif(btrim(s.active_ingredient), '') else d.hoat_chat_chinh end,
         ham_luong = case when nullif(btrim(d.ham_luong), '') is null then nullif(btrim(s.strength), '') else d.ham_luong end,
         dang_bao_che = case when nullif(btrim(d.dang_bao_che), '') is null then nullif(btrim(s.dosage_form), '') else d.dang_bao_che end,
         cong_ty_san_xuat = case when nullif(btrim(d.cong_ty_san_xuat), '') is null then nullif(btrim(s.manufacturer), '') else d.cong_ty_san_xuat end
    from safe_matches s
   where d.id = s.commercial_drug_id
     and (
       (nullif(btrim(d.hoat_chat_chinh), '') is null and nullif(btrim(s.active_ingredient), '') is not null)
       or (nullif(btrim(d.ham_luong), '') is null and nullif(btrim(s.strength), '') is not null)
       or (nullif(btrim(d.dang_bao_che), '') is null and nullif(btrim(s.dosage_form), '') is not null)
       or (nullif(btrim(d.cong_ty_san_xuat), '') is null and nullif(btrim(s.manufacturer), '') is not null)
     );
  get diagnostics basic_rows_updated = row_count;

  with staged_base as (
    select i.*,
           upper(regexp_replace(btrim(i.registration_number), '\s+', '', 'g')) as registration_key
      from public.thuocbietduoc_import i
     where nullif(btrim(i.registration_number), '') is not null
  ), staged as (
    select s.*, count(*) over (partition by registration_key) as source_count
      from staged_base s
  ), drug_base as (
    select d.id,
           upper(regexp_replace(btrim(d.so_dang_ky), '\s+', '', 'g')) as registration_key
      from public.commercial_drugs d
     where nullif(btrim(d.so_dang_ky), '') is not null
  ), drugs as (
    select d.*, count(*) over (partition by registration_key) as dav_count
      from drug_base d
  ), safe_matches as (
    select d.id as commercial_drug_id, s.*
      from drugs d
      join staged s using (registration_key)
     where d.dav_count = 1 and s.source_count = 1
  )
  insert into public.commercial_drug_details (
    commercial_drug_id, indications, dosage_instructions, administration_instructions,
    contraindications, side_effects, interactions, precautions, source_url
  )
  select
    commercial_drug_id,
    nullif(btrim(indications), ''),
    nullif(btrim(dosage_instructions), ''),
    nullif(btrim(administration_instructions), ''),
    nullif(btrim(contraindications), ''),
    nullif(btrim(side_effects), ''),
    nullif(btrim(interactions), ''),
    nullif(btrim(precautions), ''),
    nullif(btrim(medicine_url), '')
  from safe_matches
  where num_nonnulls(
    nullif(btrim(indications), ''),
    nullif(btrim(dosage_instructions), ''),
    nullif(btrim(administration_instructions), ''),
    nullif(btrim(contraindications), ''),
    nullif(btrim(side_effects), ''),
    nullif(btrim(interactions), ''),
    nullif(btrim(precautions), '')
  ) > 0
  on conflict (commercial_drug_id) do update set
    indications = case when nullif(btrim(commercial_drug_details.indications), '') is null then excluded.indications else commercial_drug_details.indications end,
    dosage_instructions = case when nullif(btrim(commercial_drug_details.dosage_instructions), '') is null then excluded.dosage_instructions else commercial_drug_details.dosage_instructions end,
    administration_instructions = case when nullif(btrim(commercial_drug_details.administration_instructions), '') is null then excluded.administration_instructions else commercial_drug_details.administration_instructions end,
    contraindications = case when nullif(btrim(commercial_drug_details.contraindications), '') is null then excluded.contraindications else commercial_drug_details.contraindications end,
    side_effects = case when nullif(btrim(commercial_drug_details.side_effects), '') is null then excluded.side_effects else commercial_drug_details.side_effects end,
    interactions = case when nullif(btrim(commercial_drug_details.interactions), '') is null then excluded.interactions else commercial_drug_details.interactions end,
    precautions = case when nullif(btrim(commercial_drug_details.precautions), '') is null then excluded.precautions else commercial_drug_details.precautions end,
    source_url = case when nullif(btrim(commercial_drug_details.source_url), '') is null then excluded.source_url else commercial_drug_details.source_url end,
    updated_at = now();
  get diagnostics detail_rows_affected = row_count;

  truncate table public.thuocbietduoc_import;

  raise notice '047: staged %, safe %, unmatched %, blank registration rows %, duplicate source keys %, duplicate DAV keys %, basic rows updated %, detail rows affected %. Staging was cleared.',
    staged_count, safe_match_count, unmatched_count, blank_registration_count,
    ambiguous_source_count, ambiguous_dav_count, basic_rows_updated, detail_rows_affected;
end $$;

-- =====================================================================================
-- 3. Infer only high-confidence routes from dosage form
--    Existing routes are never overwritten. Ambiguous forms remain NULL.
-- =====================================================================================

with source as (
  select id,
         lower(btrim(dang_bao_che)) as form_text,
         public.f_unaccent(lower(btrim(dang_bao_che))) as form_key
    from public.commercial_drugs
   where nullif(btrim(duong_dung), '') is null
     and nullif(btrim(dang_bao_che), '') is not null
), inferred as (
  select id,
    case
      -- Keep accents for đạn/dán: unaccent collapses both to "thuoc dan".
      when form_text like '%đạn%'
        or form_key like any (array['%dat hau mon%', '%truc trang%'])
        then 'Đường trực tràng'
      when form_key like any (array['%dat am dao%', '%phu khoa%', '%vien nen am dao%'])
        then 'Đường âm đạo'
      when form_key like any (array['%duoi luoi%', '%ngam duoi luoi%'])
        then 'Ngậm dưới lưỡi'
      when form_key like any (array['%vien ngam%', '%ngam mieng%', '%niem mac mieng%'])
        then 'Niêm mạc miệng'
      when form_key like any (array['%nho mat%', '%tra mat%', '%mo mat%', '%gel mat%', '%rua mat%'])
        then 'Dùng cho mắt'
      when form_key like any (array['%nho tai%', '%dung cho tai%'])
        then 'Dùng cho tai'
      when form_key like any (array['%xit mui%', '%nho mui%', '%dung cho mui%'])
        then 'Đường mũi'
      when form_key like any (array['%khi dung%', '%bot hit%', '%dung dich hit%', '%thuoc hit%', '%xit hit%'])
        then 'Đường hô hấp'
      when form_text like any (array['%miếng dán%', '%cao dán%'])
        or form_key like '%he dieu tri qua da%'
        then 'Qua da'
      when form_key like any (array[
        '%boi ngoai da%', '%boi da%', '%dung ngoai%', '%kem boi%', '%gel boi%', '%thuoc mo%',
        '%hon dich boi%', '%dung dich boi%', '%thuoc xoa%', '%dau xoa%', '%cao xoa%'
      ]) then 'Dùng ngoài da'
      when form_key like any (array['%tiem%', '%truyen%'])
        then 'Đường tiêm/truyền'
      when form_key like any (array[
        '%duong uong%', '%dung uong%', '%dung dich uong%', '%hon dich uong%',
        '%siro%', '%si ro%', '%vien nen%', '%vien nang%', '%vien nhai%',
        '%vien bao phim%', '%vien bao duong%', '%vien bao tan trong ruot%',
        '%vien sui%', '%vien phan tan%', '%vien tan trong mieng%',
        '%vien hoan%', '%hoan cung%', '%hoan mem%', '%thuoc bot uong%',
        '%thuoc com%', '%bot pha uong%', '%com pha uong%', '%bot pha hon dich%',
        '%com pha hon dich%', '%bot pha dung dich%', '%com pha dung dich%',
        '%bot sui%', '%com sui%', '%gel uong%'
      ]) then 'Đường uống'
    end as route
  from source
)
update public.commercial_drugs d
   set duong_dung = i.route
  from inferred i
 where d.id = i.id
   and i.route is not null
   and nullif(btrim(d.duong_dung), '') is null;

-- =====================================================================================
-- 4. User-facing paginated dictionary search
--    Separate from find_drugs(text[]), which is shaped for the AI agent.
-- =====================================================================================

create index if not exists commercial_drugs_active_ingredient_trgm
  on public.commercial_drugs
  using gin (public.f_unaccent(lower(coalesce(hoat_chat_chinh, ''))) extensions.gin_trgm_ops);

create index if not exists commercial_drugs_registration_normalized_idx
  on public.commercial_drugs
  (upper(regexp_replace(btrim(so_dang_ky), '\s+', '', 'g')));

create or replace function public.search_drug_dictionary(
  p_query text,
  p_limit integer default 20,
  p_offset integer default 0
)
returns table (
  total_count                  bigint,
  id                           uuid,
  ten_thuoc                    text,
  hoat_chat_chinh              text,
  ham_luong                    text,
  dang_bao_che                 text,
  duong_dung                   text,
  so_dang_ky                   text,
  cong_ty_san_xuat             text,
  is_da_rut_so_dang_ky         boolean,
  is_het_han                   boolean,
  indications                  text,
  dosage_instructions          text,
  administration_instructions text,
  contraindications            text,
  side_effects                 text,
  interactions                 text,
  precautions                  text,
  source_url                   text,
  monographs                   jsonb
)
language sql
stable
security invoker
set search_path = public, extensions
as $$
  with input as (
    select public.f_unaccent(lower(btrim(coalesce(p_query, '')))) as query_key,
           upper(regexp_replace(btrim(coalesce(p_query, '')), '\s+', '', 'g')) as registration_key,
           least(greatest(coalesce(p_limit, 20), 1), 50) as page_size,
           greatest(coalesce(p_offset, 0), 0) as page_offset
  ), ranked as (
    select d.*,
           x.indications, x.dosage_instructions, x.administration_instructions,
           x.contraindications, x.side_effects, x.interactions, x.precautions, x.source_url,
           case
             when upper(regexp_replace(btrim(coalesce(d.so_dang_ky, '')), '\s+', '', 'g')) = i.registration_key then 1000.0
             when public.f_unaccent(lower(d.ten_thuoc)) = i.query_key then 900.0
             when public.f_unaccent(lower(d.ten_thuoc)) like i.query_key || '%' then 800.0
             when strpos(public.f_unaccent(lower(d.ten_thuoc)), i.query_key) > 0 then 700.0
             when strpos(public.f_unaccent(lower(coalesce(d.hoat_chat_chinh, ''))), i.query_key) > 0 then 600.0
             else greatest(
               similarity(public.f_unaccent(lower(d.ten_thuoc)), i.query_key),
               similarity(public.f_unaccent(lower(coalesce(d.hoat_chat_chinh, ''))), i.query_key)
             ) * 100.0
           end as relevance,
           i.page_size, i.page_offset
      from public.commercial_drugs d
      cross join input i
      left join public.commercial_drug_details x on x.commercial_drug_id = d.id
     where length(i.query_key) >= 2
       and coalesce(d.is_active, true)
       and (
         upper(regexp_replace(btrim(coalesce(d.so_dang_ky, '')), '\s+', '', 'g')) = i.registration_key
         or strpos(public.f_unaccent(lower(d.ten_thuoc)), i.query_key) > 0
         or strpos(public.f_unaccent(lower(coalesce(d.hoat_chat_chinh, ''))), i.query_key) > 0
         or similarity(public.f_unaccent(lower(d.ten_thuoc)), i.query_key) >= 0.30
         or similarity(public.f_unaccent(lower(coalesce(d.hoat_chat_chinh, ''))), i.query_key) >= 0.35
       )
  ), paged as (
    select count(*) over() as total_count, r.*
      from ranked r
     order by r.relevance desc, r.ten_thuoc, r.so_dang_ky, r.id
     limit (select page_size from input)
    offset (select page_offset from input)
  )
  select p.total_count,
         p.id, p.ten_thuoc::text, p.hoat_chat_chinh::text, p.ham_luong::text,
         p.dang_bao_che::text, p.duong_dung::text, p.so_dang_ky::text,
         p.cong_ty_san_xuat::text, p.is_da_rut_so_dang_ky, p.is_het_han,
         p.indications, p.dosage_instructions, p.administration_instructions,
         p.contraindications, p.side_effects, p.interactions, p.precautions, p.source_url,
         coalesce(m.monographs, '[]'::jsonb)
    from paged p
    left join lateral (
      select jsonb_agg(to_jsonb(cm) - 'created_at' order by cm.active_ingredient_name) as monographs
        from public.clinical_monographs cm
       where cm.id = p.monograph_id
          or cm.id in (
            select mm.monograph_id
              from public.match_monographs(array(
                select part from public.ingredient_parts(p.hoat_chat_chinh) as ip(part)
              )) mm
          )
    ) m on true
   order by p.relevance desc, p.ten_thuoc, p.so_dang_ky, p.id;
$$;

revoke execute on function public.search_drug_dictionary(text, integer, integer)
  from public, anon;
grant execute on function public.search_drug_dictionary(text, integer, integer)
  to authenticated;

-- Fetch by DAV identity so a same-name product can never open the wrong entry.
-- Keep monograph matching identical to search; do not change find_drugs.
create or replace function public.get_drug_dictionary_entry(p_id uuid)
returns jsonb
language sql
stable
security invoker
set search_path = public, extensions
as $$
  select jsonb_build_object(
    'id', d.id, 'ten_thuoc', d.ten_thuoc,
    'hoat_chat_chinh', d.hoat_chat_chinh, 'ham_luong', d.ham_luong,
    'dang_bao_che', d.dang_bao_che, 'duong_dung', d.duong_dung,
    'so_dang_ky', d.so_dang_ky, 'cong_ty_san_xuat', d.cong_ty_san_xuat,
    'is_da_rut_so_dang_ky', d.is_da_rut_so_dang_ky, 'is_het_han', d.is_het_han,
    'indications', x.indications, 'dosage_instructions', x.dosage_instructions,
    'administration_instructions', x.administration_instructions,
    'contraindications', x.contraindications, 'side_effects', x.side_effects,
    'interactions', x.interactions, 'precautions', x.precautions,
    'source_url', x.source_url, 'monographs', coalesce(m.monographs, '[]'::jsonb)
  )
  from public.commercial_drugs d
  left join public.commercial_drug_details x on x.commercial_drug_id = d.id
  left join lateral (
    select jsonb_agg(to_jsonb(cm) - 'created_at' order by cm.active_ingredient_name) as monographs
      from public.clinical_monographs cm
     where cm.id = d.monograph_id
        or cm.id in (
          select mm.monograph_id
            from public.match_monographs(array(
              select part from public.ingredient_parts(d.hoat_chat_chinh) as ip(part)
            )) mm
        )
  ) m on true
  where d.id = p_id;
$$;

revoke execute on function public.get_drug_dictionary_entry(uuid) from public, anon;
grant execute on function public.get_drug_dictionary_entry(uuid) to authenticated;

commit;

-- =====================================================================================
-- READ-ONLY VERIFICATION QUERIES — run manually after each application
-- =====================================================================================
-- select count(*) as staged_rows from public.thuocbietduoc_import;
-- select count(*) as detail_rows from public.commercial_drug_details;
-- select coalesce(duong_dung, 'Chưa xác định') as route, count(*)
--   from public.commercial_drugs group by 1 order by 2 desc;
-- select * from public.search_drug_dictionary('Panadol', 20, 0);
-- select * from public.search_drug_dictionary('Paracetamol', 20, 0);
-- select * from public.search_drug_dictionary('<known registration number>', 20, 0);
-- select * from public.search_drug_dictionary('Paracetamol', 20, 20);
-- select public.get_drug_dictionary_entry('<DAV product uuid>');
-- select policyname, cmd from pg_policies
--  where tablename in ('commercial_drug_details', 'thuocbietduoc_import');
