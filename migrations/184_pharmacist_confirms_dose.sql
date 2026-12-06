-- 184 · Liều theo toa: dược sĩ xác nhận, người dùng không sửa (Khoa 06/12/2026). Chạy sau 183.
--
-- Đổi hướng so với 183 (183 khoá liều ngay khi người dùng gửi toa, người dùng sửa liều máy đọc trước khi gửi):
-- 1. Người dùng không sửa liều ở màn Gửi toa (app chỉ hiện liều máy đọc). Dược sĩ đối chiếu ảnh toa ở màn báo giá:
--    mỗi dòng bán (OTC/ETC) phải có `rxConfirmed: true`; dòng máy đọc sai thì dược sĩ gửi `rx` đã sửa, không cần lý do.
--    Dòng lưu `rxConfirmed`, và khi có sửa thì `rxOriginal` + `rxChange {by, at}`. App cũ không gửi rxConfirmed:
--    báo giá bị từ chối (`invalid: confirm each dosage against the prescription`) tới khi cài bản mới.
--    prescription_rx_locked cho đổi rx tới khi gửi báo giá (quote_delivery_fee_vnd còn null); sau đó khoá như 183.
--    prescription_purchase_quote_with_counter: thân 181 (live trùng md5 06/12), hai chỗ đánh dấu 184.
-- 2. order_received (thân 183, live trùng md5 06/12): thuốc từ dòng toa có liều mang `medication_plans.dose_locked`
--    (cả khi chỉ nạp thêm vào thuốc đang dùng). Thuốc mua từ giỏ không khoá.
-- 3. Thuốc dose_locked, người dùng gọi (auth.uid() có giá trị, kể cả chủ nhóm sửa hộ): trigger giữ nguyên tên, thuốc
--    dược thư, liều, cách dùng, ngày bắt đầu/kết thúc (không báo lỗi, app ẩn các ô đó); không thêm/xoá giờ uống
--    (`invalid: dosage follows the prescription…`). Vẫn đổi được giờ cụ thể, chế độ theo bữa, chuông, tồn kho, ngưng/xoá
--    thuốc. Người dùng không tự bật/tắt dose_locked. Máy chủ (BE gọi order_received) không bị chặn.
-- Không cần deploy BE. Chạy lại được. Đừng chạy lại 181/183 sau 184 (lỡ chạy thì chạy lại 184).
-- Kiểm: scripts/payments/test184.sql
begin;

alter table public.medication_plans add column if not exists dose_locked boolean not null default false;

create or replace function private.prescription_rx_locked()
returns trigger language plpgsql set search_path = '' as $$
begin
  -- 184: dược sĩ còn sửa được liều tới khi gửi báo giá.
  if old.quote_delivery_fee_vnd is null then return new; end if;
  if (select jsonb_agg(x.d -> 'rx' order by x.n)
        from jsonb_array_elements(coalesce(new.drugs, '[]'::jsonb)) with ordinality x(d, n))
     is distinct from
     (select jsonb_agg(x.d -> 'rx' order by x.n)
        from jsonb_array_elements(coalesce(old.drugs, '[]'::jsonb)) with ordinality x(d, n)) then
    raise exception 'invalid: dosage follows the prescription and cannot be changed';
  end if;
  return new;
end;
$$;

create or replace function public.prescription_purchase_quote_with_counter(
  p_id uuid, p_lines jsonb, p_delivery_fee_vnd integer, p_note text, p_counter_address text
)
returns void language plpgsql security definer set search_path = '' as $$
declare
  r private.prescription_purchase_requests%rowtype;
  v_drugs jsonb;
  v_counter_address text := nullif(btrim(p_counter_address), '');
begin
  if not private.plan_pharmacist_ok(auth.uid(), false) then
    raise exception 'forbidden: approved pharmacist required';
  end if;
  select * into r from private.prescription_purchase_requests
   where id = p_id and pharmacist_id = auth.uid()
     and status in ('REVIEWING', 'REVIEWED') for update;
  if not found then raise exception 'conflict: request not assigned'; end if;
  if jsonb_typeof(p_lines) is distinct from 'array' then
    raise exception 'invalid: choose a purchase method for each line';
  end if;
  if jsonb_array_length(p_lines) <> jsonb_array_length(r.drugs)
     or char_length(p_note) > 1000
     or (jsonb_array_length(p_lines) = 0 and nullif(btrim(p_note), '') is null)
     or exists (select 1 from jsonb_array_elements(p_lines) l
       where l ->> 'classification' is null or l ->> 'classification' not in ('OTC','ETC','NONE')) then  -- DFOI-497: NONE
    raise exception 'invalid: choose a purchase method for each line';
  end if;
  -- DFOI-497: "Không bán" phải kèm lời nhắn giải thích cho người dùng.
  if exists (select 1 from jsonb_array_elements(p_lines) l where l ->> 'classification' = 'NONE')
     and nullif(btrim(p_note), '') is null then
    raise exception 'invalid: explain in the note why a line is not sold';
  end if;
  -- 184: dược sĩ xác nhận liều của mọi dòng bán (OTC/ETC) đúng với toa; sửa cho khớp toa không cần lý do.
  if exists (select 1 from jsonb_array_elements(p_lines) l
    where l ->> 'classification' in ('OTC', 'ETC') and l -> 'rxConfirmed' is distinct from 'true'::jsonb)
  then raise exception 'invalid: confirm each dosage against the prescription'; end if;
  if exists (
    select 1 from jsonb_array_elements(r.drugs) with ordinality as l(drug, n)
    join jsonb_array_elements(p_lines) with ordinality as q(line, n) using (n)
    where q.line ? 'rx' and q.line -> 'rx' is distinct from coalesce(l.drug -> 'rx', '{}'::jsonb)
      and not private.prescription_rx_ok(q.line -> 'rx')
  ) then raise exception 'invalid: dosage values'; end if;
  if exists (select 1 from jsonb_array_elements(p_lines) l
    where l ->> 'classification' <> 'NONE'  -- DFOI-497: NONE không có quy cách
      and (nullif(btrim(l ->> 'packaging'), '') is null
       or char_length(btrim(l ->> 'packaging')) > 250)) then
    raise exception 'invalid: choose a unit for each line';
  end if;
  if exists (select 1 from jsonb_array_elements(p_lines) l where l ->> 'classification' = 'ETC') then
    if v_counter_address is null or char_length(v_counter_address) > 500 then
      raise exception 'invalid: pharmacy address required (up to 500 characters)';
    end if;
  else
    v_counter_address := null;
  end if;
  if p_delivery_fee_vnd is null or p_delivery_fee_vnd not between 0 and 100000 then  -- DFOI-498
    raise exception 'invalid: delivery fee 0 to 100,000';
  end if;
  if exists (
    select 1 from jsonb_array_elements(r.drugs) with ordinality as l(drug,n)
    join jsonb_array_elements(p_lines) with ordinality as q(line,n) using (n)
    where q.line ->> 'classification' = 'OTC' and private.prescription_counter_only(l.drug)
  ) then raise exception 'invalid: only approved prescription lines can be ordered online'; end if;
  if exists (
    select 1 from jsonb_array_elements(p_lines) l
    where l ->> 'classification' = 'OTC'
      and coalesce(l ->> 'unitPriceVnd', '') !~ '^[1-9][0-9]{0,8}$'
  ) then raise exception 'invalid: prescription quote requires packaging and prices'; end if;
  if exists (select 1 from jsonb_array_elements(p_lines) l
    where l ->> 'classification' = 'OTC' and (l ->> 'unitPriceVnd')::int > 100000000) then
    raise exception 'invalid: prescription quote requires packaging and prices';
  end if;
  select coalesce(jsonb_agg(
      case q.line ->> 'classification'
        when 'OTC' then (l.drug - 'unitPriceVnd') || jsonb_build_object('classification', 'OTC',
             'packaging', btrim(q.line ->> 'packaging'), 'unitPriceVnd', (q.line ->> 'unitPriceVnd')::integer)
        when 'ETC' then (l.drug - 'unitPriceVnd') || jsonb_build_object('classification', 'ETC',
             'packaging', btrim(q.line ->> 'packaging'))
        else (l.drug - 'unitPriceVnd' - 'packaging') || jsonb_build_object('classification', 'NONE') end
      -- 184: dược sĩ sửa cho khớp toa. rxOriginal giữ bản máy đọc / người dùng gửi.
      || case when q.line ? 'rx' and q.line -> 'rx' is distinct from coalesce(l.drug -> 'rx', '{}'::jsonb)
           then jsonb_build_object('rx', q.line -> 'rx',
             'rxOriginal', coalesce(l.drug -> 'rxOriginal', l.drug -> 'rx', '{}'::jsonb),
             'rxChange', jsonb_build_object('by', auth.uid(), 'at', now()))
           else '{}'::jsonb end
      || case when q.line ->> 'classification' in ('OTC', 'ETC')
           then jsonb_build_object('rxConfirmed', true) else '{}'::jsonb end
      order by l.n
    ), '[]'::jsonb) into v_drugs
  from jsonb_array_elements(r.drugs) with ordinality as l(drug,n)
  join jsonb_array_elements(p_lines) with ordinality as q(line,n) using (n);
  if r.quote_delivery_fee_vnd is not null then
    if r.quote_delivery_fee_vnd = p_delivery_fee_vnd and r.drugs = v_drugs
       and r.review_note is not distinct from nullif(btrim(p_note), '')
       and r.counter_address is not distinct from v_counter_address then
      return;
    end if;
    raise exception 'conflict: prescription already quoted';
  end if;
  if r.status = 'REVIEWED' and not exists (
    select 1 from jsonb_array_elements(r.drugs) l
    where l ->> 'classification' is distinct from 'ETC'
  ) then raise exception 'conflict: prescription already reviewed'; end if;
  if exists (select 1 from public.orders o where o.prescription_id = r.id) then
    raise exception 'conflict: prescription already ordered';
  end if;
  update private.prescription_purchase_requests
   set status = 'REVIEWED', drugs = v_drugs, review_note = nullif(btrim(p_note), ''),
       quote_delivery_fee_vnd = p_delivery_fee_vnd, counter_address = v_counter_address
   where id = r.id;
  insert into public.notifications (user_id, category, type, title, body, data)
  values (r.patient_id, 'GENERAL', 'PRESCRIPTION_PURCHASE_REVIEWED', 'Đã có kết quả tư vấn toa',
    'Mở toa để xem cách mua và báo giá của nhà thuốc.',
    jsonb_build_object('type', 'PRESCRIPTION_PURCHASE_REVIEWED', 'prescriptionId', r.id, 'recipientId', r.patient_id));
end;
$$;

create or replace function public.order_received(p_actor uuid, p_order uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  o         public.orders%rowtype;
  r         record;
  v_now     timestamptz := now();
  v_today   date := (now() at time zone 'Asia/Ho_Chi_Minh')::date;
  v_patient uuid;
  v_b       time;
  v_l       time;
  v_d       time;
  v_text    text;
  v_timing  text;
  v_offset  integer;
  v_stock   numeric;
  v_plan    uuid;
  v_old     public.medication_plans%rowtype;
  v_lock    boolean;
  v_n       integer := 0;
  v_s       integer := 0;
begin
  select * into o from public.orders where id = p_order for update;
  if not found or o.user_id is distinct from p_actor then raise exception 'not found: order'; end if;
  if o.status <> 'SHIPPING' then raise exception 'conflict: order is %', o.status; end if;
  update public.order_pharmacy_history set closed_at = v_now, outcome = 'DELIVERED'
   where order_id = o.id and pharmacist_id = o.pharmacist_id and closed_at is null;
  perform private.end_order_chat(o.session_id, v_now);
  update public.orders set status = 'DELIVERED', delivered_at = v_now, updated_at = v_now where id = o.id returning * into o;
  v_patient := coalesce(o.for_member_id, o.user_id);
  select h.breakfast_time, h.lunch_time, h.dinner_time into v_b, v_l, v_d
    from public.health_profiles h where h.user_id = v_patient;
  v_b := coalesce(v_b, time '07:00');
  v_l := coalesce(v_l, time '11:30');
  v_d := coalesce(v_d, time '18:30');
  for r in
    select i.commercial_drug_id, i.drug_name, i.quantity, i.packaging, i.prescription_line_index, x.rx,
           (x.rx ->> 'timesPerDay')::int as times
      from public.order_items i
      cross join lateral (select private.order_item_rx(i.order_id, i.prescription_line_index, i.rx) as rx) x
     where i.order_id = o.id and i.available
  loop
    -- Cùng thứ tự với mealTimingOf (app): "ngủ" trước, rồi sau / trước / trong khi ăn.
    v_text := lower(coalesce(r.rx ->> 'instructions', ''));
    v_timing := case
      when not coalesce(r.rx ? 'dose', false) or r.times is null or r.times > 3 then null
      when v_text ~ 'trước (khi )?ngủ|truoc (khi )?ngu' then null
      when v_text ~ 'sau (khi )?ăn|sau (khi )?an\M' then 'Sau ăn'
      when v_text ~ 'trước (khi )?ăn|truoc (khi )?an\M' then 'Trước ăn'
      when v_text ~ 'trong (khi )?ăn|trong bữa' then 'Trong khi ăn'
      else 'Sau ăn' end;
    v_offset := case v_timing when 'Trước ăn' then -30 when 'Trong khi ăn' then 0 else 30 end;
    -- ponytail: quy cách khác "Viên" không quy đổi ra viên được; đủ liệu trình như S22.
    v_stock := case when v_timing is not null and lower(btrim(coalesce(r.packaging, ''))) <> 'viên'
                    then (r.rx ->> 'dose')::numeric * r.times * coalesce((r.rx ->> 'days')::int, 30)
                    else r.quantity end;
    -- Mua lại thuốc đang dùng: cùng liều + số lần → nạp thêm, giữ giờ; liều khác → ngưng thuốc cũ như "Ngưng"
    -- của app (161), tạo thuốc mới theo toa với tồn còn lại + số vừa mua, giữ lựa chọn chuông.
    -- 184: dòng theo toa có liều (dược sĩ đã xác nhận) → thuốc khoá liều, người dùng chỉ đổi giờ / chuông.
    v_lock := r.prescription_line_index is not null and coalesce(r.rx ? 'dose', false);
    v_old := null;
    select * into v_old from public.medication_plans m
     where m.patient_id = v_patient and m.status = 'ACTIVE' and m.end_date >= v_today
       and private.medication_name_key(m.custom_medicine_name) = private.medication_name_key(r.drug_name)
     order by m.created_at limit 1;
    if v_old.id is not null and (not coalesce(r.rx ? 'dose', false) or (
         -- ponytail: so số đầu của chuỗi liều cũ ("1 viên", "1 (Viên)" của S19), không so đơn vị.
         replace(substring(v_old.dosage from '^\s*([0-9]+(?:[.,][0-9]+)?)'), ',', '.')::numeric
           is not distinct from (r.rx ->> 'dose')::numeric
         and (select count(*) from public.medication_schedules s where s.plan_id = v_old.id) = r.times)) then
      update public.medication_plans
         set stock_quantity = coalesce(stock_quantity, 0) + v_stock,
             end_date = case when r.rx ? 'days' and end_date <> date '9999-12-31'
                             then greatest(end_date, v_today + (r.rx ->> 'days')::int - 1) else end_date end,
             dose_locked = dose_locked or v_lock
       where id = v_old.id;
      v_n := v_n + 1;
      if exists (select 1 from public.medication_schedules s where s.plan_id = v_old.id) then v_s := v_s + 1; end if;
      continue;
    end if;
    if v_old.id is not null then
      update public.medication_plans
         set status = 'COMPLETED', tracking_ended_at = v_now, alarm_enabled = false, remind_before = false
       where id = v_old.id;
      delete from public.medication_logs l using public.medication_schedules s
       where l.schedule_id = s.id and s.plan_id = v_old.id and l.status = 'PENDING' and l.taken_at is null
         and l.scheduled_date + l.scheduled_time >= (v_now at time zone 'Asia/Ho_Chi_Minh');
      v_stock := v_stock + greatest(coalesce(v_old.stock_quantity, 0), 0);
    end if;
    insert into public.medication_plans (patient_id, commercial_drug_id, custom_medicine_name, dosage, instructions,
                                         stock_quantity, start_date, end_date, status, schedule_mode, meal_offset_minutes,
                                         alarm_enabled, remind_before, dose_locked)
    values (v_patient, r.commercial_drug_id, r.drug_name,
      case when r.rx ? 'dose' then left(concat_ws(' ', r.rx ->> 'dose', r.rx ->> 'doseUnit'), 100) else '1' end,
      case when v_timing is not null then 'Bữa ăn: ' || v_timing
           else concat_ws(' ',
             case when r.rx ? 'timesPerDay' then 'Ngày ' || (r.rx ->> 'timesPerDay') || ' lần.' end,
             case when nullif(btrim(r.rx ->> 'instructions'), '') is not null
                  then rtrim(btrim(r.rx ->> 'instructions'), '.') || '.' end,
             'Thêm tự động từ đơn ' || private.order_code(o) || '. Mở thuốc để đặt giờ uống.') end,
      v_stock, v_today,
      case when r.rx ? 'days' then v_today + (r.rx ->> 'days')::int - 1 else date '9999-12-31' end,
      'ACTIVE',
      case when v_timing is null then 'CUSTOM' else 'MEAL' end,
      case when v_timing is not null then v_offset end,
      coalesce(v_old.alarm_enabled, true), coalesce(v_old.remind_before, false), v_lock)
    returning id into v_plan;
    v_n := v_n + 1;
    if v_timing is not null then
      insert into public.medication_schedules (plan_id, reminder_time, meal)
      select v_plan, m.t + make_interval(mins => v_offset), m.meal
        from (values (1, 'BREAKFAST', v_b), (2, 'LUNCH', v_l), (3, 'DINNER', v_d)) m(k, meal, t)
       where m.k = any (case r.times when 1 then array[1] when 2 then array[1, 3] else array[1, 2, 3] end);
      v_s := v_s + 1;
    end if;
  end loop;
  return private.order_dto(o) || jsonb_build_object('addedPlans', v_n, 'scheduledPlans', v_s,
    'pushes', private.order_push(o.pharmacist_id, 'Khách đã nhận hàng',
                                 'Đơn ' || private.order_code(o) || ' đã giao xong.', 'ORDER_DELIVERED', o.id));
end;
$$;

create or replace function private.medication_plan_dose_lock()
returns trigger language plpgsql set search_path = '' as $$
begin
  if auth.uid() is null then return new; end if;  -- máy chủ: order_received qua BE
  if tg_op = 'INSERT' then
    new.dose_locked := false;
    return new;
  end if;
  if old.dose_locked then
    new.custom_medicine_name := old.custom_medicine_name;
    new.commercial_drug_id := old.commercial_drug_id;
    new.dosage := old.dosage;
    new.instructions := old.instructions;
    new.frequency_type := old.frequency_type;
    new.start_date := old.start_date;
    new.end_date := old.end_date;
  end if;
  new.dose_locked := old.dose_locked;
  return new;
end;
$$;
drop trigger if exists medication_plan_dose_lock on public.medication_plans;
create trigger medication_plan_dose_lock before insert or update on public.medication_plans
  for each row execute function private.medication_plan_dose_lock();

create or replace function private.medication_schedule_dose_lock()
returns trigger language plpgsql set search_path = '' as $$
begin
  if auth.uid() is not null and exists (
    select 1 from public.medication_plans p
     where p.id in (new.plan_id, old.plan_id) and p.dose_locked and p.status = 'ACTIVE'
  ) then
    raise exception 'invalid: dosage follows the prescription and cannot be changed' using hint = 'DOSE_LOCKED';
  end if;
  return coalesce(new, old);
end;
$$;
drop trigger if exists medication_schedule_dose_lock on public.medication_schedules;
create trigger medication_schedule_dose_lock before insert or delete or update of plan_id on public.medication_schedules
  for each row execute function private.medication_schedule_dose_lock();

revoke all on function private.medication_plan_dose_lock(), private.medication_schedule_dose_lock()
  from public, anon, authenticated;

notify pgrst, 'reload schema';
commit;

-- Kiểm: scripts/payments/test184.sql (khối DO tự raise để rollback, mọi khoá ok_* phải true).
