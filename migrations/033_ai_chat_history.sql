-- 033 · Lịch sử trò chuyện AI (S28, DFOI-222): ai_chat_sessions + ai_chat_messages.
--
-- VÌ SAO CẦN
-- S28 giữ hội thoại trong bộ nhớ, thoát màn hình là mất. Lưu vào Supabase để
-- người dùng xem lại / mở tiếp. App ghi và đọc thẳng bằng JWT người dùng, RLS
-- own-row là lớp bảo vệ. Không đụng `chat_messages` (đó là chat với dược sĩ).
--
-- Hai bảng:
--   ai_chat_sessions  một cuộc trò chuyện; title = câu hỏi đầu (app cắt ngắn),
--                     preview / message_count / updated_at do trigger ghi.
--   ai_chat_messages  từng tin nhắn; id identity nên thứ tự = thứ tự insert,
--                     kể cả khi insert nhiều dòng một lệnh.
--
-- Cả hai bảng KHÔNG có policy update: client không sửa được gì sau khi ghi.
-- Trigger cần cập nhật session nên là security definer.
--
-- HỆ QUẢ CHO CODE
-- Client chỉ insert session rồi insert message (user_id lấy từ auth.uid()
-- mặc định), không bao giờ gửi preview / message_count / updated_at. DFOI-223
-- (ai_message_feedback) sẽ tham chiếu ai_chat_messages.id.
--
-- Chạy trong Supabase SQL editor. Chạy lại được.

begin;

-- 1 · Bảng
create table if not exists public.ai_chat_sessions (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid not null default auth.uid()
                  references auth.users(id) on delete cascade,
  title         text not null check (char_length(title) between 1 and 200),
  preview       text,
  message_count int  not null default 0,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);

create table if not exists public.ai_chat_messages (
  id             bigint generated always as identity primary key,
  session_id     uuid not null
                   references public.ai_chat_sessions(id) on delete cascade,
  user_id        uuid not null default auth.uid()
                   references auth.users(id) on delete cascade,
  role           text not null check (role in ('user', 'assistant')),
  content        text not null,
  risk           text check (risk in ('NONE', 'CAUTION', 'HIGH')),
  citations      jsonb not null default '[]',
  unverified     jsonb not null default '[]',
  ask_pharmacist boolean not null default false,
  created_at     timestamptz not null default now()
);

-- 2 · Index
create index if not exists ai_chat_sessions_user_updated_idx
  on public.ai_chat_sessions (user_id, updated_at desc);
create index if not exists ai_chat_messages_session_idx
  on public.ai_chat_messages (session_id, id);

-- 3 · RLS own-row, không có policy update
alter table public.ai_chat_sessions enable row level security;
alter table public.ai_chat_messages enable row level security;

drop policy if exists "ai sessions select own" on public.ai_chat_sessions;
create policy "ai sessions select own" on public.ai_chat_sessions
  for select to authenticated
  using ( user_id = (select auth.uid()) );

drop policy if exists "ai sessions insert own" on public.ai_chat_sessions;
create policy "ai sessions insert own" on public.ai_chat_sessions
  for insert to authenticated
  with check ( user_id = (select auth.uid()) );

drop policy if exists "ai sessions delete own" on public.ai_chat_sessions;
create policy "ai sessions delete own" on public.ai_chat_sessions
  for delete to authenticated
  using ( user_id = (select auth.uid()) );

drop policy if exists "ai messages select own" on public.ai_chat_messages;
create policy "ai messages select own" on public.ai_chat_messages
  for select to authenticated
  using ( user_id = (select auth.uid()) );

-- Chỉ chèn vào session của chính mình, không chỉ cần user_id khớp.
drop policy if exists "ai messages insert own" on public.ai_chat_messages;
create policy "ai messages insert own" on public.ai_chat_messages
  for insert to authenticated
  with check (
    user_id = (select auth.uid())
    and exists (
      select 1 from public.ai_chat_sessions s
      where s.id = session_id and s.user_id = (select auth.uid())
    )
  );

drop policy if exists "ai messages delete own" on public.ai_chat_messages;
create policy "ai messages delete own" on public.ai_chat_messages
  for delete to authenticated
  using ( user_id = (select auth.uid()) );

-- 4 · Trigger: mỗi tin nhắn mới cập nhật session.
-- security definer vì client không có quyền update ai_chat_sessions.
create or replace function public.ai_chat_touch_session()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.ai_chat_sessions
     set updated_at    = now(),
         message_count = message_count + 1,
         preview       = case when new.role = 'assistant'
                              then left(new.content, 160)
                              else preview end
   where id = new.session_id;
  return new;
end;
$$;

revoke execute on function public.ai_chat_touch_session()
  from public, anon, authenticated;

drop trigger if exists ai_chat_messages_touch_session on public.ai_chat_messages;
create trigger ai_chat_messages_touch_session
  after insert on public.ai_chat_messages
  for each row execute function public.ai_chat_touch_session();

commit;

-- KIỂM TRA
-- 1) Policy: kỳ vọng 3 dòng mỗi bảng (select / insert / delete), không có update.
--   select tablename, policyname, cmd from pg_policies
--    where tablename in ('ai_chat_sessions', 'ai_chat_messages')
--    order by tablename, cmd;
-- 2) Trigger tồn tại:
--   select tgname from pg_trigger
--    where tgrelid = 'public.ai_chat_messages'::regclass and not tgisinternal;
