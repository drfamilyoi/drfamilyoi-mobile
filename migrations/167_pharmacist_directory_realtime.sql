-- 167_pharmacist_directory_realtime (DFOI-491)
--
-- Dược sĩ bấm "Vào ca trực" (p11 ghi thẳng `pharmacist_profiles.on_duty`) thì S31 của bệnh nhân phải đổi trong
-- vài giây. Trước đó danh sách chỉ đổi khi mở lại S31 / kéo làm mới, và BE còn cache danh bạ 30 s.
--
-- Trigger này phát một broadcast Supabase Realtime trên kênh công khai `pharmacist-directory`, sự kiện `changed`,
-- payload {pharmacistId, onDuty} mỗi khi một cột hiện trên thẻ dược sĩ đổi: on_duty, suspended (070 tự ra ca),
-- consultation_fee_vnd, accepts_free_sessions. App sửa thẻ tại chỗ rồi tải lại trang đầu danh bạ bỏ qua cache.
--
-- ponytail: kênh công khai như "đang nhập…" của chat — ai có anon key nghe được uuid dược sĩ + trạng thái ca, đúng
-- thứ danh bạ đã cho mọi người đăng nhập xem. Cần kín hơn thì đổi sang kênh private + policy trên realtime.messages.
-- Lỗi phát (Realtime trục trặc) không bao giờ chặn việc vào/ra ca.
--
-- Chạy lại được. Không cần deploy BE; app cũ không nghe kênh này nên không đổi gì.

create or replace function private.broadcast_pharmacist_directory()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform realtime.send(
    jsonb_build_object(
      'pharmacistId', new.user_id,
      'onDuty', coalesce(new.on_duty, false) and not coalesce(new.suspended, false)
    ),
    'changed',
    'pharmacist-directory',
    false
  );
  return null;
exception when others then
  raise warning 'pharmacist directory broadcast skipped: %', sqlerrm;
  return null;
end
$$;

revoke all on function private.broadcast_pharmacist_directory() from public;

drop trigger if exists zz_broadcast_pharmacist_directory on public.pharmacist_profiles;
create trigger zz_broadcast_pharmacist_directory
  after update of on_duty, suspended, consultation_fee_vnd, accepts_free_sessions
  on public.pharmacist_profiles
  for each row
  when (
    old.on_duty is distinct from new.on_duty
    or old.suspended is distinct from new.suspended
    or old.consultation_fee_vnd is distinct from new.consultation_fee_vnd
    or old.accepts_free_sessions is distinct from new.accepts_free_sessions
  )
  execute function private.broadcast_pharmacist_directory();

-- Gỡ:
--   drop trigger if exists zz_broadcast_pharmacist_directory on public.pharmacist_profiles;
--   drop function if exists private.broadcast_pharmacist_directory();

-- Kiểm (trong giao dịch, rollback — không đổi ca thật):
--   begin;
--   update public.pharmacist_profiles set on_duty = not on_duty
--    where user_id = (select user_id from public.pharmacist_profiles where not suspended limit 1);
--   select topic, event, payload from realtime.messages
--    where topic = 'pharmacist-directory' order by inserted_at desc limit 1;  -- 1 dòng, payload {pharmacistId, onDuty}
--   rollback;
