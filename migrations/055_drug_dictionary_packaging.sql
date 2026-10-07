-- 055 · DFOI-50 expose DAV packaging in search and details.
-- Run manually AFTER 054. No CSV import or product data changes required.
-- Search wrapper calls the existing indexed search and joins only its page.
-- Original search signature and historical 052/053/054 remain compatible.
-- Reapply 054 then 055 after future 053 detail-enrichment reruns.
begin;

create or replace function public.search_drug_dictionary_with_packaging(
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
  source_url text, monographs jsonb, dong_goi text
)
language sql
stable
security invoker
set search_path = public, extensions
as $$
  select s.total_count, s.id, s.ten_thuoc, s.hoat_chat_chinh, s.ham_luong, s.dang_bao_che, s.duong_dung, s.so_dang_ky, s.cong_ty_san_xuat, s.is_da_rut_so_dang_ky, s.is_het_han, s.indications, s.dosage_instructions, s.administration_instructions, s.contraindications, s.side_effects, s.interactions, s.precautions, s.source_url, s.monographs, d.dong_goi::text
    from public.search_drug_dictionary(p_query, p_limit, p_offset) with ordinality s
    join public.commercial_drugs d on d.id = s.id
   order by s.ordinality;
$$;
revoke execute on function public.search_drug_dictionary_with_packaging(text, integer, integer) from public, anon;
grant execute on function public.search_drug_dictionary_with_packaging(text, integer, integer) to authenticated;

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
    'dong_goi', d.dong_goi,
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

-- Read-only checks after application:
-- select ten_thuoc, so_dang_ky, dong_goi
--   from public.search_drug_dictionary_with_packaging('Paracetamol', 20, 0);
-- select public.get_drug_dictionary_entry(id)->>'dong_goi'
--   from public.search_drug_dictionary_with_packaging('Paracetamol', 1, 0);
