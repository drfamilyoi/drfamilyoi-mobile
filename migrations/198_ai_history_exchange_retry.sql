begin;
alter table public.ai_chat_messages add column if not exists exchange_id uuid;
create unique index if not exists ai_chat_messages_exchange_role
  on public.ai_chat_messages (session_id, exchange_id, role);
notify pgrst, 'reload schema';
commit;

-- Kiểm: select indexname from pg_indexes where indexname = 'ai_chat_messages_exchange_role';
