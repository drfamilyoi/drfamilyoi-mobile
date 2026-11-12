-- 109_plan_calls_cron.sql — đặt lịch cron 'plan-calls' mỗi phút (DFOI-377/376), việc 099 dặn mà chưa ai làm.
--
-- Không có cron này thì trên live:
--   * phiên dùng lượt không bao giờ tự kết thúc (rảnh 2 phút sau nhận / sau cuộc gọi cuối),
--   * cuộc gọi không bị cắt ở giới hạn 5/10 phút của gói,
--   * phiên đặt lịch bằng lượt (106) không ai vào thì không được trả lượt (BOOKING_NO_SHOW),
--   * yêu cầu ghép nhanh quá 3 phút vẫn nằm OPEN trong bảng (đọc vẫn coi là EXPIRED, nên chỉ là dọn dẹp).
-- BE `POST /jobs/plan-calls` (CallController) gọi claim_plan_call_timeouts rồi push CALL_ENDED / CONSULT_ENDED.
--
-- Mật khẩu cron (X-Cron-Secret) KHÔNG nằm trong file này: lệnh được chép từ job 'bookings-due' đang chạy,
-- chỉ đổi đường dẫn. Cần job 'bookings-due' đã có trên project (live có).
-- Chạy lại được: cron.schedule cùng tên thì cập nhật job cũ. Chạy sau 099 (và 103/106 nếu có).

do $$
declare
  v_cmd text;
begin
  select replace(command, '/jobs/bookings/due', '/jobs/plan-calls') into v_cmd
    from cron.job where jobname = 'bookings-due';
  if v_cmd is null or v_cmd not like '%/jobs/plan-calls%' then
    raise exception 'không tìm thấy job bookings-due để chép lệnh — đặt cron plan-calls bằng tay';
  end if;
  perform cron.schedule('plan-calls', '* * * * *', v_cmd);
end $$;

-- Kiểm (SQL editor):
--   select jobname, schedule, active, command like '%/jobs/plan-calls%' as path_ok
--     from cron.job where jobname = 'plan-calls';                                        → 1 dòng, * * * * *, true, true
--   Sau 1–2 phút:
--   select status, return_message, start_time from cron.job_run_details
--    where jobid = (select jobid from cron.job where jobname = 'plan-calls')
--    order by start_time desc limit 3;                                                    → succeeded
--   Gỡ: select cron.unschedule('plan-calls');
