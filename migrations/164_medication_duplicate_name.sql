-- 164 · DFOI-487: một người không có hai thuốc đang dùng cùng tên.
--
-- Thêm tay ở S19, sửa tên ở S19, hay lưu từ đơn quét ở S22 (lưu riêng hoặc cả lô): tên trùng với một
-- thuốc đang dùng của cùng người thì bị từ chối, không lưu gì. App ghi thẳng medication_plans, nên chỗ
-- kiểm duy nhất là trigger này; S22 vẫn tự bỏ chọn trước cho đẹp, nhưng không cần.
--
--   * "Đang dùng" như mọi chỗ khác (medication-check của BE): status ACTIVE và end_date >= hôm nay (giờ VN).
--     Thuốc đã ngưng / đã hết liệu trình không tính — thêm lại một đợt mới được.
--   * So tên bỏ dấu, hoa thường và mọi khoảng trắng ("Paracetamol" = " paracetamol " = "PARA CETAMOL"),
--     như _key của S22 (foldVietnamese + bỏ khoảng trắng).
--   * Theo từng người (patient_id): chủ nhóm thêm cho thành viên thì so với thuốc của thành viên đó.
--   * Lỗi: errcode 23505 (PostgREST trả 409), hint 'MED_017' — app đọc hint (DuplicateMedication).
--   * Hàng trùng có sẵn trước 164 giữ nguyên; chỉ bị chặn khi sửa tên/trạng thái của chính nó thành trùng.
--     Sửa liều, giờ, tồn kho của một hàng trùng cũ vẫn được.
--
-- Chạy lại được. Không cần deploy BE. Chạy trước hay sau bản app đều được: app cũ gặp lỗi thì báo
-- "Chưa lưu được — kiểm tra kết nối mạng" (không lưu trùng, chỉ thông báo sai).

create or replace function private.medication_name_key(p_name text)
returns text
language sql
stable
set search_path = ''
as $$
  select lower(extensions.unaccent(regexp_replace(coalesce(p_name, ''), '\s', '', 'g')));
$$;

create or replace function private.reject_duplicate_medication()
returns trigger
language plpgsql
security definer -- thấy mọi thuốc của người đó, kể cả khi RLS của người gọi hẹp hơn
set search_path = ''
as $$
declare
  v_today date := (now() at time zone 'Asia/Ho_Chi_Minh')::date;
  v_key text := private.medication_name_key(new.custom_medicine_name);
begin
  if new.status is distinct from 'ACTIVE' or new.end_date < v_today or v_key = '' then
    return new;
  end if;
  -- Trigger BEFORE chạy trước WITH CHECK của RLS và hàm này là security definer: không trả lời cho
  -- người không được ghi thuốc của patient_id này, nếu không MED_017 thành cách dò thuốc người khác
  -- đang dùng (chèn patient_id của họ + tên đoán). Im lặng ở đây, RLS ("plans write editable", cùng
  -- hàm) từ chối sau. service_role (auth.uid() null) đi qua.
  if auth.uid() is not null and not private.can_edit_patient(new.patient_id) then
    return new;
  end if;
  -- Sửa mà không đổi gì liên quan (liều, giờ, tồn kho…): không kiểm, để hàng trùng cũ vẫn sửa được.
  if tg_op = 'UPDATE'
     and old.patient_id = new.patient_id
     and old.status = 'ACTIVE' and old.end_date >= v_today
     and private.medication_name_key(old.custom_medicine_name) = v_key then
    return new;
  end if;
  -- Hai lần lưu cùng lúc (bấm đúp, hai máy) không cùng lọt qua.
  perform pg_advisory_xact_lock(hashtextextended('medication_plans:' || new.patient_id::text, 0));
  if exists (
    select 1 from public.medication_plans m
    where m.patient_id = new.patient_id
      and m.id <> new.id
      and m.status = 'ACTIVE'
      and m.end_date >= v_today
      and private.medication_name_key(m.custom_medicine_name) = v_key
  ) then
    raise exception 'conflict: duplicate medication %', new.custom_medicine_name
      using errcode = '23505', hint = 'MED_017';
  end if;
  return new;
end;
$$;

revoke all on function private.medication_name_key(text), private.reject_duplicate_medication()
  from public, anon, authenticated;

drop trigger if exists reject_duplicate_medication on public.medication_plans;
create trigger reject_duplicate_medication
  before insert or update of custom_medicine_name, status, end_date, patient_id on public.medication_plans
  for each row execute function private.reject_duplicate_medication();

-- Gỡ:
--   drop trigger if exists reject_duplicate_medication on public.medication_plans;
--   drop function if exists private.reject_duplicate_medication(), private.medication_name_key(text);

-- Kiểm (rollback, không để lại gì) — trên một người dùng thật có ít nhất một thuốc đang dùng:
--   begin;
--   insert into public.medication_plans (patient_id, custom_medicine_name, dosage, frequency_type,
--     stock_quantity, start_date, end_date, status)
--   select patient_id, '  ' || upper(custom_medicine_name) || ' ', dosage, 'daily', 1, current_date,
--     current_date + 1, 'ACTIVE'
--   from public.medication_plans
--   where status = 'ACTIVE' and end_date >= current_date limit 1;
--   -- → ERROR 23505 conflict: duplicate medication …, HINT MED_017
--   rollback;
