-- 107_calls_ten_minutes.sql — một lượt gọi = 10 phút cho mọi gói (Khoa, 10/11/2026).
--
-- Một lượt như nhau ở mọi nơi: lượt thử (FREE), "Gia đình là số 1" (trước 5 phút) và "Sức khỏe là Vàng" (đã 10).
-- Quỹ thời gian tính theo phiên (099): mọi cuộc gọi trong phiên dùng chung call_minutes × số lượt; hết quỹ thì
-- app đếm ngược từ 1:30 rồi tự gác máy, cron plan-calls cắt cuộc gọi và kết thúc phiên. Gia hạn vẫn +1 lượt, +10 phút.
-- Phút đọc từ gói lúc giữ lượt (quota_reserve / quota_hold_booking) nên áp dụng ngay cho phiên mới, kể cả túi
-- đã cấp trong chu kỳ này; phiên đang mở giữ call_minutes cũ.
-- Tiền dược sĩ (099, không đổi): mỗi lượt ≤ 5 phút 20.000₫, quá 5 phút 40.000₫ — giờ áp dụng cho mọi gói.
-- Không đổi hàm, không cần deploy BE. Chạy lại 096 thì chạy lại 107. Chạy lại được.

update public.subscription_packages set max_call_minutes = 10 where max_call_minutes <> 10;

-- Kiểm (SQL editor):
--   select code, max_call_minutes from public.subscription_packages order by code;   → FAMILY 10, FREE 10, GOLD 10
