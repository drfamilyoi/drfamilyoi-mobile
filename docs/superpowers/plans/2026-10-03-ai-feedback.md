# Đánh giá câu trả lời AI (DFOI-223, UC-45) — spec + plan

> Chạy bằng superpowers:subagent-driven-development. Thiết kế đã duyệt với Khoa 03/10/2026.
> Xếp chồng trên DFOI-222 (PR #33, migration 033 đã chạy 03/10/2026).

**Goal:** 👍/👎 dưới mỗi câu trả lời ở S28 được lưu (AC1); 👎 cho chọn lý do hoặc bỏ qua (AC2);
bấm lại thì bỏ, bấm cái kia thì đổi, mỗi câu một phiếu (AC3); mở lại cuộc cũ thấy phiếu đã chọn (AC4).

**Quyết định đã chốt**
- Bảng riêng `ai_message_feedback` (034), unique `(message_id, user_id)`, RLS own-row.
- Không gửi gì vào Gemini, không đổi `/ai/chat`.
- Câu trả lời chưa lưu xong (chưa có id) thì 👍/👎 xám, không bấm được.
- Đổi trạng thái ngay trên màn (optimistic); lưu hỏng thì trả lại như cũ và báo toast.

**Branch:** `feat/ai-feedback` (từ `feat/ai-chat-history`). Không commit `pubspec.lock`.

---

### Task 1: Migration `migrations/034_ai_message_feedback.sql`

Kiểu file như `migrations/033_ai_chat_history.sql` (chú thích tiếng Việt, `begin/commit`, chạy lại
được, query kiểm tra cuối file).

```
ai_message_feedback
  id          bigint generated always as identity primary key
  message_id  bigint not null references ai_chat_messages(id) on delete cascade
  user_id     uuid not null default auth.uid() references auth.users(id) on delete cascade
  vote        text not null check (vote in ('up','down'))
  reason      text check (reason in ('WRONG','IRRELEVANT','UNCLEAR','OTHER'))
  note        text check (char_length(note) <= 500)
  created_at  timestamptz not null default now()
  unique (message_id, user_id)
  check (vote = 'down' or (reason is null and note is null))
```
- RLS bật; policy `to authenticated`, `user_id = (select auth.uid())` cho select / delete; insert
  và update (using + with check) thêm điều kiện tin nhắn là **tin trợ lý của chính mình**:
  `exists (select 1 from public.ai_chat_messages m where m.id = message_id and m.user_id = (select auth.uid()) and m.role = 'assistant')`.
- Không cần index thêm (unique đã có index bắt đầu bằng message_id).
- Query kiểm tra cuối file: `pg_policies` (4 dòng) + một câu mẫu để đội xem lại các câu bị 👎:
  câu trả lời (content, risk, citations), câu hỏi ngay trước nó trong cùng phiên
  (`max(id) < message_id`, role user), reason, note — chạy được trong SQL editor (vai postgres).

**Kiểm (scratch, không commit):** mở rộng harness PGlite có sẵn ở
`C:/Users/acer/AppData/Local/Temp/claude/D--Claudecode-android-drfamilyoi-merge-pharmacist/70dc66ad-db33-40e1-973f-c61d6f6571ef/scratchpad/pg033/test033.mjs`
(chép thành `test034.mjs`, chạy 033 rồi 034 hai lần). Assert: A chấm 👍 tin trợ lý của mình được;
chấm lần hai cùng tin → vi phạm unique, còn upsert (`insert … on conflict (message_id, user_id) do update`)
đổi được sang 'down' kèm reason; 'up' kèm reason → lỗi check; A chấm tin **user** → lỗi RLS; B
chấm tin của A → lỗi RLS; B không thấy phiếu của A; B update/xoá phiếu của A → 0 dòng; xoá phiên
→ phiếu mất theo (cascade); câu query xem lại ở cuối file chạy ra đúng câu hỏi + câu trả lời.

Commit: `feat(db): 034 đánh giá câu trả lời AI — ai_message_feedback, RLS own-row (DFOI-223)`

---

### Task 2: Id + phiếu trong dữ liệu và controller

**`lib/features/ai/ai_chat_api.dart`:** `AiTurn` thêm `final int? id` (id dòng `ai_chat_messages`,
null khi chưa lưu) và `final AiFeedback? feedback` (chỉ lượt trợ lý). Thêm
`class AiFeedback { final String vote; /* 'up'|'down' */ final String? reason; final String? note; }`.
Thêm một cách tạo bản sao lượt trợ lý với id/feedback mới (ví dụ `AiTurn withId(int)` /
`AiTurn withFeedback(AiFeedback?)`) — giữ `AiTurn.user`/`AiTurn.assistant` như cũ, mọi chỗ gọi cũ
không phải đổi. `AiChatApi.send` không đổi.

**`lib/features/ai/ai_chat_store.dart`:**
- `messages()` chọn thêm `id` và nhúng `ai_message_feedback(vote, reason, note)`; PostgREST có thể
  trả map hoặc mảng (unique FK → one-to-one) — xử lý cả hai, rỗng/null → không có phiếu.
- `saveExchange` trả `Future<int>` = id của dòng trợ lý (insert … `.select('id, role')`, chọn theo
  role, không dựa vào thứ tự).
- `Future<void> setFeedback(int messageId, AiFeedback? f)`: null → delete `message_id=eq.`; khác
  null → upsert `{message_id, vote, reason, note}` với `onConflict: 'message_id,user_id'` (không gửi
  `user_id`; reason/note gửi null khi vote 'up').

**`lib/features/ai/ai_chat_controller.dart`:**
- Sau khi `saveExchange` trả id: nếu lượt trợ lý đó (so `identical`) vẫn còn trong `_turns` thì thay
  bằng bản có id, `notifyListeners()`. Lượt của hội thoại khác thì thôi.
- `Future<void> vote(AiTurn turn, String vote)`: bỏ qua nếu `turn.id == null`. Phiếu hiện tại cùng
  `vote` → bỏ phiếu (null); khác → phiếu mới `AiFeedback(vote)` (đổi từ down sang up thì xoá
  reason/note). Thay lượt trong `_turns` ngay (optimistic), gọi `store.setFeedback`; lỗi → trả lại
  lượt cũ, `notifyListeners()`, rồi ném lỗi để màn báo.
- `Future<void> setReason(AiTurn turn, String reason, {String? note})`: chỉ khi phiếu hiện tại là
  'down'; cập nhật reason/note (note cắt ≤ 500, rỗng → null), optimistic + trả lại khi lỗi như trên.
- Tìm lượt trong `_turns` theo `id` (lượt trên màn có thể đã được thay bản mới).

**Test:** `test/ai_feedback_test.dart` (file mới) — store bằng `MockClient` (theo mẫu
`test/ai_chat_store_test.dart`): messages đọc id + phiếu ở cả dạng map và mảng; saveExchange trả
id dòng trợ lý; setFeedback upsert đúng body/`on_conflict`, null thì DELETE đúng filter. Controller
bằng `_FakeStore` (theo mẫu `test/ai_chat_history_test.dart`): sau khi lưu lượt trợ lý có id; vote
up → down → down (bỏ) đúng từng bước và gọi store đúng; vote khi chưa có id thì không làm gì;
lỗi store thì trả lại và ném; setReason chỉ khi đang down; open() một phiên có phiếu thì lượt mang
phiếu đó. Toàn bộ `flutter test` xanh, `flutter analyze` các file đổi sạch.

Commit: `feat(ai): lưu và đọc phiếu 👍/👎 cho câu trả lời (DFOI-223)`

---

### Task 3: S28 — nút 👍/👎 thật + chọn lý do

**`lib/prototype/screens/screens_ai.dart`:**
- `_answer` nhận cả lượt (`AiTurn`), không chỉ `AiReply`. Bỏ chú thích "ponytail: 👍/👎 là dữ liệu giả".
- 👍 `Key('s28-up-<id>')`, 👎 `Key('s28-down-<id>')`; đã chọn: 👍 màu `T.green`, 👎 màu `T.red`
  (dùng biến thể Fill của Phosphor nếu có, không thì Duotone đổi màu); chưa chọn `T.n500`; chưa có
  id → `T.n300`, không bấm được. Nút copy giữ nguyên.
- Bấm 👍 → `chat.vote(t, 'up')`. Bấm 👎 → `chat.vote(t, 'down')`; nếu kết quả là đang 'down' thì mở
  bottom sheet chọn lý do. Lỗi → `toast('Chưa lưu được đánh giá. Thử lại sau.', error: true)`.
- Bottom sheet (`showModalBottomSheet`, kiểu chữ `serif`, chip dùng `Chip2` của `design.dart`):
  tiêu đề "Câu trả lời chưa ổn ở đâu?"; 4 chip Sai thông tin (WRONG) / Không liên quan
  (IRRELEVANT) / Khó hiểu (UNCLEAR) / Khác (OTHER); chọn "Khác" thì hiện ô ghi chú (tối đa 500 ký
  tự); nút "Gửi" (chỉ bật khi đã chọn lý do) → `chat.setReason(...)`; "Bỏ qua" → đóng, phiếu 👎 vẫn giữ.
- Màn S28 đang dùng `_FakeStore`-tương thích qua `chat:`; không cần tham số mới.

**Test** (`test/ai_feedback_test.dart`): sau khi gửi và lưu xong, bấm 👍 → store nhận 'up', icon
đổi màu; bấm lại → bỏ; bấm 👎 → mở sheet, chọn "Khó hiểu" → Gửi → store nhận reason UNCLEAR;
"Bỏ qua" → không gọi setReason nhưng phiếu down vẫn còn; chọn "Khác" thì có ô ghi chú; câu trả lời
chưa có id → bấm không gọi store; store lỗi → toast, icon về như cũ; mở phiên cũ có phiếu → icon
đúng màu (AC4). Toàn bộ `flutter test` xanh, analyze sạch.

Commit: `feat(ai): S28 đánh giá câu trả lời 👍/👎 + lý do (DFOI-223)`

---

### Task 4: Docs

`CLAUDE.md`: dòng bảng migration sau 033:
`| 034 | **Chưa chạy.** Đánh giá câu trả lời AI (DFOI-223): ai_message_feedback, một phiếu mỗi tin trợ lý, RLS own-row; câu query cuối file liệt kê các câu bị 👎 kèm câu hỏi. Chạy sau 033. Chưa chạy thì bấm 👍/👎 báo "Chưa lưu được đánh giá" |`
Commit: `docs: 034 đánh giá câu trả lời AI`
