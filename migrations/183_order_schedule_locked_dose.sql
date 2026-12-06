-- 183 · Đơn thuốc về lịch uống, liều khoá theo toa (Khoa 05/12/2026). Chạy sau 182.
--
-- 1. Liều khoá từ lúc người dùng gửi toa — đè phần sửa liều của DFOI-497 (181/182). Người dùng vẫn đối chiếu
--    và sửa liều máy đọc ở màn Gửi toa trước khi gửi (prescription_purchase_submit, 180, không đổi). Sau đó:
--    * private.prescription_purchase_requests: rx của từng dòng toa không đổi được (prescription_rx_locked).
--    * public.order_items: rx / rx_original / rx_reason không đổi được sau khi tạo (order_items_rx_locked).
--    Báo giá toa (181) hay order_price (182) gửi rx khác → `invalid: dosage follows the prescription…` (BE 400).
--    Liều đã chỉnh trước 183 giữ nguyên. Số lượng không khoá: mua ít hơn toa ở giỏ (S65) như cũ.
-- 2. order_received (thân 182): thuốc có liều + 1–3 lần/ngày vào lịch uống ngay, theo bữa (MEAL) với giờ ăn
--    của người uống (health_profiles, mặc định 07:00/11:30/18:30): 1 lần sáng; 2 lần sáng + tối; 3 lần cả ba.
--    Bữa đọc từ cách dùng: "trước ăn" −30, "trong khi ăn" 0, còn lại "sau ăn" +30 (mặc định của S19).
--    "Trước khi ngủ", > 3 lần/ngày, thiếu liều hoặc số lần: như 182 (chưa có giờ, "Mở thuốc để đặt giờ uống").
--    Số còn lại của thuốc có giờ: số viên đã mua khi quy cách là "Viên", không thì đủ cả liệu trình
--    (liều × lần × ngày, không ghi số ngày thì 30 — như S22).
--    Người uống đã có thuốc ACTIVE cùng tên (khoá tên của 164; trước 183 "Đã nhận hàng" lỗi vì trigger này):
--      * dòng không có liều, hoặc cùng liều mỗi lần + số lần/ngày (= số giờ uống) → cộng tồn kho, giữ giờ tự đặt,
--        ngày kết thúc kéo tới hết liệu trình mới nếu dài hơn;
--      * liều khác → ngưng thuốc cũ như "Ngưng" của app (161: COMPLETED + tracking_ended_at, tắt chuông, bỏ liều
--        chờ từ giờ trở đi; lịch sử giữ nguyên), tạo thuốc mới theo toa với tồn còn lại + số vừa mua, giữ chuông.
--    Dòng giỏ có quy cách lấy từ dược thư (trigger order_item_packaging, "Hộp 10 vỉ x 10 viên"), nên tồn kho của
--    thuốc có giờ thường là cả liệu trình; chỉ dòng toa dược sĩ chọn "Viên" mới lấy đúng số viên đã mua.
--    Trả thêm `scheduledPlans` = số thuốc (mới hoặc đã có) đang có giờ uống.
-- Không cần deploy BE (/received và /price chuyển nguyên). App cũ: chỉnh liều bị từ chối với lỗi trên.
-- Đừng chạy lại 182 sau 183 (mất lịch uống; lỡ chạy thì chạy lại 183).
-- Gỡ: chạy lại 182, rồi
--   drop trigger order_items_rx_locked on public.order_items;
--   drop trigger prescription_rx_locked on private.prescription_purchase_requests;
-- Kiểm: scripts/payments/test183.sql
begin;

create or replace function private.order_items_rx_locked()
returns trigger language plpgsql set search_path = '' as $$
begin
  if new.rx is distinct from old.rx or new.rx_original is distinct from old.rx_original
     or new.rx_reason is distinct from old.rx_reason then
    raise exception 'invalid: dosage follows the prescription and cannot be changed';
  end if;
  return new;
end;
$$;
drop trigger if exists order_items_rx_locked on public.order_items;
create trigger order_items_rx_locked before update of rx, rx_original, rx_reason on public.order_items
  for each row execute function private.order_items_rx_locked();

create or replace function private.prescription_rx_locked()
returns trigger language plpgsql set search_path = '' as $$
begin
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
drop trigger if exists prescription_rx_locked on private.prescription_purchase_requests;
create trigger prescription_rx_locked before update of drugs on private.prescription_purchase_requests
  for each row execute function private.prescription_rx_locked();

revoke all on function private.order_items_rx_locked(), private.prescription_rx_locked()
  from public, anon, authenticated;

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
    select i.commercial_drug_id, i.drug_name, i.quantity, i.packaging, x.rx,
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
                             then greatest(end_date, v_today + (r.rx ->> 'days')::int - 1) else end_date end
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
                                         alarm_enabled, remind_before)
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
      coalesce(v_old.alarm_enabled, true), coalesce(v_old.remind_before, false))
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

notify pgrst, 'reload schema';
commit;

-- Kiểm: scripts/payments/test183.sql (khối DO tự raise để rollback, mọi khoá ok_* phải true).
