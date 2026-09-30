# Nối S28 (trợ lý AI) vào `POST /ai/chat` — DFOI-45, phần chữ

## Hiện trạng

| | |
|---|---|
| BE | `POST /ai/chat` chạy trên Render (BE #7 đã merge, thử live 30/09: 3/3 câu chuẩn đúng) |
| S28 | Prototype tĩnh trong `lib/prototype/screens/screens_ai.dart` |
| Giọng nói (AC2, S29) | **Ngoài phạm vi lần này** — làm ngay sau, `speech_to_text` đã có trong pubspec, đổ chữ vào cùng ô nhập |

Hợp đồng BE (`AiReply`):

```json
{ "reply": "…", "risk": "NONE|CAUTION|HIGH",
  "citations": [{"type": "monograph|drug", "id": "…", "label": "Chuyên luận Amoxicilin"}],
  "unverified": ["Xyzamol"], "actions": ["ASK_PHARMACIST"], "trace": ["…"] }
```

Request: `{"messages": [{"role": "user|assistant", "content": "…"}]}` — tối đa 20
lượt, mỗi lượt ≤ 4000 ký tự, lượt cuối phải là `user`. Lỗi: 400 (body sai), 401,
429 (`SpendCap`), 502 (Gemini / PostgREST lỗi), 503 (chưa có `GEMINI_API_KEY`).

## Thiết kế

### Ba mảnh

| File | Việc |
|---|---|
| `lib/features/ai/ai_chat_api.dart` | `AiChatApi.send(List<AiTurn>) → AiReply`. Theo khuôn `health_report_api.dart`: `http`, token phiên Supabase, `BACKEND_BASE_URL` nhưng **mặc định là `https://drfamilyoi-backend.onrender.com`** (build không có `env.json` vẫn chạy). Timeout 60 s — Render ngủ dậy ~30 s + agent ~10 s. Ném `AiChatException(message)` với câu tiếng Việt theo mã lỗi |
| `lib/features/ai/ai_chat_controller.dart` | `AiChatController extends ChangeNotifier`, một instance toàn app (`aiChat`). Giữ hội thoại + cờ `sending`. Sống qua đổi tab; `clear()` gọi từ `listenForSignOut()` có sẵn trong `lib/mode_switch.dart` khi đăng xuất; mở lại app là trống. Không lưu DB |
| `S28` trong `screens_ai.dart` | Thành `StatefulWidget` nghe controller. Giữ tên class và route `s28` |

Controller không nằm trong widget vì `TabShell` là `PageView` — trang cách 2 tab bị
huỷ — và `go(context, 's28')` dựng `TabShell` mới.

### Mô hình

```dart
class AiTurn {            // một lượt trong hội thoại
  final String role;      // 'user' | 'assistant'
  final String text;
  final AiReply? reply;   // chỉ lượt assistant
  final String? error;    // lượt user gửi hỏng: câu lỗi hiện dưới bong bóng
}
class AiReply { String reply; String risk; List<AiCitation> citations;
                List<String> unverified; bool askPharmacist; }
class AiCitation { String type; String id; String label; }
```

`trace` không parse — không hiện cho người dùng.

### Màn hình

Từ trên xuống:

1. Masthead giữ nguyên (`TRỢ LÝ · UC-43`, `GEMINI`).
2. Dòng "Lịch sử trò chuyện · 12 phiên" → S50 — **giữ dữ liệu giả** (UC-44, DFOI-119).
3. Bong bóng chào cố định, **không gửi lên BE**.
4. Thẻ tác vụ "Em đã soạn lịch nhắc…" → S30 — **giữ dữ liệu giả** (UC-41, DFOI-46
   sẽ thay bằng kết quả thật).
5. Hội thoại:
   - user: bong bóng xanh như prototype. Gửi hỏng thì dưới bong bóng có câu lỗi
     (đỏ) + "Thử lại".
   - assistant: nhãn `TRỢ LÝ`; `reply` hiện `**đậm**` (parser ~15 dòng, không
     thêm package, xuống dòng giữ nguyên); risk `HIGH` → viền trái đỏ + nhãn
     "NGUY CƠ CAO", `CAUTION` → viền vàng + "CẦN THẬN TRỌNG", `NONE` → không có
     gì; có `citations` → dòng `NGUỒN · label · label` (chưa bấm được — S36 chưa
     nối); `askPharmacist` → chip "Gặp dược sĩ" → S31; hàng đánh giá dưới cùng:
     👍/👎 **giả** (UC-45, DFOI-120), nút copy **thật** (`Clipboard.setData`).
6. Đang chờ: bong bóng "Đang tra dữ liệu thuốc…", ô nhập và nút gửi khoá.
7. Ô nhập thật (`maxLength` 4000, ẩn bộ đếm) + nút gửi. Nút mic giữ, vẫn → S29.
8. Dòng cố định dưới ô nhập: "Trợ lý không thay thế dược sĩ hay bác sĩ." (AC3,
   cùng với luật an toàn phía BE).

Mỗi chỗ giả có comment `// ponytail: dữ liệu giả, UC-xx thay` để tìm lại.

Tự cuộn xuống cuối khi có lượt mới.

### Luồng

1. Gửi: bỏ khoảng trắng hai đầu; rỗng thì bỏ qua. Thêm lượt user, `sending = true`.
2. Body = các lượt không có `error` + lượt đang gửi, lấy 20 lượt cuối. Lượt đang
   gửi luôn là lượt cuối và là `user`, đúng luật của BE.
3. Thành công: thêm lượt assistant. Hỏng: gắn `error` vào lượt user đó.
4. "Thử lại": xoá `error`, gửi lại lượt đó (nó vẫn là lượt cuối vì mọi gửi đều
   khoá ô nhập; nếu người dùng đã gửi câu khác sau đó thì lượt hỏng cũ không có
   nút thử lại — chỉ lượt cuối có).

### Câu lỗi

| | |
|---|---|
| 401, không có phiên | Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại. |
| 429 | Bạn đã hỏi khá nhiều. Vui lòng thử lại sau ít phút. |
| 503 | Trợ lý chưa được bật trên máy chủ. |
| 400 | Câu hỏi không hợp lệ. |
| 502, 5xx khác, timeout, mạng, JSON hỏng | Trợ lý đang bận. Vui lòng thử lại. |

## Kiểm thử

- `test/features/ai/ai_chat_api_test.dart` (`MockClient` của `package:http/testing`):
  parse đủ trường, header `Authorization`, mỗi mã lỗi ra đúng câu, timeout,
  JSON hỏng.
- `test/features/ai/ai_chat_controller_test.dart`: gửi thành công, gửi hỏng rồi
  thử lại, cắt còn 20 lượt, lượt hỏng không vào body, xoá khi đăng xuất.
- Một widget test: lượt `HIGH` có "NGUY CƠ CAO" và chip "Gặp dược sĩ".
- Trên máy thật, tài khoản test: ba câu chuẩn (Amoxicillin, Augmentin + Warfarin,
  Xyzamol).

## Ngoài phạm vi

Giọng nói (AC2 — làm ngay sau), lưu lịch sử (UC-44), đánh giá thật (UC-45), AI
soạn lịch nhắc (UC-41 / DFOI-46), bấm nguồn mở S36, hiện `trace`.

Chỉ giữ trong bộ nhớ là **tạm**, tới khi làm UC-44. Lúc đó cần migration mới
(`ai_chat_sessions` + `ai_chat_messages`, RLS own-row) — `chat_messages` hiện có
là chat với dược sĩ (khoá ngoại tới `consultation_sessions`), không dùng lại.
`AiChatController` là chỗ gắn vào: nạp khi mở, ghi sau mỗi lượt; màn hình và
`AiChatApi` không đổi, BE vẫn stateless.
