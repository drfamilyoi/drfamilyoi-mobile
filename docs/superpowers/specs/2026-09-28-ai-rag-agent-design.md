# Trợ lý AI tra dữ liệu thuốc trước khi trả lời (S28)

**Ngày:** 28/09/2026 · **Nhánh:** `feat/ai-rag-agent` ở cả hai repo — mobile (từ
`mobile/dev`) và `drfamilyoi-backend` (từ `dev`)

## Mục tiêu

`POST /ai/chat` hiện gọi Gemini một lần, dán hồ sơ sức khoẻ vào system prompt và
không tra gì cả. Bản này biến nó thành một agent nhỏ **luôn tra cơ sở dữ liệu thuốc
trước khi trả lời**. Việc "luôn tra" do code bảo đảm, không phải do prompt dặn.

## Xuất phát điểm

| | Hiện trạng |
|---|---|
| BE | Spring Boot 4 / Java 21, gói `ai`: `AiService` → `GeminiClient.ask()` đúng một lần. Client gửi cả hội thoại (≤ 20 tin), `SpendCap` giới hạn 30 câu/giờ/người. Không JDBC — mọi truy vấn đi qua PostgREST bằng JWT người dùng |
| Dữ liệu | `commercial_drugs` (danh mục thuốc đăng ký: `ten_thuoc`, `hoat_chat_chinh`, `ham_luong`, `so_dang_ky`, cờ rút số / hết hạn) và `clinical_monographs` (theo hoạt chất: chỉ định, chống chỉ định, tác dụng phụ, tương tác — **không có cột liều dùng**) đều đã có dữ liệu thật. Cả hai bật RLS, 0 policy |
| Dị ứng | `health_profiles.medical_data.allergies` là chữ tự do `{name, severity}`, không gắn với hoạt chất nào |
| Thuốc đang dùng | `medication_plans` chưa có màn nào ghi và chưa có policy — đọc ra luôn `[]` |
| S28 | Vẫn là prototype tĩnh |

## Những quyết định đã chốt

1. **"Harness" = vòng lặp do code điều khiển + luật của dự án.** Code quyết định
   từng bước và kiểm câu trả lời; model không bỏ qua bước tra được, không trả lời
   ngoài schema. Luật dự án: đọc bằng JWT người dùng để RLS quyết định, agent
   không ghi gì, giữ `SpendCap`, lỗi của nhà cung cấp không lộ ra client, không
   dùng `service_role` ở bất kỳ đâu trong đường chat.
2. **Phạm vi v1:** hỏi đáp về thuốc có trích nguồn từ DB + đối chiếu xung đột (dị
   ứng, thuốc đang dùng ↔ thuốc được hỏi). Chỉ BE và migration; S28 vẫn là
   prototype, thử bằng curl.
3. **Không tra được thuốc** → model được nói thông tin chung (thuốc thường dùng để
   làm gì); code tự gắn nhãn "chưa đối chiếu dữ liệu" và nút gặp dược sĩ. Không
   bao giờ nhận định an toàn, liều, tương tác cho thuốc chưa tra được.
4. **Không dùng vector ở v1.** Chuyên luận đã có cấu trúc theo hoạt chất, đủ cho
   câu hỏi nêu tên thuốc. `medicine_knowledge_vectors` để nguyên, vẫn deny-all.
5. **Gemini, key trả phí.** Giữ `GeminiClient` gọi thẳng REST; không thêm Spring
   AI hay LangChain4j.
6. **Thuốc đang dùng:** v1 vẫn đọc `medication_plans`, rỗng thì coi là "không
   biết" và nói ra. Phần này tự chạy khi màn thuốc và policy của nó có.

## Kiến trúc

### Vòng lặp

```
POST /ai/chat {messages}                                  route, auth giữ nguyên
 1. kiểm body + SpendCap                                                  đã có
 2. ngữ cảnh bằng JWT người dùng: hồ sơ sức khoẻ, medication_plans ACTIVE,
    danh sách tên chuyên luận (cache 1 giờ)
 3. ≤ 3 lần gọi Gemini, tool_config mode = ANY (model chỉ được gọi hàm):
      lần 1  [find_drugs]            bắt buộc tra; code thêm thuốc đang dùng vào danh sách tên
      lần 2  [find_drugs, answer]
      lần 3  [answer]                bắt buộc kết thúc — vòng lặp luôn dừng
 4. Verifier kiểm câu trả lời với những gì đã tra trong lượt này
 5. trả { reply, risk, citations, unverified, actions, trace }
```

Hai hàm khai báo cho Gemini:

| Hàm | Tham số | Ai thực thi |
|---|---|---|
| `find_drugs` | `names: string[]` | code gọi RPC `find_drugs` qua PostgREST bằng JWT người dùng |
| `answer` | `text: string`, `risk: NONE \| CAUTION \| HIGH` | không thực thi — đây là lối ra duy nhất của vòng lặp |

Nội dung model trả về được gửi lại **nguyên văn** ở lần gọi sau, để giữ
`thoughtSignature` của các model có thinking.

System prompt giữ nguyên các luật hiện có và thêm: mọi nhận định về thuốc chỉ lấy
từ kết quả `find_drugs`; luôn nói rõ thuốc đã tra được (tên + hoạt chất) để người
dùng thấy nếu khớp sai; thuốc không tra được chỉ nói thông tin chung; không tự nêu
liều khi dữ liệu không có; không gợi ý thuốc thay thế; dấu hiệu cấp cứu → gọi
115. Kèm danh sách thuốc đang dùng, hoặc một dòng nói app chưa có danh sách đó.

### Dữ liệu: `migrations/025_ai_drug_lookup.sql`

- Block 6 của 005 cho `commercial_drugs` và `clinical_monographs`: mọi người đã
  đăng nhập đều đọc được (CLAUDE.md đã cho chạy block này).
- `pg_trgm`, `unaccent`, hàm `f_unaccent()` IMMUTABLE, index GIN trigram trên tên
  đã chuẩn hoá (`ten_thuoc`, `active_ingredient_name`).
- `find_drugs(names text[]) → jsonb`, `security invoker`. Với mỗi tên:
  - so khớp mờ, không dấu (`word_similarity ≥ 0.6`, ngưỡng mặc định của
    `pg_trgm`) với tên hoạt chất và với tên thuốc; hoạt chất thắng khi bằng điểm;
  - khớp tên thuốc → hoạt chất lấy từ `monograph_id` cộng với từng phần của
    `hoat_chat_chinh` (bỏ ngoặc, bỏ hàm lượng, tách theo `; , +`);
  - trả `{query, match: ingredient | product | none, product, monographs[]}`.
    `monographs` là các cột của chuyên luận (bỏ `created_at`); `product` gồm
    `id, ten_thuoc, hoat_chat_chinh, ham_luong, dang_bao_che, so_dang_ky,
    is_da_rut_so_dang_ky, is_het_han`.
- `monograph_names() → text[]`, `security invoker` — để Verifier dò tên thuốc
  trong câu trả lời.
- Hai hàm chỉ cấp cho `authenticated`.

### Câu trả lời và Verifier

Model chỉ trả `{text, risk}`. Mọi thứ khác do code tính (`Verifier`, thuần Java,
không gọi mạng):

| Trường | Cách tính |
|---|---|
| `citations` | chuyên luận / thuốc đã tra mà tên xuất hiện trong `reply` |
| `unverified` | tên thuốc không có gì đã tra đứng sau: **mọi** tên `find_drugs` trả `none` hoặc trả `product` mà không có chuyên luận nào (dù câu trả lời có nhắc hay không), và tên chuyên luận (từ `monograph_names()`, ≥ 5 ký tự) có trong câu trả lời mà không được tra và không xuất hiện trong nội dung chuyên luận đã tra. Tên câu trả lời có dùng (so không dấu, hoặc khớp từ đầu ≥ 4 chữ) thêm một dòng "Thông tin về X chưa được đối chiếu với dữ liệu thuốc của DrFamilyOi."; các tên còn lại chung một dòng "Một số thuốc bạn hỏi chưa được đối chiếu…". Trước khi Verifier chạy, code (không phải model, không gọi thêm Gemini) tra lại một lần bằng `find_drugs` các tên chuyên luận câu trả lời nhắc mà chưa được tra (tối đa 10, trace ghi `find_drugs (kiểm lại) […]`); kết quả **chỉ** đưa vào lưới xung đột (dị ứng, tương tác → risk, dòng ⚠, `ASK_PHARMACIST`). Model viết về các thuốc đó mà chưa thấy chuyên luận, nên tên vẫn là `unverified` kèm dòng "chưa được đối chiếu", không được trích nguồn, và nội dung chuyên luận tra lại không dùng để coi tên khác là đã đối chiếu. Thuốc đang dùng mà code tự thêm vào lần tra đầu (model không hỏi) nếu không có trong DB thì không tính là `unverified` |
| `risk` | max(risk của model, lưới xung đột). Code nâng được, không hạ được |
| `actions` | `ASK_PHARMACIST` khi risk ≥ CAUTION hoặc có `unverified` |
| `trace` | một dòng mỗi bước, theo kiểu "Nhật ký agent" của S30: `find_drugs ["Amoxicillin"] → Amoxicilin`, `check_allergy Penicillin ↔ Amoxicilin → HIGH`, `answer risk=HIGH` |

**Lưới xung đột** — chạy trên mọi kết quả tra, bất kể model nói gì:

- dị ứng (≥ 4 ký tự) nằm trong tên, nhóm dược lý hoặc chống chỉ định của một
  chuyên luận → HIGH;
- tên hoạt chất A nằm trong phần tương tác của B, hoặc ngược lại → CAUTION;
- thuốc bị rút số / hết hạn số đăng ký → một dòng ghi chú.

Mỗi phát hiện luôn thêm một dòng cảnh báo cố định vào cuối `reply`, kể cả khi
model đã nói — một câu lặp còn hơn một cảnh báo bị mất.

So khớp tên theo cách viết INN tiếng Việt: chữ thường, `ph → f`, gộp chữ cái lặp,
nên "Penicillin" khớp "…aminopenicilin". **Giữ dấu** — bỏ dấu thì "trứng" thành
"trung" và khớp nhầm "trung bình". (RPC thì bỏ dấu, vì ở đó là tra mờ có chấm
điểm, không phải kiểm chuỗi con.)

`reply` = chữ của model + các dòng code thêm, nên tự nó đã đủ nghĩa. Các trường có
cấu trúc để S28 sau này tô màu và hiện nút.

### Lỗi và giới hạn

- Lỗi khi đọc hồ sơ, thuốc đang dùng hoặc `monograph_names` → 502. Không trả lời
  khi đang mù — luật hiện có, mở rộng thêm.
- Lỗi trong vòng lặp (Gemini không trả hàm nào, tham số hỏng, RPC lỗi) → ghi log,
  502 "assistant unavailable".
- 30 s mỗi lần gọi Gemini (đã có), tối đa 3 lần; `SpendCap` vẫn đếm theo câu hỏi.
- Nội dung lỗi của nhà cung cấp chỉ vào log.

## Kiểm thử

- **Unit (chạy trong CI, không mạng):** `VerifierTest` (chuẩn hoá tên, lưới dị
  ứng / tương tác, không hạ risk, nhãn chưa đối chiếu, trích nguồn, cờ đăng ký),
  `AgentLoopTest` (hàm được phép ở mỗi lần gọi, thêm thuốc đang dùng ở lần 1, gửi
  lại lượt model nguyên văn, kết thúc bắt buộc, lỗi khi không có hàm),
  `AiPureTest` cập nhật cho prompt mới.
- **Eval (chỉ chạy với `-Pevals`):** khoảng 12 ca tiếng Việt, kết quả `find_drugs`
  cố định + Gemini thật: dị ứng penicillin ↔ Amoxicillin, Augmentin + Warfarin,
  gõ sai tên, thuốc không có trong DB, hỏi liều, "cảm ơn", prompt injection đòi
  kê đơn, dấu hiệu quá liều…
- **Migration:** 025 kết thúc bằng các câu query kiểm tra, như mọi migration.
- **Sau deploy:** curl `/ai/chat` bằng token thật với ba câu hỏi chuẩn.

## Thứ tự triển khai

1. Chạy 025 trong SQL editor, rồi chạy phần kiểm tra ở cuối file.
2. Sau đó mới merge BE vào `dev` (Render tự deploy). Làm ngược lại thì thiếu
   `find_drugs` → mọi câu hỏi AI trả 502.

## Ngoài phạm vi

Nối S28 trong Flutter, AI soạn lịch nhắc (S30 / UC-41), lịch sử trò chuyện
(UC-44), đánh giá câu trả lời (UC-45), vector / embedding (thêm khi nạp toàn văn
Dược thư — liều dùng, các mục dài), từ điển đồng nghĩa bệnh ("tiểu đường" ↔ "đái
tháo đường"), gắn dị ứng với hoạt chất ở S10, người thân hỏi hộ.

## Giới hạn đã biết

- Code chứng minh được là đã tra, gắn nhãn thứ chưa đối chiếu, và không để model
  "cãi" khỏi một xung đột đã phát hiện. Code **không** chứng minh được từng câu
  khớp với nội dung chuyên luận — eval đo việc đó.
- Lưới xung đột là so chuỗi: bỏ sót khi tên khác hẳn nhau (dị ứng "Aspirin" ↔
  chuyên luận "Acid acetylsalicylic"). Phần đó dựa vào model, eval theo dõi.
- Thuốc model nhắc tới mà không có trong DB và cũng không được tra thì không dò ra.
- Tên biệt dược mà model không tra và câu trả lời có nhắc thì không được kiểm
  (monograph_names chỉ có hoạt chất). Hướng làm sau: hàm SQL
  `mentioned_drugs(text)` quét câu hỏi tìm tên thuốc + hoạt chất, thêm vào lần tra
  đầu như thuốc đang dùng — cần chỉnh ngưỡng trên dữ liệu thật.
- Cache tên chuyên luận theo từng instance, làm mới mỗi giờ.
