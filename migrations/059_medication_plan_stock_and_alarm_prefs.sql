-- 059 · medication_plans: tồn kho số thập phân, lưu lựa chọn chuông, quy ước "dài hạn"
--
-- S19 (đợt 2):
--
-- 1. Liều nửa viên (½ Amlodipine) và thuốc nước (5 ml) phải trừ kho được 0,5 / 5 — cột
--    integer không chứa nổi. Không hàm nào trong DB đọc stock_quantity (kiểm 08/10/2026:
--    claim_due_reminders, claim_missed_dose_alerts, get_daily_medication_timeline,
--    mark_medication_taken), nên đổi kiểu an toàn. Đơn vị của tồn kho là đơn vị của liều,
--    ghi trong dosage: "1,5 viên (Viên nén)", "5 ml (Siro / Dung dịch)", "10 UI (Thuốc tiêm)".
--
-- 2. "Nhắc trước 5 phút" và "Chuông báo thức" trước đây chỉ nằm trong form: mở sửa lại
--    thấy giá trị mặc định, và resyncAlarms() không dựng lại được chuông nhắc trước.
--    alarm_enabled = false: không có chuông trên máy; job 008 vẫn gửi push như mọi thuốc.
--
-- 3. Thuốc dài hạn (huyết áp, tiểu đường) dùng end_date = '9999-12-31' — không thêm cột,
--    không đổi null-ability: job 008, get_daily_medication_timeline và mark_medication_taken
--    đều lọc `between start_date and end_date`, end_date null sẽ làm thuốc biến mất khỏi
--    cả ba. App đọc năm 9999 là "Dài hạn" (MedicationTasks.longTermEnd).
--
-- Chạy lại được.

alter table public.medication_plans
  alter column stock_quantity type numeric(10, 2) using stock_quantity::numeric(10, 2),
  alter column stock_quantity set default 0;

alter table public.medication_plans
  add column if not exists remind_before boolean not null default false,
  add column if not exists alarm_enabled boolean not null default true;

comment on column public.medication_plans.stock_quantity is
  'Số lượng còn lại, cùng đơn vị với liều trong dosage (viên, gói, ml, UI, giọt, lần).';
comment on column public.medication_plans.end_date is
  'Ngày cuối liệu trình (gồm cả ngày đó). 9999-12-31 = dùng dài hạn.';
comment on column public.medication_plans.remind_before is
  'Báo thức thêm 5 phút trước mỗi cữ (S19).';
comment on column public.medication_plans.alarm_enabled is
  'Có báo thức trên máy (S19). false: chỉ còn push nhắc của job 008.';

-- Kiểm tra:
--   select column_name, data_type, numeric_scale, column_default, is_nullable
--     from information_schema.columns
--    where table_name = 'medication_plans'
--      and column_name in ('stock_quantity', 'remind_before', 'alarm_enabled');
--   -- numeric / 2 / 0 / YES, boolean / false / NO, boolean / true / NO
