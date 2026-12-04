-- 177 · Khung đặt lịch phủ hôm nay + 7 ngày (phản hồi 04/12/2026). Giữ luật bắt đầu cách hiện tại ≥ 1 giờ.
-- Lỗi: hàm chỉ sinh 7 ngày lịch (hôm nay … +6). Dược sĩ lưu khung cho đúng thứ của hôm nay mà khung đó đã lọt
-- vào 1 giờ tới → không còn khung nào cả tuần (thứ đó tuần sau là ngày thứ 8, bị cắt): "lưu xong người dùng không thấy".
-- Thân hàm lấy từ live 04/12; chỉ đổi generate_series(0, 6) → (0, 7). create/checkout/slots đều đọc hàm này.
begin;

create or replace function dfoi_consultation.booking_free_slots(p_pharmacist uuid, p_now timestamptz)
returns table(starts_at timestamptz, ends_at timestamptz)
language sql stable security definer set search_path = ''
as $$
  with prof as (
    select make_interval(mins => p.booking_slot_minutes) len
      from public.pharmacist_profiles p
      join public.users u on u.id = p.user_id
      join public.pharmacist_applications a on a.id = p.application_id and a.user_id = p.user_id
     where p.user_id = p_pharmacist and u.role = 'PHARMACIST' and u.deleted_at is null
       and p.consultation_setup_completed_at is not null and p.consultation_fee_vnd is not null
       and a.status = 'APPROVED' and not p.suspended
  ), days as (
    select (p_now at time zone 'Asia/Ho_Chi_Minh')::date + i as d from generate_series(0, 7) i
  ), windows as (
    select (days.d + w.starts_at) at time zone 'Asia/Ho_Chi_Minh' as ws,
           (days.d + w.ends_at) at time zone 'Asia/Ho_Chi_Minh' as we
      from days
      join public.availability_periods w on w.user_id = p_pharmacist and w.weekday = extract(isodow from days.d)
  ), slots as (
    select s, s + prof.len as e
      from windows, prof, generate_series(windows.ws, windows.we - prof.len, prof.len) s
  )
  select distinct slots.s, slots.e
    from slots
   where slots.s >= p_now + interval '1 hour'
     and not exists (
       select 1 from public.consultation_bookings b
        where b.pharmacist_id = p_pharmacist
          and b.status in ('REQUESTED','CONFIRMED')
          and dfoi_consultation.booking_status(b, p_now) in ('REQUESTED','CONFIRMED')
          and tstzrange(b.starts_at, b.ends_at) && tstzrange(slots.s, slots.e))
     and not exists (
       select 1 from public.consultation_slot_holds h
        where h.pharmacist_id = p_pharmacist and h.released_at is null and h.expires_at > p_now
          and tstzrange(h.starts_at, h.ends_at) && tstzrange(slots.s, slots.e))
   order by slots.s;
$$;

revoke execute on function dfoi_consultation.booking_free_slots(uuid, timestamptz) from public, anon, authenticated;

commit;

-- Kiểm (chỉ đọc). Dược sĩ chỉ có khung thứ 5 08:00–12:00 (QA - Dược sĩ test 18-11), giả lập 11:30 thứ 5 03/12:
-- trước 177 ra 0 dòng (đã chạy trên live 04/12: 0); sau 177 ra 8 dòng, ngày 10/12 (thứ 5 tuần sau).
--   select count(*), min(starts_at at time zone 'Asia/Ho_Chi_Minh')
--     from dfoi_consultation.booking_free_slots('b1968a62-673e-4d77-acf5-61af1bd0e992', '2026-12-03 11:30+07');
