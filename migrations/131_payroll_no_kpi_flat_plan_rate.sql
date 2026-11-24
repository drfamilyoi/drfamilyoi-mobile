-- 131 · Bảng lương mới (DFOI-444; DFOI-377 cập nhật 22/11). Khoa, 24/11/2026.
--
-- (1) Mỗi lượt gọi theo gói trả dược sĩ cố định 30.000₫, bỏ mức 40.000₫ của lượt Vàng > 5 phút.
--     private.settle_plan_session (129) đọc hai cột dưới đây, nên chỉ đổi dữ liệu, không đổi hàm.
-- (2) Bỏ thưởng KPI: compute_kpi_bonus thành hàm rỗng. claim_due_payouts (101) vẫn `perform` nó, nên không phải
--     chép lại thân claim_due_payouts. Bảng pharmacist_kpi_results và các dòng KPI_BONUS cũ giữ nguyên (lịch sử).
-- (3) 70/30 trên giá riêng của dược sĩ: không đổi gì. Dòng CONSULTATION = số tiền thanh toán (giá khoá lúc mở
--     checkout, DFOI-443), claim_due_payouts chỉ trừ commission_rate (0.3) trên CONSULTATION/REVERSAL/ADJUSTMENT.
-- (4) Đơn thuốc không vào bảng lương: tiền đơn trả theo từng đơn (134, DFOI-458), không ghi pharmacist_earnings.
--
-- Không cần deploy BE hay bản app mới (app cũ vẫn hiện thẻ KPI của tháng trước tới khi cài bản mới).
-- Chạy lại được. Gỡ: đặt lại 20000/40000 và chạy lại khối compute_kpi_bonus của 101.
-- Kiểm: scripts/payments/test131.mjs

update public.platform_settings
   set plan_call_rate_vnd = 30000, plan_call_long_rate_vnd = 30000, updated_at = now();

create or replace function public.compute_kpi_bonus(p_now timestamptz default now())
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object('skipped', 'KPI bonus removed (DFOI-444)');
$$;
revoke execute on function public.compute_kpi_bonus(timestamptz) from public, anon, authenticated;
grant  execute on function public.compute_kpi_bonus(timestamptz) to service_role;

-- Kiểm:
--   select plan_call_rate_vnd, plan_call_long_rate_vnd from platform_settings;              → 30000, 30000
--   select public.compute_kpi_bonus();                                                       → {"skipped": ...}
--   select pg_get_functiondef('public.claim_due_payouts'::regproc) ~ 'compute_kpi_bonus';    → true (gọi hàm rỗng)
