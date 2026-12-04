-- 180_prescription_rx_fields (DFOI-496): mỗi dòng toa có thêm khoá `rx` — liều theo từng trường
-- (strength, dose, doseUnit, timesPerDay, days, quantity, quantityUnit, instructions, uncertain).
-- Luật ở private.prescription_rx_ok (app: Rx.error trong lib/features/orders/prescription_rx.dart).
-- Báo giá (159) giữ mọi khoá của dòng (`l.drug - 'unitPriceVnd'`) nên rx đi qua mà không đổi gì; DTO 160 trả nguyên dòng.
-- prescription_purchase_submit: thân 144 (live trùng md5 04/12) + hai chỗ đánh dấu DFOI-496.
-- Không cần deploy BE. App cũ không gửi rx: vẫn chạy như trước. Chạy lại được.
begin;

create or replace function private.prescription_rx_ok(p jsonb)
returns boolean language sql immutable set search_path = '' as $$
  select case
    when p is null then true
    when jsonb_typeof(p) <> 'object' then false
    else not exists (
      select 1 from jsonb_each(p) as e(k, v)
      where case e.k
        when 'strength' then not (jsonb_typeof(e.v) = 'string' and char_length(e.v #>> '{}') between 1 and 50)
        when 'doseUnit' then not (jsonb_typeof(e.v) = 'string' and char_length(e.v #>> '{}') between 1 and 20)
        when 'quantityUnit' then not (jsonb_typeof(e.v) = 'string' and char_length(e.v #>> '{}') between 1 and 20)
        when 'instructions' then not (jsonb_typeof(e.v) = 'string' and char_length(e.v #>> '{}') between 1 and 300)
        when 'dose' then case when jsonb_typeof(e.v) = 'number'
          then not ((e.v #>> '{}')::numeric > 0 and (e.v #>> '{}')::numeric <= 100) else true end
        when 'quantity' then case when jsonb_typeof(e.v) = 'number'
          then not ((e.v #>> '{}')::numeric > 0 and (e.v #>> '{}')::numeric <= 1000) else true end
        when 'timesPerDay' then case when jsonb_typeof(e.v) = 'number' and (e.v #>> '{}') ~ '^[0-9]{1,2}$'
          then not ((e.v #>> '{}')::int between 1 and 12) else true end
        when 'days' then case when jsonb_typeof(e.v) = 'number' and (e.v #>> '{}') ~ '^[0-9]{1,3}$'
          then not ((e.v #>> '{}')::int between 1 and 365) else true end
        when 'uncertain' then jsonb_typeof(e.v) <> 'boolean'
        else true end)
  end;
$$;
revoke all on function private.prescription_rx_ok(jsonb) from public, anon, authenticated;

create or replace function public.prescription_purchase_submit(p_id uuid, p_drugs jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_patient uuid := auth.uid();
begin
  if not exists (select 1 from public.users where id = v_patient and deleted_at is null) then
    raise exception 'forbidden: patient required';
  end if;
  if exists (select 1 from private.prescription_purchase_requests where id = p_id and patient_id = v_patient) then
    return;
  end if;
  if p_id is null or jsonb_typeof(p_drugs) is distinct from 'array' then
    raise exception 'invalid: prescription';
  end if;
  if jsonb_array_length(p_drugs) > 50 or exists (
    select 1 from jsonb_array_elements(p_drugs) d
    where jsonb_typeof(d) <> 'object'
      or nullif(btrim(d ->> 'name'), '') is null or char_length(d ->> 'name') > 250
      or char_length(d ->> 'details') > 500
      or not private.prescription_rx_ok(d -> 'rx')  -- DFOI-496
  ) then
    raise exception 'invalid: prescription lines';
  end if;
  if not exists (select 1 from storage.objects
    where bucket_id = 'prescription-purchase' and name = v_patient::text || '/' || p_id::text) then
    raise exception 'invalid: prescription image required';
  end if;

  insert into private.prescription_purchase_requests (id, patient_id, drugs)
  values (p_id, v_patient, (
    select coalesce(jsonb_agg(jsonb_build_object('name', btrim(d ->> 'name'),
      'details', btrim(d ->> 'details'))
      -- DFOI-496: giữ rx khi có (dòng không có rx giữ đúng dạng cũ).
      || case when coalesce(d -> 'rx', '{}'::jsonb) <> '{}'::jsonb
              then jsonb_build_object('rx', d -> 'rx') else '{}'::jsonb end
      order by n), '[]'::jsonb)
    from jsonb_array_elements(p_drugs) with ordinality x(d, n)
  ))
  on conflict (id) do nothing;
  if not exists (select 1 from private.prescription_purchase_requests where id = p_id and patient_id = v_patient) then
    raise exception 'conflict: prescription request';
  end if;
end;
$$;

notify pgrst, 'reload schema';
commit;

-- Kiểm:
-- 1. select private.prescription_rx_ok('{"dose":1.5,"doseUnit":"viên","days":7}'), private.prescription_rx_ok('{"dose":0}');  -- true, false
-- 2. scripts/payments/test180.sql
