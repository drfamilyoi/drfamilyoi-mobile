-- 058 · medication_logs: một kiểu chữ cho status, taken_at đúng múi giờ, tuân thủ đúng giờ VN
--
-- Ba lỗi cùng làm sai nhật ký và tỉ lệ tuân thủ:
--
-- 1. status lẫn hoa/thường. Job 008/039 và RPC mark_medication_taken ghi PENDING/MISSED/TAKEN,
--    app (trước bản này) ghi 'taken'. Màn S49 so với 'missed' nên bỏ liều bị đếm là đúng giờ.
--    Chuẩn là chữ hoa. Trigger nâng chữ hoa cho bản app cũ còn ghi chữ thường; check chặn
--    mọi giá trị lạ khác.
--
-- 2. App cũ ghi taken_at bằng DateTime.now().toIso8601String() — không có múi giờ — nên
--    Postgres (session UTC) đọc 07:05 giờ VN thành 07:05 UTC, muộn 7 tiếng. Chỉ app cũ ghi
--    'taken' chữ thường, nên đúng những dòng đó được lùi 7 tiếng; job và RPC dùng now(),
--    không bị. Phải chạy bước này TRƯỚC khi nâng chữ hoa, không thì mất dấu.
--
-- 3. get_member_adherence so taken_at (timestamptz) với scheduled_date + scheduled_time
--    (timestamp, giờ VN) — Postgres coi vế sau là UTC, nên liều uống trễ tới 7 tiếng vẫn
--    là "đúng giờ". CURRENT_DATE cũng là ngày UTC. Hàm này chỉ có trên hosted, chưa từng
--    nằm trong migration nào: bản dưới giữ nguyên thân hàm, chỉ sửa hai chỗ múi giờ.
--
-- Chạy lại được.

-- 2 trước 1: dòng 'taken' chữ thường là dấu hiệu duy nhất của taken_at lệch.
update public.medication_logs
   set taken_at = taken_at - interval '7 hours'
 where status = 'taken'
   and taken_at is not null;

-- 1
update public.medication_logs
   set status = upper(status)
 where status is distinct from upper(status);

update public.medication_logs set status = 'PENDING' where status is null;

alter table public.medication_logs alter column status set default 'PENDING';
alter table public.medication_logs alter column status set not null;

create or replace function private.medication_logs_upper_status()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.status := upper(new.status);
  return new;
end;
$$;

drop trigger if exists medication_logs_upper_status on public.medication_logs;
create trigger medication_logs_upper_status
  before insert or update of status on public.medication_logs
  for each row execute function private.medication_logs_upper_status();

alter table public.medication_logs drop constraint if exists medication_logs_status_check;
alter table public.medication_logs add constraint medication_logs_status_check
  check (status in ('PENDING', 'TAKEN', 'MISSED', 'SKIPPED'));

-- 3
create or replace function public.get_member_adherence(p_member_id uuid, p_days integer)
returns jsonb
language plpgsql
as $$
DECLARE
    v_today DATE := (now() at time zone 'Asia/Ho_Chi_Minh')::date;
    v_start_date DATE;
    v_on_time INT := 0;
    v_late INT := 0;
    v_missed INT := 0;
    v_skipped INT := 0;
    v_recent_missed jsonb := '[]'::jsonb;
    v_weekly_trend jsonb := '[]'::jsonb;
BEGIN
    v_start_date := v_today - p_days;

    -- Giờ hẹn là giờ VN: đổi sang timestamptz trước khi so với taken_at.
    SELECT
        COALESCE(SUM(CASE WHEN l.status = 'TAKEN' AND l.taken_at <= ((l.scheduled_date + l.scheduled_time) at time zone 'Asia/Ho_Chi_Minh') + INTERVAL '30 minutes' THEN 1 ELSE 0 END), 0),
        COALESCE(SUM(CASE WHEN l.status = 'TAKEN' AND l.taken_at > ((l.scheduled_date + l.scheduled_time) at time zone 'Asia/Ho_Chi_Minh') + INTERVAL '30 minutes' THEN 1 ELSE 0 END), 0),
        COALESCE(SUM(CASE WHEN l.status = 'MISSED' THEN 1 ELSE 0 END), 0),
        COALESCE(SUM(CASE WHEN l.status = 'SKIPPED' THEN 1 ELSE 0 END), 0)
    INTO
        v_on_time, v_late, v_missed, v_skipped
    FROM public.medication_logs l
    JOIN public.medication_schedules s ON l.schedule_id = s.id
    JOIN public.medication_plans p ON s.plan_id = p.id
    WHERE p.patient_id = p_member_id
      AND l.scheduled_date >= v_start_date
      AND l.scheduled_date <= v_today;

    WITH missed_logs AS (
        SELECT l.scheduled_time, l.scheduled_date, l.status, s.plan_id
        FROM public.medication_logs l
        JOIN public.medication_schedules s ON l.schedule_id = s.id
        JOIN public.medication_plans p ON s.plan_id = p.id
        WHERE p.patient_id = p_member_id
          AND l.status IN ('MISSED', 'SKIPPED')
          AND l.scheduled_date >= v_start_date
          AND l.scheduled_date <= v_today
        ORDER BY l.scheduled_date DESC, l.scheduled_time DESC
        LIMIT 3
    )
    SELECT COALESCE(jsonb_agg(
        jsonb_build_object(
            'drug_name', COALESCE(p.custom_medicine_name, 'Thuốc'),
            'scheduled_time', ml.scheduled_time,
            'scheduled_date', ml.scheduled_date,
            'status', ml.status
        )
    ), '[]'::jsonb)
    INTO v_recent_missed
    FROM missed_logs ml
    JOIN public.medication_plans p ON ml.plan_id = p.id;

    WITH weeks AS (
        SELECT generate_series(0, 4) AS week_idx
    ),
    week_stats AS (
        SELECT
            (v_today - l.scheduled_date) / 7 AS week_idx,
            COUNT(*) AS total_doses,
            SUM(CASE WHEN l.status = 'TAKEN' AND l.taken_at <= ((l.scheduled_date + l.scheduled_time) at time zone 'Asia/Ho_Chi_Minh') + INTERVAL '30 minutes' THEN 1 ELSE 0 END) AS on_time_doses
        FROM public.medication_logs l
        JOIN public.medication_schedules s ON l.schedule_id = s.id
        JOIN public.medication_plans p ON s.plan_id = p.id
        WHERE p.patient_id = p_member_id
          AND l.scheduled_date >= v_today - 34
          AND l.scheduled_date <= v_today
        GROUP BY (v_today - l.scheduled_date) / 7
    )
    SELECT COALESCE(jsonb_agg(
        COALESCE(
            CASE WHEN ws.total_doses > 0 THEN (ws.on_time_doses * 100) / ws.total_doses ELSE 0 END,
            0
        ) ORDER BY w.week_idx DESC
    ), '[]'::jsonb)
    INTO v_weekly_trend
    FROM weeks w
    LEFT JOIN week_stats ws ON w.week_idx = ws.week_idx;

    RETURN jsonb_build_object(
        'on_time', v_on_time,
        'late', v_late,
        'missed', v_missed,
        'skipped', v_skipped,
        'recent_missed', v_recent_missed,
        'weekly_trend', v_weekly_trend
    );
END;
$$;

-- Kiểm tra: chỉ còn bốn giá trị chữ hoa; ghi chữ thường thì được nâng lên.
--   select status, count(*) from public.medication_logs group by 1;
--   select pg_get_constraintdef(oid) from pg_constraint where conname = 'medication_logs_status_check';
--   select tgname from pg_trigger where tgname = 'medication_logs_upper_status';
--   -- Không còn dòng nào "uống" sau lúc được tạo quá 1 tiếng (dấu hiệu lệch 7 tiếng):
--   select count(*) from public.medication_logs where taken_at > created_at + interval '1 hour';
