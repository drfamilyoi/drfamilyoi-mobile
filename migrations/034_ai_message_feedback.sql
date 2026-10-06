-- 034 · Đánh giá câu trả lời AI (S28, DFOI-223): ai_message_feedback.
--
-- VÌ SAO CẦN
-- Người dùng bấm 👍/👎 dưới câu trả lời của trợ lý, 👎 kèm lý do tuỳ chọn.
-- Đội ngũ xem lại các câu 👎 sau để chỉnh agent. App ghi thẳng bằng JWT người
-- dùng, RLS own-row là lớp bảo vệ.
--
-- Bảng ai_message_feedback: mỗi (message, user) đúng một phiếu — đổi ý thì
-- upsert `on conflict (message_id, user_id) do update`, bỏ phiếu thì delete.
-- Chỉ đánh giá được tin nhắn `assistant` của chính mình. 👍 không có lý do /
-- ghi chú (check ở bảng). Xoá tin nhắn / phiên (cascade) thì phiếu đi theo.
--
-- Không thêm index: unique (message_id, user_id) đã đánh index message_id
-- đứng đầu. Câu truy vấn duyệt của đội ngũ ở cuối file.
--
-- Chạy trong Supabase SQL editor, sau 033. Chạy lại được.

begin;

-- 1 · Bảng
create table if not exists public.ai_message_feedback (
  id         bigint generated always as identity primary key,
  message_id bigint not null
               references public.ai_chat_messages(id) on delete cascade,
  user_id    uuid not null default auth.uid()
               references auth.users(id) on delete cascade,
  vote       text not null check (vote in ('up', 'down')),
  reason     text check (reason in ('WRONG', 'IRRELEVANT', 'UNCLEAR', 'OTHER')),
  note       text check (char_length(note) <= 500),
  created_at timestamptz not null default now(),
  unique (message_id, user_id),
  check (vote = 'down' or (reason is null and note is null))
);

-- 2 · RLS own-row
alter table public.ai_message_feedback enable row level security;

drop policy if exists "ai feedback select own" on public.ai_message_feedback;
create policy "ai feedback select own" on public.ai_message_feedback
  for select to authenticated
  using ( user_id = (select auth.uid()) );

-- Chỉ đánh giá tin nhắn assistant của chính mình.
drop policy if exists "ai feedback insert own" on public.ai_message_feedback;
create policy "ai feedback insert own" on public.ai_message_feedback
  for insert to authenticated
  with check (
    user_id = (select auth.uid())
    and exists (
      select 1 from public.ai_chat_messages m
      where m.id = message_id
        and m.user_id = (select auth.uid())
        and m.role = 'assistant'
    )
  );

drop policy if exists "ai feedback update own" on public.ai_message_feedback;
create policy "ai feedback update own" on public.ai_message_feedback
  for update to authenticated
  using (
    user_id = (select auth.uid())
    and exists (
      select 1 from public.ai_chat_messages m
      where m.id = message_id
        and m.user_id = (select auth.uid())
        and m.role = 'assistant'
    )
  )
  with check (
    user_id = (select auth.uid())
    and exists (
      select 1 from public.ai_chat_messages m
      where m.id = message_id
        and m.user_id = (select auth.uid())
        and m.role = 'assistant'
    )
  );

drop policy if exists "ai feedback delete own" on public.ai_message_feedback;
create policy "ai feedback delete own" on public.ai_message_feedback
  for delete to authenticated
  using ( user_id = (select auth.uid()) );

commit;

-- KIỂM TRA
-- 1) Policy: kỳ vọng 4 dòng (select / insert / update / delete).
--   select policyname, cmd from pg_policies
--    where tablename = 'ai_message_feedback' order by cmd;
-- 2) Duyệt các câu 👎 (đội ngũ chạy trong SQL editor, role postgres): câu trả lời,
--    câu hỏi ngay trước nó trong cùng phiên, lý do, ghi chú; mới nhất trước.
--   select a.content as answer, a.risk, a.citations,
--          (select q.content from public.ai_chat_messages q
--            where q.session_id = a.session_id and q.role = 'user' and q.id < a.id
--            order by q.id desc limit 1) as question,
--          f.reason, f.note, f.created_at
--     from public.ai_message_feedback f
--     join public.ai_chat_messages a on a.id = f.message_id
--    where f.vote = 'down'
--    order by f.created_at desc;
