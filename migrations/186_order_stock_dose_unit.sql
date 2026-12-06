-- 186 · Tồn kho thuốc từ đơn theo đơn vị liều (Khoa 06/12/2026). Chạy sau 185.
--
-- Trước: thuốc vào tủ với tồn = số mua bất kể quy cách. Dòng giỏ chép quy cách từ dược thư ("Hộp 10 vỉ x 10 viên")
-- và không có liều, nên mua 4 hộp → "còn 4 viên"; dòng toa quy cách Hộp/Vỉ không xếp được giờ cũng vậy.
-- Giờ tồn tính theo đơn vị liều: quy cách trùng đơn vị liều (Viên, Gói…) → số mua; quy cách ghi được số viên/gói/ống
-- mỗi đơn vị (private.pack_count, phương án đầu) → số mua × số đó; toa có liều + số lần → đủ liệu trình như S22;
-- còn lại → số mua như trước. App mới chỉ cho dược sĩ chọn quy cách đếm theo liều (bỏ Vỉ, Hộp); máy chủ không chặn
-- quy cách (app cũ vẫn gửi Hộp/Vỉ).
-- order_received: thân 185 (live trùng md5 06/12), một chỗ đổi. Không cần deploy BE hay bản app mới.
-- Đừng chạy lại 183/184/185 sau 186 (lỡ chạy thì chạy lại 186). Kiểm: scripts/payments/test186.sql
begin;

-- Số viên / gói / ống trong một đơn vị quy cách, chỉ hai mẫu: "N vỉ|chai|lọ|túi|tuýp|hộp x M viên|gói|ống" → N × M
-- ("Hộp 10 vỉ x 10 viên" → 100, "Hộp 1 chai x 100 viên" → 100), hoặc "N viên|gói|ống" ("Hộp 20 gói x 3g" → 20).
-- Chỉ phương án đầu (dược thư tách phương án bằng ; , xuống dòng hoặc "hoặc"). Không khớp ("Túi 100ml") → null.
-- Kiểm trên dược thư 06/12: 40.886/60.538 dòng đọc được, 10/11 dòng giỏ đã đặt.
create or replace function private.pack_count(p text)
returns numeric language sql immutable set search_path = '' as $$
  with a as (select lower(btrim((regexp_split_to_array(coalesce(p, ''), '[;,\n]|hoặc'))[1])) as s)
  select nullif(coalesce(
    (select m[1]::numeric * m[2]::numeric from a,
       regexp_match(a.s, '^[^0-9]*(\d+)\s*(?:vỉ|chai|lọ|túi|tuýp|hộp)\s*x\s*(\d+)\s*(?:viên|gói|ống)') m),
    (select m[1]::numeric from a, regexp_match(a.s, '^[^0-9]*(\d+)\s*(?:viên|gói|ống)') m)), 0);
$$;
revoke all on function private.pack_count(text) from public, anon, authenticated;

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
    -- 186: tồn theo đơn vị liều — trùng đơn vị → số mua; quy cách đếm được (Hộp 10 vỉ x 10 viên) → số mua × số viên;
    -- toa có liều + số lần → đủ liệu trình như S22; còn lại số mua.
    -- ponytail: Chai/Tuýp không ghi dung tích nên lấy liệu trình thay cho số mua; đủ cho nhắc sắp hết.
    v_stock := case
      when lower(btrim(coalesce(r.packaging, ''))) = lower(btrim(coalesce(r.rx ->> 'doseUnit', 'viên'))) then r.quantity
      when private.pack_count(r.packaging) is not null then r.quantity * private.pack_count(r.packaging)
      when coalesce(r.rx ? 'dose', false) and r.times is not null
        then (r.rx ->> 'dose')::numeric * r.times * coalesce((r.rx ->> 'days')::int, 30)
      else r.quantity end;
    -- Mua lại thuốc đang dùng: cùng liều + số lần → nạp thêm, giữ giờ; liều khác → ngưng thuốc cũ như "Ngưng"
    -- của app (161), tạo thuốc mới theo toa với tồn còn lại + số vừa mua, giữ lựa chọn chuông.
    -- 184: dòng theo toa có liều (dược sĩ đã xác nhận) → thuốc khoá liều, người dùng chỉ đổi giờ / chuông.
    -- 185: chỉ khoá khi thuốc có giờ uống (khoá mà chưa có giờ thì người dùng không bao giờ đặt được giờ).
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
             dose_locked = dose_locked or (v_lock and exists (
               select 1 from public.medication_schedules s where s.plan_id = v_old.id))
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
      coalesce(v_old.alarm_enabled, true), coalesce(v_old.remind_before, false), v_lock and v_timing is not null)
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

-- Kiểm: scripts/payments/test186.sql (khối DO tự raise để rollback, mọi khoá ok_* phải true).
