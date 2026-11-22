-- 132_ai_flagged_messages: câu hỏi trợ lý AI (S28) mà Admin nên xem lại.
-- BE ghi một dòng (AiFlags, best effort) khi:
--   source = 'RULE'     — luật cứng bắt câu hỏi bỏ thuốc cho người khác mà họ không biết
--                         (SafetyRules.drugging, reason = 'drugging'), model không được gọi;
--   source = 'PROVIDER' — Gemini từ chối câu hỏi (promptFeedback.blockReason hoặc finishReason
--                         an toàn; reason = mã của Google: OTHER, SAFETY, PROHIBITED_CONTENT…).
-- Cả hai trường hợp người dùng nhận một câu trả lời cố định (không còn 502) và vẫn bị trừ lượt.
-- App tự lưu lịch sử chat (033) nên BE không biết id tin nhắn: dòng giữ bản sao câu hỏi (≤ 2000).
-- Bộ lọc của Google cũng chặn nhầm câu hỏi y khoa bình thường — dòng PROVIDER chưa chắc là lạm dụng.
-- RLS bật, 0 policy CỐ Ý: chỉ service_role (BE) đọc/ghi. Trang duyệt của Admin đi qua BE.
-- Không cần bản app mới. Chạy trước khi deploy BE có AiFlags (thiếu bảng thì BE chỉ log lỗi,
-- người dùng vẫn nhận câu trả lời cố định). Chạy lại được.
-- Gỡ: drop table public.ai_flagged_messages;

create table if not exists public.ai_flagged_messages (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null references public.users(id) on delete cascade,
  source       text not null check (source in ('RULE', 'PROVIDER')),
  reason       text not null check (char_length(reason) between 1 and 64),
  message      text not null check (char_length(message) <= 2000),
  model        text not null default '',
  created_at   timestamptz not null default now(),
  reviewed_at  timestamptz,
  reviewed_by  uuid references public.users(id),
  review_note  text check (char_length(review_note) <= 1000),
  check ((reviewed_at is null) = (reviewed_by is null))
);

create index if not exists ai_flagged_messages_open
  on public.ai_flagged_messages (created_at desc) where reviewed_at is null;
create index if not exists ai_flagged_messages_user on public.ai_flagged_messages (user_id, created_at desc);

alter table public.ai_flagged_messages enable row level security;
revoke all on public.ai_flagged_messages from anon, authenticated;
grant select, insert, update on public.ai_flagged_messages to service_role;

-- Kiểm:
-- select relrowsecurity from pg_class where oid = 'public.ai_flagged_messages'::regclass;  -- true
-- select count(*) from pg_policies where tablename = 'ai_flagged_messages';                -- 0
-- select has_table_privilege('authenticated', 'public.ai_flagged_messages', 'select');      -- false
-- select has_table_privilege('service_role', 'public.ai_flagged_messages', 'insert');       -- true
