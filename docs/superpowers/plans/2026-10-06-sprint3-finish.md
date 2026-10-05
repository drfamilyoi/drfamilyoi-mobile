# Sprint 3 — phần còn lại của Khoa (sau khi gỡ chặn của Phú) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Đóng phần Sprint 3 của Khoa: dev xanh lại (S28), bắt được nhiều tương tác hơn (cặp tuyển chọn, DFOI-60/42), lưu ý thực phẩm ở S19/S23 và ở chat, push cho lời mời gia đình bằng email — rồi giao QA cho Thịnh.

**Architecture:** Bảng `drug_interactions` (044) viết tay từ tờ HDSD FDA, BE đọc qua RLS bằng token người dùng (cache 1 giờ) và đưa vào cùng lưới xung đột với chuyên luận (`Verifier.conflicts`); cặp thực phẩm thành `foods` (không bao giờ chặn lưu). Push lời mời là một endpoint BE mới (giữ key FCM), app gọi không chờ ngay sau RPC mời của 043.

**Tech Stack:** Flutter 3.41.9 + Supabase (RLS, PGlite để kiểm SQL offline); Spring Boot (Java, Jackson 3, MockRestServiceServer); FCM HTTP v1.

---

## Trạng thái khi giao (06/10/2026) — code đã viết và đã kiểm, CHƯA push

Toàn bộ code dưới đây đã chạy test ở thời điểm lập plan và nằm trong các commit **local**. Thực
thi plan = kiểm lại, chạy migration, push (hỏi Khoa trước **mỗi** lần push), mở PR, Jira. Bản sao
từng commit dưới dạng patch: `D:\Claudecode-android\sprint3-finish-patches\` (`git am` nếu nhánh
local mất).

| Repo / thư mục | Nhánh (local) | Base | Commit | Kiểm lúc lập plan |
|---|---|---|---|---|
| BE `D:\Claudecode-android\be-sprint3-finish` (worktree của drfamilyoi-backend-java) | `feat/sprint3-finish` | `origin/dev` c48bb2a | f3744d0 (cặp tuyển chọn), c17e760 (push lời mời) | `mvnw test`: 220 chạy, 3 fail = `PharmacistControllerTest` có sẵn trên dev |
| App `D:\Claudecode-android\app-s28-fix` | `fix/s28-mic-hint` | `mobile/dev` 5e53a6a | e737d50 | `flutter test` 304/304, analyze 27 (= dev) |
| App `D:\Claudecode-android\app-sprint3-finish` | `feat/sprint3-finish` | `feat/dfoi-41-onto-dev` e813a63 (PR #45) | 5f12a76 (044), ba29b60 (S19/S23), 3b89963 (push), e3d93e7 (docs) | 309 pass + 3 fail S28 (fix ở nhánh trên); gộp với `fix/s28-mic-hint` → **312/312**; analyze 28 (= #45) |

PGlite: `scripts/interactions/test044.mjs` → `044 OK`; `scripts/foods/test032.mjs` → `032 OK (859 món)`.
Mọi tên hoạt chất trong 044 đã đối chiếu với `find_drugs` thật 06/10 (71 tên; 5 cách viết phụ của
muối sắt/calci bị find_drugs đưa đi chỗ khác — mỗi nhóm muối vẫn có ít nhất một cách viết khớp).

## Quyết định đã chốt với Khoa (06/10/2026)

- Làm cả bốn: sửa 3 test S28, bảng cặp tương tác tuyển chọn, lưu ý thực phẩm, push lời mời email.
- Cặp tương tác: **mình tự soạn**, mỗi dòng có nguồn, đánh dấu "chưa được dược sĩ duyệt" trong dữ liệu
  và trên màn tới khi dược sĩ duyệt.
- Cặp chưa duyệt vẫn mang **mức thật** (Warfarin–Fluconazol = NGUY CƠ CAO); người dùng vẫn bấm "Vẫn lưu" được.
- Lưu ý thực phẩm: ở **S28 chat** (code thêm dòng, không để model quyết) **và** sau khi lưu ở S19
  (S23 chỉ để đọc, không bao giờ chặn lưu).
- Evals: **không** chạy Gemini thật — chỉ unit test; **tạo ticket QA cho Thịnh** khi xong.
- FCM trên Render: đã cấu hình (job nhắc thuốc đang push được).
- DFOI-45: không rõ vì sao Thịnh chuyển về In Progress → comment hỏi.
- Huy 037: có lỗ bảo mật → **đã tạo DFOI-227** cho Huy (06/10), không làm gì thêm ở plan này.

## Không làm (cố ý)

- Chưa có dược sĩ duyệt 044 — chỉ có câu SQL duyệt từng dòng (đầu file 044).
- Push khi app đã tắt hẳn: bấm thông báo mở app như thường (S14), không nhảy S11 (`getInitialMessage` bỏ qua).
- `find_drugs` khớp nhầm "Sắt fumarat" → Formoterol fumarat: lỗi của 026, không sửa ở đây (ghi vào QA).
- Không thêm case eval mới (Khoa chọn không chạy Gemini thật).

---

### Task 0: Kiểm tra trước khi làm

**Files:** không sửa gì.

- [ ] **Step 1: Fetch và xem base có chạy không**

```powershell
git -C D:\Claudecode-android\drfamilyoi-merge-pharmacist fetch mobile
git -C D:\Claudecode-android\drfamilyoi-backend-java fetch origin
git -C D:\Claudecode-android\drfamilyoi-merge-pharmacist log --oneline -1 mobile/dev                    # mong đợi 5e53a6a
git -C D:\Claudecode-android\drfamilyoi-merge-pharmacist log --oneline -1 mobile/feat/dfoi-41-onto-dev  # mong đợi e813a63
git -C D:\Claudecode-android\drfamilyoi-backend-java log --oneline -1 origin/dev                        # mong đợi c48bb2a
```

- [ ] **Step 2: Nếu base đã chạy** (ai đó merge vào dev / #45 có commit mới): rebase nhánh **local, chưa push**
  lên base mới — được phép vì chưa ai khác có nhánh này. Không bao giờ rebase/force-push nhánh chung.

```powershell
git -C D:\Claudecode-android\app-s28-fix rebase mobile/dev
git -C D:\Claudecode-android\app-sprint3-finish rebase mobile/feat/dfoi-41-onto-dev   # hoặc mobile/dev nếu #45 đã merge
git -C D:\Claudecode-android\be-sprint3-finish rebase origin/dev
```

  Xung đột thì dừng và báo Khoa. Sau rebase chạy lại test của Task 1, 3, 4/6 (lệnh ở từng task).

- [ ] **Step 3: Migration 044 vẫn là số trống** — `git -C D:\Claudecode-android\drfamilyoi-merge-pharmacist ls-tree --name-only mobile/dev migrations/ | Select-String "^migrations/044"` ra rỗng, và bảng số trong CLAUDE.md không ai giữ 044.

---

### Task 1: S28 — hiện lại dòng "Đang nghe…" / lỗi micro (dev xanh lại)

**Vì sao:** ff3e8bb (Thịnh) đổi sang một nút mic/sóng âm/gửi và bỏ mất dòng hiện `_micError` —
bị từ chối quyền micro thì im lặng. Test của chính Thịnh vẫn chờ chữ "Đang nghe… nói xong bấm sóng
âm để dừng." Test UC-41 gõ chữ rồi bấm `s28-send` ngay, nhưng nút gửi chỉ hiện sau một frame.

**Files:** (commit e737d50 trên `fix/s28-mic-hint`)
- Modify: `lib/prototype/screens/screens_ai.dart` (trước dòng "Trợ lý không thay thế dược sĩ hay bác sĩ.")
- Modify: `test/ai_schedule_test.dart` (test "S28: thẻ UC-41 thật…")

- [ ] **Step 1: Thấy test đỏ trên dev**

Run: `cd D:\Claudecode-android\app-s28-fix; git checkout mobile/dev -- lib/prototype/screens/screens_ai.dart test/ai_schedule_test.dart; flutter test test/ai_chat_test.dart test/ai_schedule_test.dart`
Expected: 3 fail (2 ở `ai_chat_test.dart` nhóm "S28 giọng nói", 1 "S28: thẻ UC-41 thật"). Rồi `git checkout HEAD -- lib/prototype/screens/screens_ai.dart test/ai_schedule_test.dart` để lấy lại bản sửa.

- [ ] **Step 2: Code (đã có trong commit)**

```dart
              // screens_ai.dart — ngay sau Row ô nhập + nút, trước SizedBox(height: 8) và dòng miễn trừ
              // Không có dòng này thì bị từ chối quyền micro là im lặng (DFOI-45 AC2).
              if (_listening || _micError != null) ...[
                const SizedBox(height: 8),
                Text(_listening ? 'Đang nghe… nói xong bấm sóng âm để dừng.' : _micError!,
                    style: serif(12.5, color: _listening ? T.green : T.red, height: 1.4)),
              ],
```

```dart
    // ai_schedule_test.dart
    await tester.enterText(find.byType(TextField), 'Nhắc mình uống Metformin 8h sáng và tối');
    await tester.pump(); // có chữ thì nút mic mới đổi thành nút gửi
    await tester.tap(find.byKey(const Key('s28-send')));
```

- [ ] **Step 3: Chạy**

Run: `cd D:\Claudecode-android\app-s28-fix; flutter test; flutter analyze; git checkout -- pubspec.lock`
Expected: `+304: All tests passed!`, `27 issues found` (bằng dev).

---

### Task 2: Migration 044 `drug_interactions` + alias "rượu"

**Files:** (commit 5f12a76 trên `feat/sprint3-finish`)
- Create: `migrations/044_drug_interactions.sql`
- Create: `scripts/interactions/test044.mjs`
- Modify: `scripts/foods/aliases.csv` (thêm `14012,rượu`)
- Modify: `migrations/035_foods_data.sql` (build lại — đúng **một dòng** đổi: `'{}'::text[]` → `array['rượu']` ở món 14012)

- [ ] **Step 1: Đọc lại bảng (đã có trong commit)**

```sql
create table if not exists public.drug_interactions (
  id          text primary key,
  drugs_a     text[] not null check (cardinality(drugs_a) > 0),
  drugs_b     text[] not null default '{}',
  food_tag    text references public.food_tags (tag),
  severity    text not null check (severity in ('HIGH', 'CAUTION')),
  effect      text not null,
  advice      text not null,
  source      text not null,
  reviewed_by text,
  reviewed_at timestamptz,
  constraint drug_interactions_one_other_side check ((food_tag is null) = (cardinality(drugs_b) > 0))
);
-- RLS: "interactions read all" for select to authenticated; revoke all from anon, authenticated; grant select to authenticated.
-- insert … on conflict (id) do update (không đụng reviewed_*); update foods set aliases = array_append(aliases,'rượu') where code='14012' and chưa có.
```

39 dòng. Thuốc–thuốc (28): `vka-nsaid` H, `vka-azole` H, `vka-metronidazol-cotrimoxazol` H, `vka-antibiotic` C,
`vka-amiodaron` H, `clopidogrel-ppi` H, `statin-strong-cyp3a4` H, `statin-fibrat-ciclosporin` H, `simvastatin-amiodaron` C, `atorvastatin-cyp3a4` C,
`digoxin-amiodaron` H, `digoxin-verapamil-clarithromycin` C, `methotrexat-cotrimoxazol` H, `methotrexat-nsaid` C,
`lithi-nsaid-acei` H, `spironolacton-kali` H, `spironolacton-acei` C, `kali-acei` C, `tramadol-ssri` H,
`serotonergic-maoi` H, `theophylin-ciprofloxacin` H, `theophylin-macrolid` C, `carbamazepin-macrolid` H,
`colchicin-cyp3a4` H, `alopurinol-azathioprin` H, `pde5-nitrat` H, `levothyroxin-calci-sat` C, `khang-sinh-calci-sat` C.
Thuốc–thực phẩm (11): `vka-vitamin-k` (giau_vitamin_k), `vka-ruou`, `metronidazol-ruou` H, `metformin-ruou`,
`paracetamol-ruou`, `tramadol-ruou` H (co_con), `statin-buoi` (buoi), `maoi-tyramin` (tyramin),
`khang-sinh-sua` (giau_calci), `levothyroxin-dau-nanh` (dau_nanh), `spironolacton-kali-thuc-pham` (giau_kali).
Nguồn từng dòng: tờ HDSD FDA của thuốc đó (Coumadin, Plavix, Zocor, Lanoxin, Cipro, Colcrys, Imuran, Viagra, Synthroid…).

**Quy tắc viết tên (BE khớp theo nó):** nguyên từ, sau `Verifier.key` (chữ thường, ph→f, bỏ chữ lặp),
cho phép thêm "e" tiếng Anh ở cuối; **dưới 5 chữ không bao giờ khớp** — ghi rõ muối ("Calci carbonat",
"Sắt (II) sulfat"); "Calci" trơn sẽ khớp nhầm "Calci pantothenat".

- [ ] **Step 2: Chạy test PGlite**

Run: `cd D:\Claudecode-android\app-sprint3-finish\scripts\interactions; npm install --no-save @electric-sql/pglite@0.5.8; node test044.mjs`
Expected: `044 OK` (39 dòng / 11 thực phẩm / dòng không đổi giữ dấu duyệt, dòng đổi nội dung mất dấu duyệt, dòng bỏ khỏi file bị xoá; "rượu" → "Rượu trắng (cồn 39 g)";
alias không lặp; không tên nào dưới 5 chữ; constraint một bên kia; FK tag; authenticated chỉ đọc; anon không đọc).

Run: `cd ..\foods; npm install --no-save @electric-sql/pglite@0.5.8; node test032.mjs`
Expected: `032 OK (859 món)`.

- [ ] **Step 3 (chỉ khi cần build lại 035):** `out/` bị gitignore; mượn cache của `drfamilyoi-food-data`:

```powershell
cd D:\Claudecode-android\app-sprint3-finish\scripts\foods
New-Item -ItemType Junction -Path out -Target D:\Claudecode-android\drfamilyoi-food-data\scripts\foods\out
python build.py
git diff --stat ..\..\migrations\035_foods_data.sql   # mong đợi: 1 insertion, 1 deletion
cmd /c rmdir out    # chỉ xoá junction, KHÔNG Remove-Item -Recurse (sẽ xoá cache gốc)
```

---

### Task 3: BE — cặp tuyển chọn trong lưới xung đột (DFOI-60, DFOI-42)

**Files:** (commit f3744d0 trên BE `feat/sprint3-finish`)
- Create: `src/main/java/com/dfoi/drfamilyoi/ai/CuratedPair.java` — record một dòng 044 + `parse(JsonNode)`, `SELECT`
- Create: `src/main/java/com/dfoi/drfamilyoi/ai/CuratedInteractions.java` — `drugPairs`, `foodNotes`, `foodTags`, `attachFoodNotes`, `match`, `hits`
- Create: `src/main/java/com/dfoi/drfamilyoi/ai/InteractionTable.java` — `@Component`, đọc `drug_interactions` bằng token người dùng, cache 1 giờ, lỗi → rỗng (trước khi 044 chạy)
- Modify: `ai/Verifier.java` — overload `conflicts(items, allergies, conditions, curated)` và `verify(…, curated)`; cặp tuyển chọn đi trước, cặp chuyên luận trùng thì bỏ
- Modify: `dto/response/MedicationCheck.java` — `Conflict.source` (`@JsonInclude(NON_NULL)`, ctor 6 tham số giữ nguyên), `MedicationCheck.foods`
- Modify: `service/AiService.java` — inject `InteractionTable`; medication-check trả `foods` (lọc như `conflicts`); chat gọi `foodNotes(...)` trước `FoodCitations.attach`
- Test: `ai/CuratedInteractionsTest.java` (mới), `ai/InteractionTableTest.java` (mới), `ai/VerifierConflictsTest.java`, `service/AiServiceVerifyTest.java`, `controller/MedicationCheckControllerTest.java` (+`"foods": []` ở 3 JSON so khớp chặt), `AiControllerTest`/`AiUnconfiguredTest` (+`@MockitoBean InteractionTable interactions;`)

- [ ] **Step 1: Đọc lại phần lõi (đã có trong commit)**

```java
// CuratedInteractions — luật khớp
static boolean hits(String text, List<String> terms) {
    String k = Verifier.key(text);
    for (String t : terms) {
        String term = Verifier.key(t).trim();
        if (term.length() >= 5
                && Pattern.compile("(?<!\\p{L})" + Pattern.quote(term) + "e?(?!\\p{L})").matcher(k).find()) return true;
    }
    return false;
}
// match(item, terms): tên chuyên luận khớp → tên đó; không thì hoat_chat_chinh của biệt dược → ten_thuoc; không thì null.
// drugPairs: mỗi vế một item khác nhau (hai hoạt chất của một biệt dược không tương tác), mỗi (cặp, a, b) một lần;
//   Conflict("INTERACTION", severity, [a, b], null, "", "⚠ a + b: effect advice[ + UNREVIEWED]", source)
// foodNotes(items, tags|null, pairs): Conflict("FOOD", severity, [thuốc], tag, "", "⚠ Đang dùng X: effect advice…", source)
// UNREVIEWED = " (Thông tin tham khảo, chưa được dược sĩ DrFamilyOi duyệt.)"
```

```java
// AiService.chat
List<CuratedPair> curated = interactions.pairs(db);
...
AiReply reply = verify(r, Verifier.allergies(profile), known, names -> findDrugs(db, names), curated);
reply = foodNotes(reply, r.foods(), meds, curated, names -> findDrugs(db, names));   // một find_drugs, chỉ khi món đã tra có tag mà cặp nào đó nói tới
reply = FoodCitations.attach(reply, r.foods());
```

- [ ] **Step 2: Chạy**

Run: `cd D:\Claudecode-android\be-sprint3-finish; .\mvnw.cmd -q test "-Dtest=CuratedInteractionsTest,InteractionTableTest,VerifierConflictsTest,VerifierTest,AiServiceVerifyTest,MedicationCheckControllerTest,AiControllerTest,AiUnconfiguredTest,AgentLoopTest,FoodCitationsTest"`
Expected: không in gì (quiet = xanh).

---

### Task 4: App — S23 hiện nguồn + lưu ý thực phẩm; S19 lưu xong mở lưu ý

**Files:** (commit ba29b60)
- Modify: `lib/features/ai/medication_check.dart` — `MedicationConflict.source`, `MedicationCheck.foods`; `checkBeforeSaving` trả `Future<MedicationCheck?>` (null = huỷ; máy chủ bận = `const MedicationCheck()`); `SavedWithNotes`, `notesAfterSave`
- Modify: `lib/prototype/screens/screens_rx.dart` — S19 `_save`
- Modify: `lib/prototype/screens/screens_safety.dart` — `_conflict` có "Nguồn: …", `_foods`, `_savedWithNotes`, S23 nhận `SavedWithNotes`, dòng miễn trừ thêm "tờ hướng dẫn sử dụng"
- Test: `test/medication_check_test.dart` (`_SaveButton` dùng `!= null`; +4 test)

- [ ] **Step 1: Đọc lại phần lõi (đã có trong commit)**

```dart
// S19 _save
final check = await checkBeforeSaving(context, name);
if (check == null || !mounted) return;
... lưu ...
if (mounted) {
  toast('Đã lưu lịch nhắc thuốc');
  // Lưu ý thực phẩm (044) chưa ai thấy: S23 cho đọc, lịch đã lưu rồi.
  final notes = notesAfterSave(check);
  notes == null ? go(context, 's18') : go(context, 's23', notes);
}

// medication_check.dart
SavedWithNotes? notesAfterSave(MedicationCheck check) =>
    check.foods.isNotEmpty && check.conflicts.isEmpty ? SavedWithNotes(check) : null;
```

- [ ] **Step 2: Chạy**

Run: `cd D:\Claudecode-android\app-sprint3-finish; flutter test test/medication_check_test.dart`
Expected: `+22: All tests passed!`

---

### Task 5: BE — `POST /family/invites/{id}/notify`

**Files:** (commit c17e760)
- Modify: `jobs/Notification.java` — thêm `channel` (ctor 4 tham số = `medication_reminders`, job nhắc thuốc không đổi)
- Create: `service/FamilyInviteService.java` — đọc lời mời bằng token người gọi (`id`, `caregiver_id = sub`, `status = pending`, lấy `invitee_id`); không thấy → 404; id không phải uuid → 400; 10 phút một push mỗi lời mời (bộ nhớ, `ponytail`); `fcm_token` của người nhận + tên người mời đọc bằng `service_role`; mọi lỗi sau bước sở hữu → `false`, không ném
- Create: `controller/FamilyController.java` — 202 `{"sent": bool}`
- Test: `controller/FamilyControllerTest.java` (6 test)
- Docs: `README.md` (bảng endpoint), `CLAUDE.md` (mục curated pairs ở commit f3744d0)

- [ ] **Step 1: Đọc lại phần lõi (đã có trong commit)**

```java
return fcm.send(new Notification(token, "Lời mời vào nhóm gia đình",
        (from.isBlank() ? "Một người" : from) + " mời bạn vào nhóm gia đình trên DrFamilyOi. Mở tab Gia đình để chấp nhận hoặc từ chối.",
        Map.of("type", "FAMILY_INVITE"), "family_invites"));
```

- [ ] **Step 2: Chạy cả bộ**

Run: `cd D:\Claudecode-android\be-sprint3-finish; .\mvnw.cmd -q test`
Expected: `Tests run: 220, Failures: 3` — đúng 3 cái `PharmacistControllerTest.review*` (403 thay vì 400) đã đỏ sẵn trên `origin/dev`, không phải của nhánh này.

---

### Task 6: App — push lời mời, bấm vào mở S11

**Files:** (commit 3b89963)
- Modify: `lib/features/family/family_service.dart` — `inviteByEmail` lấy id rồi `unawaited(notifyInvitee(id, token: …))`; `notifyInvitee` POST tới BE, không bao giờ ném
- Modify: `lib/features/auth/push_notification_service.dart` — `familyInvitePush = 'FAMILY_INVITE'`, kênh `family_invites` (tạo cùng kênh nhắc thuốc), `onMessage` dùng kênh riêng + payload, `onMessageOpenedApp` → `openFamilyInvites()` (bỏ qua khi đang ở chế độ dược sĩ)
- Modify: `lib/features/rx/medication_tasks.dart` — `_onNotificationTap`: payload lời mời → S11, không mở S25
- Modify: `lib/main.dart` — app mở từ thông báo lời mời thì không mở S25
- Modify: `lib/prototype/screens/screens_profile.dart` — toast S12 "Họ sẽ nhận thông báo và chấp nhận trong tab Gia đình."
- Test: `test/family_invite_push_test.dart` (2 test)

- [ ] **Step 1: Chạy cả bộ app (gộp thử với Task 1)**

```powershell
cd D:\Claudecode-android\app-sprint3-finish
git merge --no-commit --no-ff fix/s28-mic-hint
flutter test            # mong đợi: +312: All tests passed!
git checkout -- pubspec.lock
git merge --abort       # chỉ thử, không giữ merge
flutter analyze         # mong đợi: 28 issues (bằng #45)
```

---

### Task 7: Docs (đã có trong commit e3d93e7)

- `CLAUDE.md` (mobile): dòng `POST /ai/medication-check` nói 044 + `foods`; dòng mới `POST /family/invites/{id}/notify`; dòng migration **044 — Chưa chạy**.
- Plan này nằm cùng nhánh `feat/sprint3-finish` (commit riêng `docs: plan phần còn lại Sprint 3`, sau e3d93e7).

---

### Task 8: Chạy 044 và 045 trên Supabase (Khoa chạy)

- [ ] **Step 1:** Khoa mở `migrations/044_drug_interactions.sql` (nhánh `feat/sprint3-finish`), dán **cả file** vào SQL editor, Run.
- [ ] **Step 1b:** Rồi `migrations/045_family_invites_lockdown.sql` (cả file). Ba câu kiểm cuối file: 3 policy (create code / read / revoke), rồi `false, true, false`. Kiểm offline: `scripts/family/test042.mjs` in `045 OK`.
- [ ] **Step 2:** Chạy 4 câu kiểm cuối file. Mong đợi: `39, 11`; `0`; `interactions read all / SELECT`; `Rượu trắng (cồn 39 g)`.
- [ ] **Step 3:** Sửa dòng 044 và 045 trong `CLAUDE.md` thành `**Đã chạy <ngày>.**`, commit `docs: 044, 045 đã chạy <ngày>` trên `feat/sprint3-finish`.

Thứ tự bắt buộc: **044 trước khi deploy BE** (BE thiếu bảng vẫn chạy, nhưng không có cặp tuyển chọn).

---

### Task 9: Push + PR — hỏi Khoa trước MỖI lần `git push`

- [ ] **Step 1: BE** (sau Task 8). Hỏi → `git -C D:\Claudecode-android\be-sprint3-finish push -u origin feat/sprint3-finish` →

```powershell
gh pr create --repo drfamilyoi/drfamilyoi-backend --base dev --head feat/sprint3-finish --title "feat(ai): cặp tương tác tuyển chọn (044), lưu ý thực phẩm; push lời mời gia đình (DFOI-60, DFOI-42)" --body-file <file>
```

Body (file UTF-8):

```markdown
## Gì
- `drug_interactions` (migration 044 ở repo mobile, **đã chạy**) vào lưới xung đột: cặp thuốc–thuốc mang mức riêng + `source`, thay dòng chuyên luận cho cùng cặp. Chuyên luận thật chỉ bắt 8/25 cặp kinh điển.
- `POST /ai/medication-check` trả thêm `foods` (lưu ý thực phẩm, không tính vào `risk`) và `conflicts[].source`.
- Chat: hỏi về món có tag (rau muống, bia, bưởi…) khi đang dùng thuốc khớp cặp → code thêm dòng ⚠, nâng risk, chip dược sĩ.
- `POST /family/invites/{id}/notify`: push cho người được mời bằng email (043). Chỉ lời mời chờ của chính người gọi, 10 phút một lần, kênh `family_invites`.

## Kiểm
- `mvnw test`: 220, chỉ 3 `PharmacistControllerTest.review*` đỏ sẵn trên dev.
- Không chạy eval Gemini thật (quyết định 06/10) — QA trên máy: ticket của Thịnh.
- Trước 044 bảng thiếu → `InteractionTable` trả rỗng, check chạy như cũ (không 502).

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

- [ ] **Step 2: App S28.** Hỏi → `git -C D:\Claudecode-android\app-s28-fix push -u mobile fix/s28-mic-hint` → `gh pr create --repo drfamilyoi/drfamilyoi-mobile --base dev --head fix/s28-mic-hint --title "fix(ai): S28 hiện lại dòng Đang nghe… và lỗi micro (DFOI-45)"`, body: vì sao (ff3e8bb bỏ dòng `_micError`; test UC-41 thiếu `pump`), kiểm 304/304, dòng 🤖.

- [ ] **Step 3: App sprint3-finish** (plan này đã commit trên nhánh). Hỏi → `git -C D:\Claudecode-android\app-sprint3-finish push -u mobile feat/sprint3-finish` → PR **base `feat/dfoi-41-onto-dev`** (xếp chồng trên #45; đổi base sang `dev` sau khi #45 merge):

```powershell
gh pr create --repo drfamilyoi/drfamilyoi-mobile --base feat/dfoi-41-onto-dev --head feat/sprint3-finish --title "feat: cặp tương tác tuyển chọn (044), lưu ý thực phẩm S19/S23, push lời mời gia đình" --body-file <file>
```

Body: 044 (39 cặp, chưa dược sĩ duyệt, đã chạy), S23/S19, push + kênh riêng + sửa "bấm thông báo cục bộ nào cũng mở S25", kiểm (309 + 3 S28 fix ở PR kia; gộp 312/312; `test044.mjs`, `test032.mjs`), cần BE PR merge trước, dòng 🤖.

Merge: BE trước (Render deploy từ `dev`), rồi app — merge là việc của Khoa/Thịnh.

---

### Task 10: Kiểm live sau khi BE deploy (không tốn Gemini)

- [ ] **Step 1:** Đăng nhập tài khoản test (BE `.env`: `TEST_EMAIL`, `TEST_PASSWORD`, `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`) lấy access token. Node trên máy này **không ra được mạng tới Supabase** (timeout) — dùng PowerShell `Invoke-RestMethod`.
- [ ] **Step 2:**

```powershell
$h = @{ Authorization = "Bearer $tok" }
Invoke-RestMethod -Method Post -Uri https://drfamilyoi-backend.onrender.com/ai/medication-check -Headers $h -ContentType 'application/json; charset=utf-8' -Body '{"name":"Warfarin"}'
```

Mong đợi: `foods` có dòng `giau_vitamin_k` "⚠ Đang dùng Warfarin: …", `source` là "Tờ HDSD Coumadin (warfarin), FDA — Hướng dẫn cho người bệnh (chế độ ăn, vitamin K)". Nếu tài khoản test đang có kế hoạch Aspirin/Ibuprofen/Fluconazol: `conflicts` có cặp `vka-*` mức HIGH kèm `source`. Request đầu có thể ~30 s (Render ngủ).
- [ ] **Step 3 (tuỳ chọn, 1–2 lượt Gemini — hỏi Khoa):** `/ai/chat` "Mình ăn rau muống được không?" khi tài khoản có kế hoạch Warfarin → câu trả lời kết thúc bằng dòng ⚠ vitamin K, `risk` ≥ CAUTION, trace có `check_food Warfarin ↔ giau_vitamin_k`.

---

### Task 11: Jira (cloudId `57e279ea-fe88-440e-841b-5eb83944a48b`; chuyển trạng thái là việc của Khoa)

- [ ] **Step 1: Comment DFOI-45** (hỏi Thịnh):

> Thịnh ơi, DFOI-45 được chuyển từ In Review về In Progress ngày 05/10 mà chưa có ghi chú — còn thiếu gì để Done? Mình thấy 3 test S28 đỏ sau ff3e8bb: dòng "Đang nghe…"/lỗi micro bị mất khi đổi nút (bị từ chối quyền micro thì không báo gì). Đã sửa ở PR <link PR S28>, dev xanh 304/304.

- [ ] **Step 2: Comment DFOI-60 và DFOI-42:** 044 thêm 39 cặp tuyển chọn (28 thuốc–thuốc, 11 thuốc–thực phẩm) từ tờ HDSD FDA, **chưa dược sĩ duyệt** (cảnh báo nói rõ); trước đó chỉ chuyên luận bắt 8/25 cặp; BE PR + app PR; duyệt bằng câu SQL đầu file 044.

- [ ] **Step 3: Tạo ticket QA cho Thịnh** — `createJiraIssue`, project `DFOI`, `Task`, priority High, assignee `712020:bb1963a6-a9f1-4c2b-8271-b95c06c7643f`, `assignToSprint: 140`, labels `["qa", "ai"]`, summary `QA: cặp tương tác tuyển chọn (044), lưu ý thực phẩm, push lời mời gia đình, mic S28`, description:

```markdown
Kiểm trên máy Android thật sau khi **BE PR <link> merge (Render deploy)** và build app từ `feat/sprint3-finish` (đã gồm #45) gộp với `fix/s28-mic-hint`. Migration 044 **đã chạy**. Không có eval Gemini thật cho phần này — chỉ unit test, nên phần chat cần thử tay.

Tài khoản: tài khoản test có dị ứng Penicillin (hỏi Khoa); thêm 2 tài khoản cho phần push.

## A. S28 micro (DFOI-45)
- [ ] Từ chối quyền micro rồi bấm mic → dòng đỏ "Không dùng được micro…", không kẹt ở trạng thái nghe.
- [ ] Cho phép micro, bấm mic → dòng xanh "Đang nghe… nói xong bấm sóng âm để dừng."; bấm sóng âm → dòng biến mất.

## B. Cặp tương tác tuyển chọn (S19 → S23, DFOI-60/42)
- [ ] Có lịch Warfarin; thêm Fluconazol → S23 "Mức độ cao", dòng "Warfarin + Fluconazol: …", "Nguồn: Tờ HDSD Coumadin…", có câu "chưa được dược sĩ DrFamilyOi duyệt". "Huỷ" → không lưu.
- [ ] Có lịch Digoxin; thêm Amiodaron → S23 mức cao (trước đây không bắt được: chuyên luận Digoxin trống phần tương tác).
- [ ] Có lịch Warfarin + Aspirin → S24: ô Warfarin × Aspirin tô đỏ, chi tiết có "Nguồn:" (không phải "Chuyên luận ghi:").
- [ ] Thêm Clopidogrel khi đang dùng Omeprazol → "Mức độ cao", gợi ý hỏi bác sĩ đổi sang pantoprazol.

## C. Lưu ý thực phẩm (S19 / S23)
- [ ] Xoá hết lịch; thêm Warfarin → lưu xong mở "Lưu ý khi dùng thuốc": "Đã lưu lịch nhắc Warfarin.", mục THỰC PHẨM CẦN LƯU Ý có vitamin K và rượu bia, có "Nguồn:". "Xong" → S18, lịch Warfarin đã có.
- [ ] Thêm Vitamin C → lưu thẳng về S18, không có màn lưu ý.
- [ ] Có lịch Aspirin; thêm Warfarin → S23 liệt kê cặp Warfarin + Aspirin **và** mục THỰC PHẨM CẦN LƯU Ý (vitamin K, rượu bia); "Vẫn lưu" → về S18, **không** mở lại màn lưu ý.
- [ ] Sửa lịch Warfarin (đổi giờ uống) → lưu thẳng về S18, không mở lại màn lưu ý.
- [ ] Ở màn lưu ý, bấm nút back của máy → không quay lại form S19 vừa lưu.

## D. Chat (S28)
- [ ] Có lịch Warfarin, hỏi "Mình ăn rau muống được không?" → cuối câu trả lời có "⚠ Đang dùng Warfarin: …vitamin K…", nhãn ít nhất CẦN THẬN TRỌNG, chip "Gặp dược sĩ".
- [ ] Có lịch Metronidazol, hỏi "Uống rượu được không?" → dòng ⚠ rượu, NGUY CƠ CAO.
- [ ] Không có lịch nào, hỏi "Rau muống có gì?" → không có dòng ⚠.

## E. Push lời mời gia đình
- [ ] A mời B bằng email (B đăng nhập trên máy 2, app chạy nền) → B nhận "Lời mời vào nhóm gia đình — <tên A> mời bạn…", **tiếng thông báo thường**, không phải chuông báo thức.
- [ ] B bấm thông báo → mở tab Gia đình, thấy "Lời mời đang chờ".
- [ ] B đang mở app (màn khác) → banner hiện; bấm → S11, **không** mở màn báo thức S25.
- [ ] A bấm mời lại B trong 10 phút → không có push thứ hai; lời mời vẫn một.
- [ ] App B đã tắt hẳn → bấm thông báo mở app bình thường (S14); vào Gia đình thấy lời mời (cố ý, không nhảy S11).
- [ ] Mời một email chưa cài app / chưa đăng nhập máy nào → A vẫn thấy "Đã gửi lời mời…", không lỗi.
- [ ] B đã đăng xuất (đang ở màn đăng nhập), bấm thông báo lời mời → app ở yên màn đăng nhập.

## Biết trước (không tính là bug)
- Đang dùng spironolacton, thêm Oresol (hay dịch truyền có Kali clorid) → báo mức cao: khớp theo thành phần biệt dược, cố ý thà báo dư.
- Bấm thông báo lời mời khi đã đăng xuất, đang ở màn đăng nhập/đăng ký hay đang mở một hộp thoại: không mở gì (cố ý). Máy đã đăng xuất vẫn nhận push của tài khoản cũ vì fcm_token không bị xoá khi đăng xuất (có từ trước, push nhắc thuốc cũng vậy).
- 39 cặp chưa được dược sĩ duyệt — câu "chưa được duyệt" là cố ý.
- "Không thấy tương tác" vẫn không có nghĩa là an toàn; chỉ cặp có trong dữ liệu mới bắt được.
- `find_drugs` hiểu "Sắt fumarat" thành Formoterol fumarat (lỗi tra cứu cũ, ticket riêng nếu cần).
```

---

### Task 12: Nhớ (memory)

- [ ] Cập nhật `sprint3-status.md` (PR mới, 044 đã chạy, ticket QA mới, DFOI-227 của Huy), `migration-numbering.md` (044 = drug_interactions), `interaction-data-coverage.md` (044 bù dữ liệu, chưa duyệt), MEMORY.md.

---

## Review độc lập (07/10, sau khi lập plan) — đã sửa

Ba reviewer (BE, app, đối chiếu spec). Không có lỗi Critical. Đã sửa trong commit `fix: theo review …` trên BE `feat/sprint3-finish` và app `feat/sprint3-finish`:
- **BE (Important):** người gọi tự chèn được hàng `family_invites` (policy FOR ALL của 022) rồi gọi notify cho từng hàng → spam push một người. Giờ giới hạn theo (người gọi, người nhận), bỏ lời mời hết hạn, id phải là uuid chuẩn, compute nguyên tử. Gốc được bịt bằng **migration 045** (client chỉ tạo mã chung + thu hồi).
- **044 (Important):** chạy lại sau khi sửa nội dung một dòng đã duyệt từng giữ dấu "đã duyệt" → giờ mất dấu; dòng bỏ khỏi file bị xoá. Nội dung: `clopidogrel-ppi` lên HIGH (Plavix: tránh dùng chung), bỏ Doxycyclin khỏi `khang-sinh-sua` (nhãn doxycyclin không nói sữa), lời khuyên bưởi theo từng statin, thêm Hydroclorothiazid (lithi), Citalopram/Escitalopram (SSRI), dòng mới `statin-fibrat-ciclosporin` → 39 dòng. Tên mới đã đối chiếu find_drugs thật (Vardenafil không có trong dữ liệu → bỏ).
- **App (Important):** bấm thông báo lời mời khi đã đăng xuất mở S11 đè màn đăng nhập → `canOpenUserScreen()` (mode_switch). S19: màn lưu ý chỉ khi thêm mới, thay S19 (back không về form đã lưu).
- Nhỏ: cặp tuyển chọn không lặp khi hai bên trùng tên; bảng 044 đọc rỗng/lỗi thử lại sau 5 phút thay vì mỗi request.
- Để nguyên (ghi nhận): lỗi tra find_drugs khi gợi ý thực phẩm ở chat → 502 như mọi lần đọc lỗi khác (không im lặng bỏ cảnh báo); dòng chuyên luận đôi khi vẫn hiện cạnh cặp tuyển chọn khi một vế khớp theo tên biệt dược (hiếm).

## Self-review

- Spec coverage: S28 (Task 1), cặp tuyển chọn (2, 3, 4), thực phẩm S19/S23 + chat (3, 4), push (5, 6), QA ticket + DFOI-45 (11), DFOI-227 đã tạo. Không còn mục nào của buổi hỏi đáp thiếu task.
- Placeholder: chỉ `<link PR …>` và `<ngày>` — điền lúc chạy, không đoán được trước.
- Tên/kiểu khớp giữa BE và app: `foods`, `source`, `FAMILY_INVITE`, `family_invites`, `/family/invites/{id}/notify`, `notesAfterSave`/`SavedWithNotes` — kiểm bằng test hai phía.
