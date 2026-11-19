-- 131 · Lịch hẹn mang trạng thái phiên (p46: lịch đã tư vấn xong chuyển sang "Đã đóng").
-- dfoi_consultation.booking_dto thêm 'sessionStatus' (null khi chưa vào phiên). Chỉ thêm một khoá JSON:
-- BE (BookingService) trả nguyên JsonNode nên không cần deploy; app cũ bỏ qua khoá lạ.
-- Thân hàm lấy từ live 18/11/2026. Chạy lại được. Gỡ: chạy lại thân cũ (bỏ dòng sessionStatus).
create or replace function dfoi_consultation.booking_dto(p public.consultation_bookings, p_actor uuid, p_now timestamptz)
returns jsonb
language sql
stable
set search_path to ''
as $function$
  select jsonb_build_object(
    'id', p.id,
    'role', case when p_actor = p.pharmacist_id then 'PHARMACIST' else 'PATIENT' end,
    'patientId', p.patient_id, 'patientName', pu.full_name,
    'patientAvatarUrl', case when pu.deleted_at is null then pu.avatar_url end,
    'pharmacistId', p.pharmacist_id, 'pharmacistName', hu.full_name,
    'pharmacistAvatarUrl', case when hu.deleted_at is null then hu.avatar_url end,
    'startsAt', p.starts_at, 'endsAt', p.ends_at,
    'topic', p.topic, 'requestNote', p.request_note,
    'status', dfoi_consultation.booking_status(p, p_now),
    'createdAt', p.created_at, 'expiresAt', p.expires_at, 'decidedAt', p.decided_at,
    'rejectReason', p.reject_reason, 'sessionId', p.session_id,
    'sessionStatus', (select s.status from public.consultation_sessions s where s.id = p.session_id),
    'canJoin', p.session_id is not null
      or (p.status = 'CONFIRMED' and p_now >= p.starts_at - interval '5 minutes' and p_now < p.ends_at))
  from public.users pu, public.users hu
  where pu.id = p.patient_id and hu.id = p.pharmacist_id;
$function$;

-- Kiểm: lịch đã có phiên trả kèm trạng thái phiên (COMPLETED với lịch đã tư vấn xong).
select b.id, dfoi_consultation.booking_dto(b, b.pharmacist_id, now()) ->> 'sessionStatus' as session_status
from public.consultation_bookings b
where b.session_id is not null
order by b.starts_at desc
limit 5;
