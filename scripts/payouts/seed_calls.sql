-- Dữ liệu mẫu cho thu nhập dược sĩ (DFOI-32/33/17) — CHỈ DÙNG KHI DEMO / DEV.
-- Chưa có cuộc gọi thật cho tới khi DFOI-56 (Thịnh) ghi call_records, nên script này
-- tạo vài phiên tư vấn và cuộc gọi cho một dược sĩ, ở tháng trước và tháng này (giờ VN).
--
-- Chạy trong SQL editor sau 060–062. Sửa hai email ở dòng `v_pharm` / `v_patient`.
-- Sau đó: POST /jobs/payouts/compute (hoặc `select public.compute_monthly_payouts(null);`)
-- để chốt tháng trước, rồi mở p29 / p30 / p33 trên app dược sĩ.
--
-- Kết quả mong đợi với rate 30.000₫:
--   tháng trước: 3 phiên tính tiền (+1 cuộc 45 s, +1 cuộc gọi lại cùng phiên) → 90.000₫
--   tháng này:   2 phiên tính tiền (tạm tính)                                 → 60.000₫
--
-- Gỡ: khối cuối file (theo topic 'SEED-PAYOUT'). Không gỡ được kỳ đã ghi nhận PAID (062 khoá).

do $$
declare
  v_pharm   uuid := (select id from public.users where email = 'duocsi@example.com');
  v_patient uuid := (select id from public.users where email = 'benhnhan@example.com');
  v_prev    timestamptz := (date_trunc('month', now() at time zone 'Asia/Ho_Chi_Minh') - interval '1 month')
                           at time zone 'Asia/Ho_Chi_Minh';
  v_this    timestamptz := date_trunc('month', now() at time zone 'Asia/Ho_Chi_Minh') at time zone 'Asia/Ho_Chi_Minh';
  v_session uuid;
  r         record;
begin
  if v_pharm is null or v_patient is null then
    raise exception 'sửa hai email ở đầu khối cho đúng tài khoản dược sĩ và bệnh nhân';
  end if;

  -- (bắt đầu tháng, ngày, giờ, giây kết nối, loại, gọi thêm một cuộc 90 s trong cùng phiên)
  for r in
    select * from (values
      (v_prev, 3,  9, 1885, 'VIDEO', false),   -- 31:25 → tính
      (v_prev, 5, 14,   45, 'VOICE', false),   -- dưới 60 s → không tính
      (v_prev, 9, 10,  600, 'VOICE', true),    -- tính, cuộc gọi lại không tính thêm
      (v_prev, 20, 8,   60, 'VIDEO', false),   -- đúng 60 s → tính
      (v_this, 2, 16,  900, 'VIDEO', false),
      (v_this, 4, 11,  300, 'VOICE', false)
    ) as t(month_start, day, hour, seconds, kind, redial)
  loop
    insert into public.consultation_sessions (patient_id, pharmacist_id, topic, status, created_at, ended_at)
    values (v_patient, v_pharm, 'SEED-PAYOUT', 'COMPLETED',
            r.month_start + make_interval(days => r.day - 1, hours => r.hour),
            r.month_start + make_interval(days => r.day - 1, hours => r.hour + 1))
    returning id into v_session;

    insert into public.call_records (session_id, type, started_at, connected_at, ended_at)
    values (v_session, r.kind,
            r.month_start + make_interval(days => r.day - 1, hours => r.hour),
            r.month_start + make_interval(days => r.day - 1, hours => r.hour, secs => 5),
            r.month_start + make_interval(days => r.day - 1, hours => r.hour, secs => 5 + r.seconds));

    if r.redial then
      insert into public.call_records (session_id, type, started_at, connected_at, ended_at)
      values (v_session, 'VOICE',
              r.month_start + make_interval(days => r.day - 1, hours => r.hour, mins => 30),
              r.month_start + make_interval(days => r.day - 1, hours => r.hour, mins => 30, secs => 5),
              r.month_start + make_interval(days => r.day - 1, hours => r.hour, mins => 30, secs => 95));
    end if;
  end loop;
end $$;

-- Kiểm tra:
--   select month, payable_calls, amount_vnd from public.pharmacist_month_earnings
--    where pharmacist_id = (select id from public.users where email = 'duocsi@example.com');

-- Gỡ (chỉ khi kỳ chưa PAID):
--   delete from public.pharmacist_payouts p
--    where p.status = 'PENDING' and p.pharmacist_id = (select id from public.users where email = 'duocsi@example.com');
--   delete from public.call_records c using public.consultation_sessions s
--    where c.session_id = s.id and s.topic = 'SEED-PAYOUT';
--   delete from public.consultation_sessions where topic = 'SEED-PAYOUT';
