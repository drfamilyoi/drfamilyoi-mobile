-- 107_calls_five_minutes.sql — mọi cuộc gọi dùng lượt 5 phút (Khoa, 10/11/2026).
--
-- Một lượt = 5 phút cho mọi gói: lượt thử (FREE), "Gia đình là số 1" và "Sức khỏe là Vàng" (trước đây 10 phút).
-- Gia hạn (099) vẫn trừ thêm 1 lượt và thêm đúng call_minutes = 5 phút. Phút đọc từ gói lúc giữ lượt
-- (quota_reserve / quota_hold_booking), nên áp dụng ngay cho phiên mới; phiên đang mở giữ call_minutes cũ.
-- Hệ quả: mỗi lượt ≤ 300 s nên dược sĩ luôn nhận plan_call_rate_vnd (20.000₫); mức 40.000₫ của 099 (> 5 phút)
-- không còn xảy ra. Không đổi hàm, không cần deploy BE/app (app đọc maxCallMinutes / callMinutes từ máy chủ).
-- Chạy lại 096 sau 107 thì Vàng về 10 phút — chạy lại 107. Chạy lại được.

update public.subscription_packages set max_call_minutes = 5 where max_call_minutes <> 5;

-- Kiểm (SQL editor):
--   select code, max_call_minutes from public.subscription_packages order by code;   → FAMILY 5, FREE 5, GOLD 5
