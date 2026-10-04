# Lịch sử trò chuyện AI (DFOI-222, UC-44) — spec + plan

> Chạy bằng superpowers:subagent-driven-development. Thiết kế đã duyệt với Khoa 03/10/2026.

**Goal:** Hội thoại S28 được lưu vào Supabase: mở lại app thấy cuộc gần nhất (AC1), S50 liệt kê
và mở lại các cuộc cũ (AC2), "+ Mới" bắt đầu cuộc mới (AC3), xoá được (AC4), chỉ thấy của mình (AC5).

**Kiến trúc:** App ghi/đọc thẳng Supabase, RLS own-row. `/ai/chat` trên BE vẫn stateless, app vẫn
gửi tối đa 20 lượt gần nhất. `AiChatApi` và bong bóng tin nhắn không đổi.

**Quyết định đã chốt**
- Chỉ lưu sau khi có câu trả lời: lượt user + lượt trợ lý ghi bằng **một** bulk insert. Lượt hỏng
  chỉ ở trong bộ nhớ (nút "Thử lại" giữ nguyên). Cuộc (session) chỉ được tạo ở lần trao đổi thành
  công đầu tiên, nên không có cuộc rỗng.
- Lưu hỏng thì chat vẫn chạy, chỉ thiếu lượt đó trong lịch sử (`debugPrint`, không toast).
- "+ Mới" nằm bên phải dòng "Lịch sử trò chuyện" trên S28.
- Bỏ ô tìm kiếm của S50 (không AC nào cần).
- Feedback (DFOI-223) là PR sau, bảng riêng `ai_message_feedback` (034) trỏ `ai_chat_messages.id`.
- Migration số **033** (032 đã dành cho kế hoạch dữ liệu thực phẩm).

**Branch:** `feat/ai-chat-history` (từ `mobile/dev`), worktree `D:\Claudecode-android\drfamilyoi-merge-pharmacist`.
`pubspec.lock` đang sửa trên máy này — **không bao giờ commit nó**.

---

### Task 1: Migration `migrations/033_ai_chat_history.sql`

Viết theo kiểu của `migrations/025_ai_drug_lookup.sql`: đầu file là chú thích tiếng Việt (VÌ SAO
CẦN / HỆ QUẢ CHO CODE / chạy trong SQL editor, chạy lại được), bọc `begin; … commit;`,
`if not exists` / `create or replace` / `drop policy if exists` để chạy lại được, cuối file là các
câu query kiểm tra (comment).

Schema:

```
ai_chat_sessions
  id            uuid pk default gen_random_uuid()
  user_id       uuid not null default auth.uid() references auth.users(id) on delete cascade
  title         text not null check (char_length(title) between 1 and 200)   -- câu hỏi đầu, app tự cắt
  preview       text            -- 160 ký tự đầu của câu trả lời mới nhất (trigger ghi)
  message_count int  not null default 0                                      -- trigger ghi
  created_at    timestamptz not null default now()
  updated_at    timestamptz not null default now()                           -- trigger ghi

ai_chat_messages
  id             bigint generated always as identity primary key   -- thứ tự = thứ tự chèn, kể cả
                                                                     -- trong một bulk insert
  session_id     uuid not null references ai_chat_sessions(id) on delete cascade
  user_id        uuid not null default auth.uid() references auth.users(id) on delete cascade
  role           text not null check (role in ('user','assistant'))
  content        text not null
  risk           text check (risk in ('NONE','CAUTION','HIGH'))       -- null ở lượt user
  citations      jsonb not null default '[]'   -- [{type,id,label}]
  unverified     jsonb not null default '[]'   -- [text]
  ask_pharmacist boolean not null default false
  created_at     timestamptz not null default now()
```

- Index: `ai_chat_sessions (user_id, updated_at desc)`, `ai_chat_messages (session_id, id)`.
- RLS bật trên cả hai bảng, policy `to authenticated`:
  - sessions: select / insert (with check) / delete theo `user_id = (select auth.uid())`. Không có
    policy update cho client.
  - messages: select / delete theo `user_id = (select auth.uid())`; insert với check
    `user_id = (select auth.uid()) and exists (select 1 from public.ai_chat_sessions s where s.id = session_id and s.user_id = (select auth.uid()))`
    — không chèn được vào cuộc của người khác. Không có update.
- Trigger `after insert on ai_chat_messages for each row` gọi hàm
  `public.ai_chat_touch_session()` (**security definer**, `set search_path = ''`): cập nhật cuộc
  tương ứng `updated_at = now()`, `message_count = message_count + 1`, và nếu `new.role = 'assistant'`
  thì `preview = left(new.content, 160)`. Security definer vì client không có quyền update sessions.
  `revoke execute … from public, anon, authenticated` trên hàm (trigger vẫn chạy được).
- Không đụng `chat_messages` (bảng chat với dược sĩ).
- Query kiểm tra cuối file: liệt kê `pg_policies` của 2 bảng (phải ra 3 + 3 dòng), và kiểm tra
  trigger tồn tại.

**Kiểm (bắt buộc, scratch, không commit):** dựng PGlite trong thư mục nháp
`C:\Users\acer\AppData\Local\Temp\claude\D--Claudecode-android-drfamilyoi-merge-pharmacist\70dc66ad-db33-40e1-973f-c61d6f6571ef\scratchpad\pg033`
(`npm init -y && npm i @electric-sql/pglite`). Stub tối thiểu của Supabase trước khi chạy file:
schema `auth`, bảng `auth.users(id uuid primary key)`, hàm
`auth.uid()` = `nullif(current_setting('request.jwt.claim.sub', true), '')::uuid`, role
`authenticated` và `anon` (nologin), `grant usage on schema public, auth to authenticated, anon`,
`grant select, insert, delete on all tables in schema public to authenticated` sau khi chạy migration
(Supabase cấp sẵn như vậy), `grant usage on all sequences`. Chạy migration **hai lần** (chạy lại
được). Rồi assert bằng `node:assert`, mỗi thao tác trong `begin; set local role authenticated; set
local request.jwt.claim.sub = '<uid>'; … rollback/commit`:
1. A tạo cuộc + chèn 2 tin trong một câu insert → đọc lại theo `order by id` ra đúng thứ tự user,
   assistant; cuộc có `message_count = 2`, `preview` = nội dung trợ lý, `updated_at` đổi.
2. B không thấy cuộc/tin của A (select ra 0 dòng).
3. B chèn tin vào cuộc của A → lỗi RLS.
4. B xoá cuộc của A → 0 dòng bị xoá; A xoá cuộc của mình → tin cũng mất (cascade).
5. A update `ai_chat_sessions` trực tiếp → không đổi dòng nào (không có policy update).

Commit: `feat(db): 033 lịch sử trò chuyện AI — ai_chat_sessions + ai_chat_messages, RLS own-row (DFOI-222)`

---

### Task 2: `AiChatStore` — `lib/features/ai/ai_chat_store.dart`

Một class cụ thể trên Supabase, theo mẫu `lib/screens/vitals_tracking/supabase_vital_reading_repository.dart`
(nhận `SupabaseClient` + `String Function() userId` để test bằng `MockClient`, xem
`test/vital_reading_repository_test.dart`). Mặc định: `Supabase.instance.client` và
`currentUser!.id`, **truy cập lười** (trong method, không trong constructor) để tạo
`AiChatController()` trong test không có Supabase vẫn không nổ.

```dart
class AiChatSession {
  final String id;
  final String title;
  final String? preview;
  final int messageCount;
  final DateTime updatedAt; // local time
}

class AiChatStore {
  Future<List<AiChatSession>> list();                 // mọi cuộc của mình, updated_at desc
  Future<List<AiTurn>> messages(String sessionId);    // order by id; user → AiTurn.user,
                                                      // assistant → AiTurn.assistant(AiReply(...))
  Future<String> createSession(String title);         // insert … select id; title cắt còn ≤ 200 ký tự
  Future<void> saveExchange(String sessionId, String question, AiReply reply); // MỘT insert 2 dòng
  Future<void> delete(String sessionId);
  Future<void> deleteAll();                           // .eq('user_id', userId())
}
```

- Ánh xạ cột ↔ `AiReply`: `content`↔`reply`, `risk`, `citations` = `[{type,id,label}]`,
  `unverified`, `ask_pharmacist`↔`askPharmacist`. Dòng hỏng (citation thiếu trường, risk lạ) đọc
  bằng quy tắc của `AiReply.fromJson` (risk lạ → CAUTION, citation không phải map thì bỏ) — dùng
  lại hàm đó nếu được thay vì viết lại.
- Không gửi `user_id` khi insert (cột có default `auth.uid()`).
- Test `test/ai_chat_store_test.dart` (MockClient, TDD): list (URL có `order=updated_at.desc`,
  parse đúng), messages (order theo id, map đủ trường, risk lạ), saveExchange (đúng **một**
  request POST, body là mảng 2 phần tử đúng thứ tự, không có `user_id`), createSession trả id và
  cắt title dài, delete/deleteAll (filter đúng).

Commit: `feat(ai): AiChatStore đọc/ghi lịch sử trò chuyện trên Supabase (DFOI-222)`

---

### Task 3: `AiChatController` nạp/ghi — `lib/features/ai/ai_chat_controller.dart`

Thêm (giữ nguyên hành vi cũ, mọi test cũ trong `test/ai_chat_test.dart` phải xanh):

- Constructor `AiChatController({AiChatApi? api, AiChatStore? store})`.
- State: `String? sessionId`, `int sessionCount` (số cuộc, cho dòng trên S28).
- `Future<void> load()` — chỉ chạy lần đầu sau mỗi lần `clear()`: `list()` → `sessionCount`;
  nếu có cuộc thì nạp tin của cuộc mới nhất (AC1). Lỗi → nuốt (`debugPrint`), chat vẫn dùng được.
  Nếu `clear()` xảy ra trong lúc đang nạp thì kết quả bị bỏ (dùng `_generation`).
  Không ghi đè nếu người dùng đã bắt đầu gõ/gửi trong lúc đang nạp (turns không rỗng → bỏ kết quả nạp tin, vẫn cập nhật count).
- `Future<List<AiChatSession>> sessions()` — cho S50; cập nhật `sessionCount`.
- `Future<bool> open(String id)` — nạp tin của cuộc `id`, đặt `sessionId`; hỏng trả false, không
  đổi gì. Không làm gì khi đang gửi (trả false).
- `void newSession()` — xoá turns trong bộ nhớ, `sessionId = null`; không làm gì khi đang gửi (AC3).
- `Future<void> deleteSession(String id)` / `Future<void> deleteAll()` — gọi store, cập nhật
  `sessionCount`; nếu xoá trúng cuộc đang mở (hoặc xoá hết) thì như `newSession()`. Lỗi ném ra để
  S50 báo.
- Ghi: sau khi `_ask` nhận câu trả lời, xếp việc lưu vào **một chuỗi tuần tự**
  (`_saving = _saving.then(...)`) để hai câu gửi nhanh không tạo hai cuộc: nếu `sessionId == null`
  thì `createSession(question)` rồi `sessionCount++`; sau đó `saveExchange`. Bắt `generation` lúc
  xếp; nếu `clear()`/`newSession()` đã chạy thì bỏ việc lưu còn chờ của cuộc cũ — **không bao giờ**
  để một lượt của tài khoản cũ được ghi sau khi đã đăng xuất. Lỗi lưu → `debugPrint`, không đổi UI.
  (Đơn giản nhất: `newSession()` cũng tăng `_generation`, giống `clear()`.)
- `clear()` (đăng xuất) cũng đặt lại `sessionId`, `sessionCount`, cờ đã nạp.
- Cập nhật chú thích đầu file (bỏ dòng "ponytail: chỉ trong bộ nhớ").
- Test `test/ai_chat_history_test.dart` (file mới — đừng sửa phần cuối `test/ai_chat_test.dart`,
  PR giọng nói #32 cũng nối vào đó): `_FakeStore extends AiChatStore` giữ dữ liệu trong bộ nhớ,
  `_FakeApi` như `test/ai_chat_test.dart`. Các case: load khôi phục cuộc mới nhất + đếm; load lỗi
  không làm hỏng send; gửi thành công lần đầu tạo cuộc + lưu 1 exchange; gửi tiếp dùng lại cuộc;
  lượt hỏng không lưu, retry thành công thì lưu; hai lần gửi liên tiếp chỉ tạo một cuộc; lưu lỗi
  thì turns vẫn đúng; open đổi cuộc; newSession → lần gửi sau tạo cuộc mới; deleteSession cuộc đang
  mở thì về trống; clear() trong lúc đang lưu thì không ghi gì thêm.

Commit: `feat(ai): AiChatController nạp và lưu lịch sử trò chuyện (DFOI-222)`

---

### Task 4: S28 + S50

**S28** (`lib/prototype/screens/screens_ai.dart`):
- `initState` gọi `_chat.load()`.
- Dòng lịch sử: `'Lịch sử trò chuyện · ${n} phiên'` với `n = _chat.sessionCount`; `n == 0` thì chỉ
  `'Lịch sử trò chuyện'`. Bỏ chú thích "ponytail: 12 phiên là dữ liệu giả". Dòng này phải nằm
  trong `ListenableBuilder` để số cập nhật.
- Bên phải dòng đó: nút chữ **"+ Mới"** (`Key('s28-new')`, màu `T.green`, kiểu chữ như các link
  khác trong file) gọi `_chat.newSession()`; mờ (`T.n400`) và không bấm được khi đang gửi.
  Bấm vào phần chữ "Lịch sử…" vẫn mở `s50`.

**S50** (`lib/prototype/screens/screens_extra.dart`, class `S50`): thành `StatefulWidget`, nhận
`AiChatController? chat` (mặc định `aiChat`) giống S28.
- Bỏ ô "Tìm trong lịch sử…".
- Tải `chat.sessions()`: đang tải → vòng quay; lỗi → dòng đỏ + "Thử lại"; rỗng → "Chưa có cuộc trò
  chuyện nào."
- Nhóm theo `updatedAt` (giờ máy): HÔM NAY (cùng ngày), TUẦN NÀY (trong 7 ngày gần nhất), CŨ HƠN —
  giữ `SectionLabel` + `InkRule` như prototype, bỏ nhóm rỗng. Mỗi dòng giữ bố cục prototype: tiêu đề,
  `'${messageCount} tin'`, ngày `dd/MM · HH:mm`, preview (bỏ dòng nếu null).
- Bấm một dòng → `await chat.open(id)`; true → `goRoot(context, 's28')`; false → `toast(...)`.
- Vuốt trái (`Dismissible`, `Key('s50-<id>')`) → hộp xác nhận "Xoá cuộc trò chuyện này?" (Huỷ /
  Xoá) → `chat.deleteSession(id)`; lỗi → toast và tải lại.
- "Xoá toàn bộ lịch sử" → hộp xác nhận → `chat.deleteAll()` → danh sách rỗng. Ẩn khi rỗng.
- Dùng hộp thoại/toast sẵn có trong `lib/prototype/design.dart` nếu có; không có thì `showDialog`
  với `AlertDialog` đơn giản.
- Route `s50` trong bảng route giữ nguyên (`const S50()`).

**Test** (thêm vào `test/ai_chat_history_test.dart`, `GoogleFonts.config.allowRuntimeFetching = false`
như các test S28 có sẵn): S28 hiện "· 2 phiên" sau load và tin của cuộc mới nhất; "+ Mới" làm trống
và lần gửi sau tạo cuộc thứ 3; S50 liệt kê đúng nhóm/thứ tự, bấm mở đúng cuộc; vuốt xoá + xác nhận
thì mất khỏi danh sách và store; xoá toàn bộ; rỗng hiện câu "Chưa có…". Kiểm rằng route test sẵn có
(`test/pharmacist_routes_test.dart` / `prototype` routes) vẫn dựng được S50 khi không có Supabase
(nếu nổ vì `Supabase.instance` thì `sessions()` lỗi phải hiện trạng thái lỗi, không ném).

Rồi: `flutter test` toàn bộ xanh, `flutter analyze` các file đã đổi sạch.

Commit: `feat(ai): S28 + S50 dùng lịch sử thật, nút cuộc mới (DFOI-222)`

---

### Task 5: Docs

- `CLAUDE.md`: thêm dòng bảng migration
  `| 033 | **Chưa chạy.** Lịch sử trò chuyện AI (DFOI-222): ai_chat_sessions + ai_chat_messages, RLS own-row; trigger security definer cập nhật updated_at/message_count/preview. Chưa chạy thì S28 vẫn chat được nhưng không lưu, S50 báo lỗi |`
  sau dòng 031; trong bảng endpoint, sửa "Hội thoại chỉ trong bộ nhớ tới khi làm UC-44" thành
  "Hội thoại lưu ở Supabase (033), BE vẫn stateless".
- Commit: `docs: 033 lịch sử trò chuyện AI`
