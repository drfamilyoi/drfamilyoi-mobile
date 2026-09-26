# Sprint 2 · Đóng 5 task In Review — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Đưa DFOI-24, DFOI-25, DFOI-194, DFOI-208, DFOI-209 (DFOI Sprint 2, hết hạn 05/10/2026) từ In Review sang Done, bằng cách đóng đúng những AC còn hở trong code hiện tại, không làm lại phần đã chạy.

**Architecture:** App gọi thẳng Supabase, RLS là ranh giới (CLAUDE.md). Việc của Admin (duyệt hồ sơ, duyệt đổi tài khoản nhận tiền, xác minh chứng chỉ) đi qua hàm SQL chỉ `service_role` gọi được. Trong lúc dev, người gọi là SQL editor (chạy bằng `postgres`); về sau là web Admin qua Spring Boot. Cùng khuôn với `review_pharmacist_application()` của 007, và **giữ nguyên chữ ký của nó** vì `PharmacistService.java` của Spring Boot (`drfamilyoi/drfamilyoi-backend`, nhánh `dev`) gọi đúng `p_application, p_admin, p_approve, p_notes`.

**Tech Stack:** Flutter 3 / Dart, `supabase_flutter`, Postgres (Supabase SQL editor).

---

## 0 · Quyết định đã chốt (25/09/2026)

| # | Câu hỏi | Chốt | Ảnh hưởng |
|---|---|---|---|
| D1 | DoD của DFOI-24 ghi "Spring Boot verifies JWT via JWKS". | **Dự án có Spring Boot** (`drfamilyoi/drfamilyoi-backend`, Java, nhánh `dev` — Thịnh port từ BE Node ngày 13/09). Hiện mới xong phần auth, chưa nối endpoint dược sĩ nào. DoD giữ nguyên; DFOI-169 và DFOI-197 giữ nguyên, là việc nối Spring Boot sau. | Task 12 |
| D2 | DFOI-24 AC1 ghi đăng nhập bằng số điện thoại. | **Giữ email bây giờ.** Sau này thêm đăng nhập SĐT, xác thực qua Zalo ZNS — story riêng. | Task 12 |
| D3 | Chưa có màn Admin. | **Dựng các hàm SQL để chỉnh tay trong lúc dev** (gọi từ SQL editor), ghi cách dùng vào CLAUDE.md cho cả nhóm. Web Admin làm sau. **Không** thêm endpoint BE. | Task 6, 9 |
| D4 | DFOI-208 AC4 báo từ chối. | **Code màn hiện đề nghị bị từ chối trên p32, ghi chú lại.** Không push. | Task 8 |
| — | Tự duyệt hồ sơ dược sĩ (trigger của 013). | **Giữ nguyên trong lúc dev.** Không chạy 014. | Task 9 |

---

## 1 · Tình trạng thật của từng AC (rà 25/09/2026, sau `3f6015a`)

| Task | AC | Tình trạng | Việc còn lại |
|---|---|---|---|
| DFOI-24 | AC1 đăng nhập | Chạy — S02 là cổng chung, `goHome()` đưa dược sĩ đã duyệt vào p11 | D2 |
| | AC2 Pending | Code đúng (`PharmStage.pending` → p05). Trigger tự duyệt của 013 duyệt mọi hồ sơ ngay khi nộp, nên muốn thấy p05 thì đặt tay một hồ sơ về PENDING trong SQL editor | Task 11 |
| | AC3 Suspended | p49 chạy, nhưng dòng lý do là chữ cứng `Từ 20.08.2026 · do khiếu nại #R-118` | Task 2 |
| | AC4 FCM | **Đã chạy** — `registerPushToken()` gọi sau mọi lần đăng nhập ở `auth_service.dart`. `lib/pharmacist/data/notifications.dart` + `Auth.registerFcmToken` là code chết, không ai gọi | Task 1 |
| DFOI-25 | AC1 hiển thị | Xong (p07, p08, p09) | — |
| | AC2 sửa & lưu | Chỉ sửa được bio / chuyên môn / ngôn ngữ. **Nơi làm việc, số năm kinh nghiệm không sửa được** | Task 3 |
| | AC3 ảnh đại diện | **Giả** — chọn ảnh xong chỉ hiện toast "cần Admin duyệt", không tải lên; `Avatar` chỉ vẽ chữ tắt, không bao giờ đọc `avatar_url` | Task 4 |
| DFOI-194 | AC1 liệt kê theo loại | Có đủ thông tin, nhưng sắp theo ngày tạo, không theo loại | Task 5 |
| | AC2 tải lên | Chạy, nhưng **luôn ghi `kind = CME`** và không có hạn hiệu lực → cảnh báo "sắp hết hạn" không bao giờ bật cho chứng chỉ mới | Task 5 |
| | AC3 chưa xác minh | Xong — pill "Chờ duyệt" | — |
| | AC4 định dạng / 5 MB | Xong — chặn trước khi ghi | — |
| | AC5 Admin xác minh | **Không có đường nào** — `pharmacist_credentials` không có policy update cho Admin, không có hàm | Task 6, 7 |
| DFOI-208 | AC1 tạo đề nghị | Xong — `payout_accounts` PENDING, bản VERIFIED giữ nguyên | — |
| | AC2 BR-14 | Xong — `payoutNameMatchesCertificate` chặn trước khi tải QR | — |
| | AC3 Admin duyệt | Có policy `payout_admin_update` nhưng không có hàm/endpoint nào | Task 6, 7 |
| | AC4 từ chối + lý do | **Không có cột lý do**; p32 không hiện đề nghị bị từ chối | Task 6, 8 |
| | AC5 kỳ trả tiền dùng bản đã xác minh | Chưa có job trả tiền hàng tháng nào (màn thu nhập là prototype). Quy ước "bản dùng = VERIFIED mới nhất" đã có index `payout_verified_by_user` | Ghi vào Jira, Task 12 |
| DFOI-209 | Gộp app | Xong, đã là nhánh chính | Task 10, 11; DFOI-214 là QA của Thịnh |

Phát hiện thêm khi rà, nằm trong đường đi của plan:

- **`POST /pharmacist/apply` và `POST /pharmacist/applications/:id/review` hỏng từ khi chạy 013, ở cả BE Node lẫn Spring Boot.** 013 drop bảng cũ và hàm `review_pharmacist_application()`; `apply` ghi các cột không còn tồn tại (`specialty`, `license_path`, `bank_account_number`…). App không gọi `apply` (nộp hồ sơ ghi thẳng dưới RLS). Task 6 dựng lại hàm review với đúng chữ ký cũ, nên endpoint review sống lại. `apply` là việc của Spring Boot (Thịnh) — Task 12 báo, plan này không sửa.
- Memory follow-up #4 (hai cơ chế Google) đã hết: `signInWithOAuth` không còn trong `lib/` sau khi bỏ p01/p02.

## 2 · File sẽ đụng

| File | Việc |
|---|---|
| `lib/pharmacist/data/notifications.dart` | Xoá (Task 1) |
| `lib/pharmacist/data/session.dart` | Xoá `Auth.registerFcmToken` (Task 1) |
| `lib/pharmacist/screens/bookings.dart` | `P49Suspended` đọc lý do thật (Task 2) |
| `lib/pharmacist/data/pharmacist_repo.dart` | `saveProfile` thêm nơi làm việc/số năm (3); `PickedDoc.avatarProblem` (4); `Credential.byKind`, `addCredential` nhận hạn (5); `payoutAccounts` trả thêm bản bị từ chối, `PayoutAccount.rejectionReason` (8) |
| `lib/pharmacist/screens/profile.dart` | P08 thêm 2 ô + ảnh thật (3, 4); P07 hiện ảnh (4); P09 chọn loại + hạn (5) |
| `lib/pharmacist/design.dart` | `Avatar` nhận `url` (4) |
| `lib/features/profile/profile_service.dart` | `uploadAvatarBytes()`; `uploadAvatar()` gọi qua nó (4) |
| `lib/pharmacist/screens/records_settings.dart` | P32 hiện đề nghị bị từ chối (8) |
| `migrations/017_admin_reviews.sql` | Tạo mới (6) |
| `lib/prototype/screens/screens_profile.dart`, `pubspec.yaml` | Dọn code chết (10) |
| `CLAUDE.md` | Bảng migration + mục "Việc của Admin trong lúc dev" (9) |
| `test/rules_test.dart`, `test/pharmacist_screens_test.dart` (mới) | Test (2–5, 8) |

Lệnh kiểm tra dùng xuyên suốt (chạy ở `D:\Claudecode-android\drfamilyoi-merge-pharmacist`):

```bash
flutter analyze 2>&1 | grep -E '^\s*(error|warning)' | grep -v medication_plans_model   # kỳ vọng: không in gì
flutter test                                                                           # kỳ vọng: All tests passed!
```

6 warning `invalid_null_aware_operator` ở `lib/data/models/medication_plans_model.dart` có sẵn từ trước, không thuộc plan này.

---

### Task 1: DFOI-24 AC4 · Xoá đường FCM chết phía dược sĩ

AC4 đã chạy qua `registerPushToken()` của app người dùng (S02 là cổng chung). Bản của dược sĩ không ai gọi — để lại chỉ làm người sau tưởng có hai đường.

**Files:**
- Delete: `lib/pharmacist/data/notifications.dart`
- Modify: `lib/pharmacist/data/session.dart` (khối `registerFcmToken`)

- [ ] **Step 1: Xác nhận không ai dùng**

Run: `grep -rn "Notifications\.\|registerFcmToken\|data/notifications.dart" lib test`
Expected: chỉ ra dòng trong chính `notifications.dart` và định nghĩa trong `session.dart`.

- [ ] **Step 2: Xoá**

```bash
git rm lib/pharmacist/data/notifications.dart
```

Trong `lib/pharmacist/data/session.dart`, xoá nguyên khối:

```dart
  /// AC4 · Đăng ký FCM token sau khi đăng nhập, để nhận yêu cầu tư vấn và nhắc
  /// thanh toán.
  static Future<void> registerFcmToken(String token) async {
    if (!Backend.ready || Backend.uid == null || token.isEmpty) return;
    await guard(() => Backend.db
        .from('users')
        .update({'fcm_token': token}).eq('id', Backend.uid!));
  }

```

- [ ] **Step 3: Analyze + test** — hai lệnh ở mục 2, kỳ vọng như ghi.

- [ ] **Step 4: Commit**

```bash
git add -A lib/pharmacist/data
git commit -m "chore(pharmacist): bỏ đường FCM chết, S02 đã đăng ký token cho cả hai chế độ (DFOI-24 AC4)"
```

---

### Task 2: DFOI-24 AC3 · p49 hiện lý do tạm ngưng thật

**Files:**
- Modify: `lib/pharmacist/screens/bookings.dart` (`P49Suspended`)
- Create: `test/pharmacist_screens_test.dart`

- [ ] **Step 1: Viết test hỏng**

`test/pharmacist_screens_test.dart`:

```dart
// ponytail: một file cho các màn dược sĩ có logic hiển thị riêng — dựng màn
// trong khung 390×844 như pharmacist_routes_test, rồi hỏi đúng một điều.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/session.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/bookings.dart';

Future<void> _pump(WidgetTester tester, Widget screen) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: screen));
  await tester.pump();
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  tearDown(() => currentSession.value = PharmSession.sample);

  group('DFOI-24 AC3 · p49', () {
    testWidgets('hiện lý do Admin ghi khi tạm ngưng', (tester) async {
      currentSession.value = const PharmSession(
          stage: PharmStage.suspended, reason: 'Khiếu nại #R-7 đang xử lý');
      await _pump(tester, const P49Suspended());
      expect(find.text('Khiếu nại #R-7 đang xử lý'), findsOneWidget);
      expect(find.textContaining('#R-118'), findsNothing);
    });

    testWidgets('không có lý do thì nói rõ là chưa có', (tester) async {
      currentSession.value =
          const PharmSession(stage: PharmStage.suspended);
      await _pump(tester, const P49Suspended());
      expect(find.text('Admin chưa ghi lý do'), findsOneWidget);
    });
  });
}
```

- [ ] **Step 2: Chạy, kỳ vọng hỏng**

Run: `flutter test test/pharmacist_screens_test.dart`
Expected: FAIL — `find.text('Khiếu nại #R-7 đang xử lý')` tìm thấy 0 widget.

- [ ] **Step 3: Sửa**

Trong `P49Suspended.build` (`lib/pharmacist/screens/bookings.dart`), thay:

```dart
                Text('Từ 20.08.2026 · do khiếu nại #R-118 đang xử lý',
                    style: serif(12, color: T.onInk70)),
```

bằng:

```dart
                Text(currentSession.value.reason ?? 'Admin chưa ghi lý do',
                    style: serif(12, color: T.onInk70)),
```

Nếu file chưa import `session.dart`, thêm `import '../data/session.dart';` cạnh các import `../data/` khác.

- [ ] **Step 4: Chạy lại** — `flutter test test/pharmacist_screens_test.dart`, kỳ vọng PASS. Rồi hai lệnh ở mục 2.

- [ ] **Step 5: Commit**

```bash
git add lib/pharmacist/screens/bookings.dart test/pharmacist_screens_test.dart
git commit -m "fix(pharmacist): p49 hiện lý do tạm ngưng thật thay cho chữ cứng (DFOI-24 AC3)"
```

---

### Task 3: DFOI-25 AC2 · Sửa nơi làm việc và số năm kinh nghiệm

AC1 hiển thị bốn thứ (chuyên môn, số năm, nơi làm việc, chứng chỉ); AC2 đòi sửa được chúng. Chứng chỉ sửa ở p09 (DFOI-194), chuyên môn đã sửa được. Còn hai ô.

Ghi chú lời AC2: AC ghi "persisted to the `users` table", nhưng bốn trường này nằm ở `pharmacist_profiles` (tách hồ sơ nghề nghiệp khỏi hồ sơ cá nhân, đúng SRS 3.3.1 — xem comment 17/09 trên DFOI-25). Task 12 sửa lời AC.

**Files:**
- Modify: `lib/pharmacist/data/pharmacist_repo.dart` (`saveProfile`)
- Modify: `lib/pharmacist/screens/profile.dart` (`P08PublicProfile`)
- Test: `test/rules_test.dart`

- [ ] **Step 1: Viết test hỏng**

Thêm vào cuối `main()` trong `test/rules_test.dart`:

```dart
  group('DFOI-25 AC2 · số năm kinh nghiệm', () {
    test('chặn số âm và số vô lý trước khi ghi', () async {
      for (final bad in [-1, 81]) {
        await expectLater(PharmacistRepo.saveProfile(yearsExperience: bad),
            throwsA(isA<PharmError>()), reason: '$bad');
      }
    });

    test('0 và 80 hợp lệ', () async {
      await PharmacistRepo.saveProfile(yearsExperience: 0);
      await PharmacistRepo.saveProfile(yearsExperience: 80);
    });
  });
```

- [ ] **Step 2: Chạy, kỳ vọng hỏng**

Run: `flutter test test/rules_test.dart`
Expected: FAIL — lỗi biên dịch `No named parameter with the name 'yearsExperience'`.

- [ ] **Step 3: Sửa `saveProfile`**

Thay toàn bộ `saveProfile` trong `lib/pharmacist/data/pharmacist_repo.dart`:

```dart
  static Future<void> saveProfile(
      {String? bio,
      List<String>? specialties,
      List<String>? languages,
      String? workplace,
      int? yearsExperience}) async {
    // Cùng biên với BE (/pharmacist/apply cũ): 0–80 năm.
    if (yearsExperience != null && (yearsExperience < 0 || yearsExperience > 80)) {
      throw const PharmError('Số năm kinh nghiệm phải từ 0 đến 80.');
    }
    if (!Backend.ready || Backend.uid == null) return;
    await guard(() => Backend.db.from('pharmacist_profiles').update({
          if (bio != null) 'bio': bio.trim(),
          'specialties': ?specialties,
          'languages': ?languages,
          if (workplace != null) 'workplace': workplace.trim(),
          'years_experience': ?yearsExperience,
        }).eq('user_id', Backend.uid!));
  }
```

- [ ] **Step 4: Chạy lại** — `flutter test test/rules_test.dart`, kỳ vọng PASS.

- [ ] **Step 5: Thêm hai ô vào P08**

Trong `_P08PublicProfileState` (`lib/pharmacist/screens/profile.dart`):

Khai báo cạnh `_bio`, `_languages`:

```dart
  final _workplace = TextEditingController();
  final _years = TextEditingController();
```

Trong `dispose()`, thêm:

```dart
    _workplace.dispose();
    _years.dispose();
```

Trong `_load()`, trong `setState` sau `_languages.text = ...`:

```dart
        _workplace.text = p.workplace;
        _years.text = p.yearsExperience == 0 ? '' : '${p.yearsExperience}';
```

Trong `_save()`, thay lời gọi `PharmacistRepo.saveProfile(` bằng:

```dart
      final years = _years.text.trim();
      await PharmacistRepo.saveProfile(
        bio: _bio.text,
        specialties: _specialties,
        languages: _languages.text
            .split(RegExp(r'[·,]'))
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .toList(),
        workplace: _workplace.text,
        yearsExperience: years.isEmpty ? null : int.tryParse(years) ?? -1,
      );
```

(`?? -1` cố ý: chữ không phải số rơi vào nhánh báo lỗi của `saveProfile` thay vì bị lặng lẽ bỏ qua.)

Trong `build`, ngay sau `Field.input('Giới thiệu ngắn', ...)`, thêm:

```dart
          Field.input('Nơi làm việc',
              controller: _workplace, hint: 'Nhà thuốc · quận'),
          Field.input('Số năm kinh nghiệm',
              controller: _years,
              hint: '0',
              keyboardType: TextInputType.number),
```

- [ ] **Step 6: Analyze + test** — hai lệnh ở mục 2. `pharmacist_routes_test` bắt tràn layout ở p08.

- [ ] **Step 7: Commit**

```bash
git add lib/pharmacist/data/pharmacist_repo.dart lib/pharmacist/screens/profile.dart test/rules_test.dart
git commit -m "feat(pharmacist): p08 sửa được nơi làm việc và số năm kinh nghiệm (DFOI-25 AC2)"
```

---

### Task 4: DFOI-25 AC3 · Ảnh đại diện thật

Dùng lại `uploadAvatar()` của app người dùng (CLAUDE.md: "Tiền lệ đã có") để một ảnh hiện ở cả hai nửa app. Picker của dược sĩ trả bytes, không trả đường dẫn, nên tách phần ghi ra `uploadAvatarBytes()`.

Bỏ luôn câu "Ảnh mới cần Admin duyệt": AC3 đòi ảnh cập nhật ngay, và `users.avatar_url` là cột client được ghi (migration 004).

**Files:**
- Modify: `lib/features/profile/profile_service.dart`
- Modify: `lib/pharmacist/data/pharmacist_repo.dart` (`PickedDoc`)
- Modify: `lib/pharmacist/design.dart` (`Avatar`)
- Modify: `lib/pharmacist/screens/profile.dart` (P07, P08)
- Test: `test/rules_test.dart`

- [ ] **Step 1: Viết test hỏng**

Thêm vào `test/rules_test.dart`:

```dart
  group('DFOI-25 AC3 · ảnh đại diện', () {
    test('nhận ảnh jpg/png/webp dưới 5 MB', () {
      for (final name in ['a.jpg', 'a.jpeg', 'a.png', 'a.webp', 'khong-duoi']) {
        expect(PickedDoc(name, Uint8List(1024)).avatarProblem, isNull,
            reason: name);
      }
    });

    test('chặn PDF — bucket avatars công khai, không phải chỗ để giấy tờ', () {
      expect(PickedDoc('a.pdf', Uint8List(1024)).avatarProblem, isNotNull);
    });

    test('chặn ảnh quá 5 MB', () {
      expect(PickedDoc('a.jpg', Uint8List(5 * 1024 * 1024 + 1)).avatarProblem,
          isNotNull);
    });
  });
```

- [ ] **Step 2: Chạy, kỳ vọng hỏng**

Run: `flutter test test/rules_test.dart`
Expected: FAIL — `The getter 'avatarProblem' isn't defined for the type 'PickedDoc'`.

- [ ] **Step 3: Thêm `avatarProblem` vào `PickedDoc`**

Trong `class PickedDoc` (`lib/pharmacist/data/pharmacist_repo.dart`), sau getter `unsupported`:

```dart
  /// Lý do không dùng được làm ảnh đại diện, hoặc `null` nếu dùng được.
  String? get avatarProblem {
    if (tooLarge) return 'Ảnh vượt quá 5 MB.';
    if (unsupported || extension == 'pdf') {
      return 'Ảnh đại diện chỉ nhận JPG, PNG hoặc WEBP.';
    }
    return null;
  }
```

- [ ] **Step 4: Chạy lại** — `flutter test test/rules_test.dart`, kỳ vọng PASS.

- [ ] **Step 5: Tách `uploadAvatarBytes` trong `profile_service.dart`**

Thay toàn bộ hàm `uploadAvatar` trong `lib/features/profile/profile_service.dart` bằng:

```dart
/// S08. The bucket keys every object by owner uuid in the first path segment —
/// anything else is rejected by the "avatars write own folder" policy in 004.
/// Requires the `avatars` bucket to be marked Public in the dashboard; the
/// stored URL is a plain public one, and a private bucket would need signed
/// URLs that expire out from under the column.
Future<String> uploadAvatar(String filePath) async => uploadAvatarBytes(
      await File(filePath).readAsBytes(),
      ext: filePath.split('.').last.toLowerCase(),
    );

/// Same as [uploadAvatar] for callers that hold bytes, not a path — the
/// pharmacist half's picker (p08) returns bytes.
Future<String> uploadAvatarBytes(Uint8List bytes, {required String ext}) async {
  final key = '$_uid/avatar.$ext';
  final store = _db.storage.from('avatars');
  await store.uploadBinary(
    key,
    bytes,
    fileOptions: FileOptions(
      upsert: true,
      contentType: switch (ext) {
        'png' => 'image/png',
        'webp' => 'image/webp',
        _ => 'image/jpeg',
      },
    ),
  );
  // Same key on every upload, so the URL never changes and both the CDN and
  // Flutter's image cache would keep serving the old photo without this.
  final url =
      '${store.getPublicUrl(key)}'
      '?v=${DateTime.now().millisecondsSinceEpoch}';
  await _db
      .from('users')
      .update({
        'avatar_url': url,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      })
      .eq('id', _uid);
  return url;
}
```

Thêm `import 'dart:typed_data';` vào đầu file nếu chưa có.

Lưu ý: key cũ là `avatar.<ext>` theo đuôi file, nên đổi từ `.jpg` sang `.png` để lại file cũ trong bucket. Đó là hành vi có sẵn, không đổi ở đây.

- [ ] **Step 6: `Avatar` nhận `url`**

Thay `class Avatar` trong `lib/pharmacist/design.dart`:

```dart
class Avatar extends StatelessWidget {
  final String initials;
  final double size;
  final Color fill;
  final Color? border;
  final Color text;

  /// `users.avatar_url`. Không có, hoặc tải hỏng, thì vẽ chữ tắt.
  final String? url;
  const Avatar(this.initials,
      {super.key,
      this.size = 40,
      this.fill = T.tint2,
      this.border = T.primary,
      this.text = T.deep,
      this.url});

  @override
  Widget build(BuildContext context) {
    final letters = Text(initials,
        style: serif(size * 0.32, weight: FontWeight.w600, color: text));
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: fill,
        shape: BoxShape.circle,
        border: border == null ? null : Border.all(color: border!),
      ),
      child: url == null
          ? letters
          : Image.network(url!,
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => letters),
    );
  }
}
```

- [ ] **Step 7: P07 và P08 dùng ảnh thật**

Trong `lib/pharmacist/screens/profile.dart`:

P07 — thay `Avatar(currentSession.value.initials, size: 74)` bằng:

```dart
Avatar(currentSession.value.initials,
    size: 74, url: currentSession.value.avatarUrl)
```

P08 — thêm import ở đầu file:

```dart
import '../../features/profile/profile_service.dart' show uploadAvatarBytes;
```

Thêm vào `_P08PublicProfileState`:

```dart
  Future<void> _changeAvatar() async {
    final doc = await askForDoc(context, title: 'Ảnh đại diện');
    if (doc == null || !mounted) return;
    final problem = doc.avatarProblem;
    if (problem != null) {
      notify(context, problem, bad: true);
      return;
    }
    setState(() => _busy = true);
    try {
      if (Backend.ready) {
        await guard(() => uploadAvatarBytes(doc.bytes, ext: doc.extension));
        // currentSession giữ avatarUrl — đọc lại để p07 và mọi Avatar khác đổi theo.
        await Auth.resolve();
      }
      if (mounted) notify(context, 'Đã đổi ảnh đại diện.');
    } on PharmError catch (e) {
      if (mounted) notify(context, e.message, bad: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
```

Thay nguyên `onTap: () async { ... 'Ảnh mới cần Admin duyệt...' ... }` của `GestureDetector` quanh avatar bằng `onTap: _busy ? null : _changeAvatar,`, và thay `Avatar(currentSession.value.initials, size: 84)` bằng:

```dart
Avatar(currentSession.value.initials,
    size: 84, url: currentSession.value.avatarUrl)
```

Nếu `profile.dart` chưa import `../data/backend.dart`, thêm vào (cho `Backend`, `guard`, `PharmError`).

- [ ] **Step 8: Analyze + test** — hai lệnh ở mục 2.

- [ ] **Step 9: Commit**

```bash
git add lib/features/profile/profile_service.dart lib/pharmacist test/rules_test.dart
git commit -m "feat(pharmacist): p08 tải ảnh đại diện thật, dùng chung bucket avatars với app người dùng (DFOI-25 AC3)"
```

---

### Task 5: DFOI-194 AC1/AC2 · Chọn loại chứng chỉ, ghi hạn, sắp theo loại

Hiện mọi lần tải đều thành "CME" không có hạn. Dược sĩ chọn loại (CME, CCHN gia hạn, Khác) và hạn hiệu lực; CCCD không có ở đây vì nó chỉ nộp một lần lúc đăng ký.

Bỏ qua ô số hiệu và nơi cấp: Admin đọc được từ ảnh khi xác minh. Thêm khi Admin cần tra cứu theo số.

**Files:**
- Modify: `lib/pharmacist/data/pharmacist_repo.dart` (`Credential`, `credentials()`)
- Modify: `lib/pharmacist/screens/profile.dart` (`_P09CredentialsState._upload`)
- Test: `test/rules_test.dart`

- [ ] **Step 1: Viết test hỏng**

Thêm vào `test/rules_test.dart`:

```dart
  group('DFOI-194 AC1 · liệt kê theo loại', () {
    Credential c(String id, String kind) =>
        Credential(id: id, kind: kind, title: kind);

    test('CCHN → CME → CCCD → OTHER, giữ thứ tự tải lên trong cùng loại', () {
      final sorted = Credential.byKind([
        c('1', 'OTHER'),
        c('2', 'CME'),
        c('3', 'CCHN'),
        c('4', 'CME'),
        c('5', 'CCCD'),
      ]);
      expect(sorted.map((c) => c.id), ['3', '2', '4', '5', '1']);
    });
  });
```

- [ ] **Step 2: Chạy, kỳ vọng hỏng**

Run: `flutter test test/rules_test.dart`
Expected: FAIL — `Member not found: 'Credential.byKind'`.

- [ ] **Step 3: Thêm `byKind` và dùng nó**

Trong `class Credential`, sau `fromRow`:

```dart
  static const kindOrder = ['CCHN', 'CME', 'CCCD', 'OTHER'];

  /// AC1 · sắp theo loại. `List.sort` của Dart không ổn định, nên kéo theo
  /// vị trí gốc để giữ thứ tự tải lên trong cùng một loại.
  static List<Credential> byKind(List<Credential> items) {
    final indexed = items.indexed.toList()
      ..sort((a, b) {
        final k = kindOrder.indexOf(a.$2.kind).compareTo(kindOrder.indexOf(b.$2.kind));
        return k != 0 ? k : a.$1.compareTo(b.$1);
      });
    return [for (final (_, c) in indexed) c];
  }
```

Trong `PharmacistRepo.credentials()`, đổi hai dòng return:

```dart
    if (!Backend.ready || Backend.uid == null) return Credential.byKind(Credential.sample);
```

```dart
    return Credential.byKind(rows.map(Credential.fromRow).toList());
```

- [ ] **Step 4: Chạy lại** — `flutter test test/rules_test.dart`, kỳ vọng PASS.

- [ ] **Step 5: P09 hỏi loại + hạn trước khi chọn tệp**

Thay `_upload()` trong `_P09CredentialsState` (`lib/pharmacist/screens/profile.dart`):

```dart
  static const _kinds = {
    'CME': 'Chứng nhận đào tạo liên tục (CME)',
    'CCHN': 'Chứng chỉ hành nghề (gia hạn)',
    'OTHER': 'Giấy tờ khác',
  };

  Future<void> _upload() async {
    final kind = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: T.ground,
      shape: const RoundedRectangleBorder(),
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final e in _kinds.entries)
              ListTile(
                leading: Icon(_icon(e.key), color: T.primary),
                title: Text(e.value, style: serif(15)),
                onTap: () => Navigator.pop(sheet, e.key),
              ),
          ],
        ),
      ),
    );
    if (kind == null || !mounted) return;

    // CME và CCHN có hạn — thiếu hạn thì cảnh báo "sắp hết hiệu lực" không bao
    // giờ bật. Bỏ qua bộ chọn ngày (bấm Huỷ) thì lưu không hạn.
    DateTime? expiresOn;
    if (kind != 'OTHER') {
      final now = DateTime.now();
      expiresOn = await showDatePicker(
        context: context,
        helpText: 'Hiệu lực đến',
        initialDate: DateTime(now.year + 2, now.month, now.day),
        firstDate: now,
        lastDate: DateTime(now.year + 10),
      );
      if (!mounted) return;
    }

    final doc = await askForDoc(context, title: _kinds[kind]);
    if (doc == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await PharmacistRepo.addCredential(
          kind: kind, title: _kinds[kind]!, file: doc, expiresOn: expiresOn);
      if (!mounted) return;
      notify(context, 'Đã tải lên. Admin sẽ xác minh trước khi hiển thị.');
      setState(() => _credentials = PharmacistRepo.credentials());
    } on PharmError catch (e) {
      if (mounted) notify(context, e.message, bad: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
```

`_icon` đang là `static` trong cùng class nên gọi được từ `_upload`.

- [ ] **Step 6: Analyze + test** — hai lệnh ở mục 2.

- [ ] **Step 7: Commit**

```bash
git add lib/pharmacist test/rules_test.dart
git commit -m "feat(pharmacist): p09 chọn loại và hạn hiệu lực khi tải chứng chỉ, sắp theo loại (DFOI-194 AC1/AC2)"
```

---

### Task 6: Migration 017 · Đường duyệt của Admin

Ba hàm cùng khuôn với `review_pharmacist_application()` của 007: chỉ `service_role` (và `postgres`, tức SQL editor) gọi được, kiểm vai trò ADMIN của người duyệt **trong SQL**, cạnh quyền mà nó giữ. Hàm hồ sơ chỉ đổi `status` — trigger `grant_pharmacist_on_approval` của 013 lo cấp role, tạo hồ sơ, tài khoản nhận tiền, CCHN. Không nhân bản đường cấp quyền.

Chữ ký `review_pharmacist_application(p_application, p_admin, p_approve, p_notes)` giữ y nguyên 007 — Spring Boot gọi đúng bốn tên đó.

**Files:**
- Create: `migrations/017_admin_reviews.sql`

- [ ] **Step 1: Viết migration**

`migrations/017_admin_reviews.sql`:

```sql
-- 017 · Đường duyệt của Admin
--
-- Ba việc chỉ Admin được làm, mỗi việc một hàm, chỉ service_role gọi được.
-- Trong lúc dev: gọi thẳng từ SQL editor (chạy bằng postgres) — cách dùng ở
-- mục "Việc của Admin trong lúc dev" của CLAUDE.md. Về sau: web Admin qua
-- Spring Boot, sau khi đã xác thực JWT. Vai trò ADMIN của người duyệt được
-- kiểm ở đây, cạnh quyền mà hàm nắm giữ, chứ không ở tầng gọi.
--
--   review_pharmacist_application  · DFOI-14, dựng lại theo cột của 013.
--                                    Chữ ký giữ y nguyên 007: PharmacistService
--                                    của Spring Boot gọi đúng bốn tham số này.
--   review_payout_change           · DFOI-208 AC3/AC4
--   verify_credential              · DFOI-194 AC5
--
-- Trigger tự duyệt của 013 vẫn còn (dev), nên hồ sơ mới không bao giờ đứng
-- PENDING để review_pharmacist_application có việc làm. Có 017 rồi thì chạy
-- 014 lúc nào cũng được mà không khoá cửa vào chế độ dược sĩ.
--
-- Chạy trong Supabase SQL editor. Chạy lại được.

begin;

-- DFOI-208 AC4 · lý do từ chối để dược sĩ đọc trên p32.
alter table public.payout_accounts
  add column if not exists rejection_reason text;

-- ---------------------------------------------------------------------------
-- Hồ sơ dược sĩ. Chỉ đổi status; trigger grant_pharmacist_on_approval (013)
-- cấp role PHARMACIST và tạo hồ sơ, tài khoản nhận tiền, CCHN — một đường duy
-- nhất. reviewed_by phải được ghi TRƯỚC khi trigger chạy: trigger chép nó sang
-- payout_accounts.verified_by.

create or replace function public.review_pharmacist_application(
  p_application uuid,
  p_admin       uuid,
  p_approve     boolean,
  p_notes       text default null
)
returns text
language plpgsql
set search_path = ''
as $fn$
declare
  v_status text;
begin
  if (select role from public.users where id = p_admin) is distinct from 'ADMIN' then
    raise exception 'not an admin';
  end if;

  select status into v_status
    from public.pharmacist_applications where id = p_application
    for update;
  if not found then
    raise exception 'application not found';
  end if;
  if v_status <> 'PENDING' then
    raise exception 'already reviewed';
  end if;
  if not p_approve and coalesce(trim(p_notes), '') = '' then
    raise exception 'reason required';
  end if;

  update public.pharmacist_applications
     set status = case when p_approve then 'APPROVED' else 'REJECTED' end,
         rejection_reason = case when p_approve then null else trim(p_notes) end,
         reviewed_by = p_admin,
         reviewed_at = now()
   where id = p_application;

  return case when p_approve then 'APPROVED' else 'REJECTED' end;
end;
$fn$;

-- ---------------------------------------------------------------------------
-- Đề nghị đổi tài khoản nhận tiền (BR-38/BR-74). Bản VERIFIED cũ không bị
-- đụng: "bản đang dùng" là VERIFIED có verified_at mới nhất (index
-- payout_verified_by_user của 013), nên duyệt xong bản mới tự thay chỗ, còn
-- từ chối thì bản cũ vẫn là bản dùng.

create or replace function public.review_payout_change(
  p_payout  uuid,
  p_admin   uuid,
  p_approve boolean,
  p_reason  text default null
)
returns text
language plpgsql
set search_path = ''
as $fn$
declare
  v_status text;
begin
  if (select role from public.users where id = p_admin) is distinct from 'ADMIN' then
    raise exception 'not an admin';
  end if;

  select status into v_status
    from public.payout_accounts where id = p_payout
    for update;
  if not found then
    raise exception 'payout change not found';
  end if;
  if v_status <> 'PENDING' then
    raise exception 'already reviewed';
  end if;
  if not p_approve and coalesce(trim(p_reason), '') = '' then
    raise exception 'reason required';
  end if;

  update public.payout_accounts
     set status = case when p_approve then 'VERIFIED' else 'REJECTED' end,
         rejection_reason = case when p_approve then null else trim(p_reason) end,
         verified_by = case when p_approve then p_admin end,
         verified_at = case when p_approve then now() end
   where id = p_payout;

  return case when p_approve then 'VERIFIED' else 'REJECTED' end;
end;
$fn$;

-- ---------------------------------------------------------------------------
-- Chứng chỉ tải lên sau khi đã được duyệt (CME gia hạn…). Không có trạng thái
-- "từ chối": giấy tờ sai thì Admin báo qua khiếu nại, dược sĩ tải lại.

create or replace function public.verify_credential(
  p_credential uuid,
  p_admin      uuid
)
returns void
language plpgsql
set search_path = ''
as $fn$
begin
  if (select role from public.users where id = p_admin) is distinct from 'ADMIN' then
    raise exception 'not an admin';
  end if;

  update public.pharmacist_credentials
     set verified = true
   where id = p_credential and not verified;
  if not found then
    raise exception 'credential not found or already verified';
  end if;
end;
$fn$;

revoke execute on function public.review_pharmacist_application(uuid, uuid, boolean, text) from public, anon, authenticated;
grant  execute on function public.review_pharmacist_application(uuid, uuid, boolean, text) to service_role;
revoke execute on function public.review_payout_change(uuid, uuid, boolean, text) from public, anon, authenticated;
grant  execute on function public.review_payout_change(uuid, uuid, boolean, text) to service_role;
revoke execute on function public.verify_credential(uuid, uuid) from public, anon, authenticated;
grant  execute on function public.verify_credential(uuid, uuid) to service_role;

commit;

-- ---------------------------------------------------------------------------
-- Kiểm tra.
--
-- Ba hàm, mỗi hàm chỉ service_role (và chủ sở hữu postgres) được gọi:
--   select p.proname, r.rolname
--     from pg_proc p
--     join pg_namespace n on n.oid = p.pronamespace
--     cross join lateral aclexplode(p.proacl) a
--     join pg_roles r on r.oid = a.grantee
--    where n.nspname = 'public'
--      and p.proname in ('review_pharmacist_application',
--                        'review_payout_change', 'verify_credential')
--    order by 1, 2;
--   → mỗi hàm: postgres, service_role. Thấy anon hay authenticated là SAI.
--
-- Cột mới:
--   select column_name from information_schema.columns
--    where table_name = 'payout_accounts' and column_name = 'rejection_reason';
--   → 1 dòng
```

- [ ] **Step 2: Đọc lại đối chiếu 013**

Run: `grep -nE "rejection_reason|reviewed_by|reviewed_at|verified_by|verified_at|verified boolean" migrations/013_pharmacist_merge.sql`
Expected: `pharmacist_applications` có `rejection_reason`, `reviewed_by`, `reviewed_at`; `payout_accounts` có `verified_by`, `verified_at`; `pharmacist_credentials` có `verified`. Tên cột trong 017 phải khớp từng chữ.

- [ ] **Step 3: Commit (chưa chạy — Task 9 chạy)**

```bash
git add migrations/017_admin_reviews.sql
git commit -m "feat(db): 017 — hàm duyệt hồ sơ, đổi tài khoản nhận tiền, xác minh chứng chỉ cho Admin"
```

---

### Task 7: (bỏ theo D3)

Không thêm endpoint BE. Trong lúc dev, Admin gọi thẳng các hàm của 017 từ SQL editor (Task 9). Web Admin làm sau, qua Spring Boot.

---
### Task 8: DFOI-208 AC4 · p32 hiện đề nghị bị từ chối và lý do

**Files:**
- Modify: `lib/pharmacist/data/pharmacist_repo.dart` (`PayoutAccount`, `payoutAccounts`, `proposePayoutChange`)
- Modify: `lib/pharmacist/screens/records_settings.dart` (P32)
- Test: `test/rules_test.dart`

- [ ] **Step 1: Viết test hỏng**

Thêm vào `test/rules_test.dart`:

```dart
  group('DFOI-208 AC4 · đề nghị bị từ chối', () {
    Map<String, dynamic> row(String id, String status, {String? reason}) => {
          'id': id,
          'bank_name': 'VCB',
          'account_number': '0071000412',
          'account_holder_name': 'TRAN MINH KHOA',
          'status': status,
          'rejection_reason': reason,
        };

    test('đọc lý do từ chối', () {
      final a = PayoutAccount.fromRow(row('r', 'REJECTED', reason: 'QR mờ'));
      expect(a.rejectionReason, 'QR mờ');
    });

    test('chỉ báo từ chối khi đó là đề nghị mới nhất', () {
      // Mới nhất đứng đầu, như payoutAccounts() sắp.
      final rejectedLast = PayoutAccount.split([
        PayoutAccount.fromRow(row('r', 'REJECTED', reason: 'QR mờ')),
        PayoutAccount.fromRow(row('v', 'VERIFIED')),
      ]);
      expect(rejectedLast.rejected?.id, 'r');
      expect(rejectedLast.verified?.id, 'v');

      final fixedSince = PayoutAccount.split([
        PayoutAccount.fromRow(row('v2', 'VERIFIED')),
        PayoutAccount.fromRow(row('r', 'REJECTED', reason: 'QR mờ')),
      ]);
      expect(fixedSince.rejected, isNull);
      expect(fixedSince.verified?.id, 'v2');
    });
  });
```

- [ ] **Step 2: Chạy, kỳ vọng hỏng**

Run: `flutter test test/rules_test.dart`
Expected: FAIL — `rejectionReason` và `PayoutAccount.split` chưa có.

- [ ] **Step 3: Sửa `PayoutAccount`**

Trong `class PayoutAccount`: thêm field `final String? rejectionReason;`, thêm `this.rejectionReason,` vào constructor, và trong `fromRow` thêm `rejectionReason: row['rejection_reason'] as String?,`.

Thêm vào `class PayoutAccount`:

```dart
  /// Bản đang dùng, bản chờ duyệt, và bản bị từ chối — bản cuối chỉ khi nó là
  /// đề nghị mới nhất, tức dược sĩ chưa gửi lại. [rows] mới nhất đứng đầu.
  static ({PayoutAccount? verified, PayoutAccount? pending, PayoutAccount? rejected})
      split(List<PayoutAccount> rows) => (
            verified: rows.where((a) => a.status == 'VERIFIED').firstOrNull,
            pending: rows.where((a) => a.status == 'PENDING').firstOrNull,
            rejected: rows.firstOrNull?.status == 'REJECTED' ? rows.first : null,
          );
```

Thay `payoutAccounts()`:

```dart
  static Future<({PayoutAccount? verified, PayoutAccount? pending, PayoutAccount? rejected})>
      payoutAccounts() async {
    if (!Backend.ready || Backend.uid == null) {
      return PayoutAccount.split([PayoutAccount.sampleVerified]);
    }
    final rows = await guard(() => Backend.db
        .from('payout_accounts')
        .select()
        .eq('user_id', Backend.uid!)
        .order('created_at', ascending: false));
    return PayoutAccount.split(rows.map(PayoutAccount.fromRow).toList());
  }
```

`samplePending` không còn ai đọc — xoá dòng `static const PayoutAccount? samplePending = null;`.

Trong `proposePayoutChange`, đổi `final (_, pending) = await payoutAccounts();` thành:

```dart
    final pending = (await payoutAccounts()).pending;
```

- [ ] **Step 4: Chạy lại** — `flutter test test/rules_test.dart`, kỳ vọng PASS.

- [ ] **Step 5: Sửa P32**

Trong `_P32PayoutInfoState` (`lib/pharmacist/screens/records_settings.dart`): thêm field `PayoutAccount? _rejected;` cạnh `_pending`. Trong chỗ đang gọi `final (verified, pending) = await PharmacistRepo.payoutAccounts();` đổi thành:

```dart
      final accounts = await PharmacistRepo.payoutAccounts();
      final verified = accounts.verified, pending = accounts.pending;
```

và trong `setState` cùng chỗ đó thêm `_rejected = accounts.rejected;`.

Trong `build`, ngay trước `if (pending != null)`, thêm:

```dart
        if (pending == null && _rejected != null)
          Panel.alert(
              'Đề nghị đổi sang ${_rejected!.bankName} ${_rejected!.masked} '
              'bị từ chối: ${_rejected!.rejectionReason ?? 'Admin không ghi lý do'}. '
              'Tài khoản đang dùng giữ nguyên. Sửa lại và gửi đề nghị mới bên dưới.',
              icon: PhosphorIconsDuotone.warning),
```

- [ ] **Step 6: Analyze + test** — hai lệnh ở mục 2.

- [ ] **Step 7: Commit**

```bash
git add lib/pharmacist test/rules_test.dart
git commit -m "feat(pharmacist): p32 hiện đề nghị đổi tài khoản bị từ chối kèm lý do (DFOI-208 AC4)"
```

---

### Task 9: Chạy 017, ghi cách dùng cho cả nhóm

Việc tay trên Supabase. **Không chạy 014** — tự duyệt hồ sơ giữ nguyên trong lúc dev.

- [ ] **Step 1: Chạy 017** — dán `migrations/017_admin_reviews.sql` vào SQL editor, chạy. Chạy hai câu kiểm tra ở cuối file: mỗi hàm chỉ ra `postgres` và `service_role`; `rejection_reason` ra 1 dòng.

- [ ] **Step 2: Chỉ định một tài khoản Admin** (SQL editor chạy bằng `postgres`, không vướng column grant của 004):

```sql
update public.users set role = 'ADMIN' where email = '<email tài khoản admin dev>';
select id, role from public.users where role = 'ADMIN';
```

- [ ] **Step 3: Thử từng hàm trên dữ liệu thật** (thay `<admin>` bằng id vừa lấy):

1. Trên p32 gửi đề nghị đổi tài khoản. Trong SQL editor:
   ```sql
   select public.review_payout_change(
     (select id from public.payout_accounts where status = 'PENDING' order by created_at desc limit 1),
     '<admin>', false, 'QR mờ, chụp lại giúp');
   ```
   → `REJECTED`. Mở lại p32 → panel "bị từ chối: QR mờ, chụp lại giúp" (DFOI-208 AC4). Gửi lại, gọi với `true, null` → `VERIFIED`; "Đang dùng để trả tiền" đổi sang tài khoản mới (AC3).
2. Trên p09 tải một CME. Rồi:
   ```sql
   select public.verify_credential(
     (select id from public.pharmacist_credentials where not verified order by created_at desc limit 1),
     '<admin>');
   ```
   → p09 đổi "Chờ duyệt" thành "Hợp lệ" (DFOI-194 AC5).
3. Gọi một hàm với id của một user **không** phải Admin → lỗi `not an admin`.

- [ ] **Step 4: Ghi vào `CLAUDE.md` cho cả nhóm**

Bảng migration: thêm dòng

```
| 017 | **Đã chạy <ngày>.** Ba hàm duyệt của Admin: `review_pharmacist_application` (chữ ký giữ nguyên 007, Spring Boot gọi), `review_payout_change`, `verify_credential`. Chỉ `service_role`/SQL editor gọi được. Có 017 thì chạy 014 lúc nào cũng được |
```

Thêm mục mới ngay sau mục "Migration":

````markdown
## Việc của Admin trong lúc dev

Chưa có web Admin. Ba việc Admin làm được bằng tay trong SQL editor — hàm kiểm
vai trò ADMIN của `p_admin`, nên cần một tài khoản ADMIN trước:

```sql
update public.users set role = 'ADMIN' where email = '<email của bạn>';
```

| Việc | Gọi |
|---|---|
| Duyệt / từ chối đề nghị đổi tài khoản nhận tiền (p32) | `select review_payout_change('<payout id>', '<admin id>', true, null);` — từ chối: `false, '<lý do>'`, lý do hiện trên p32 |
| Xác minh chứng chỉ tải sau (p09) | `select verify_credential('<credential id>', '<admin id>');` |
| Duyệt / từ chối hồ sơ dược sĩ | `select review_pharmacist_application('<application id>', '<admin id>', true, null);` — **hiện chưa cần**: trigger tự duyệt của 013 duyệt mọi hồ sơ ngay khi nộp. Muốn thử p05 thì `update pharmacist_applications set status = 'PENDING' where id = …` |

Từ chối không gửi push — dược sĩ thấy lý do khi mở p32.

Đừng đổi tên tham số của `review_pharmacist_application`: `PharmacistService`
của Spring Boot gọi đúng `p_application, p_admin, p_approve, p_notes`.
````

```bash
git add CLAUDE.md && git commit -m "docs: 017 đã chạy, cách làm việc của Admin trong lúc dev"
```

---
### Task 10: DFOI-209 · Dọn phần dư sau khi gộp

Follow-up #2 và #5 của lần gộp.

**Files:**
- Modify: `lib/prototype/screens/screens_profile.dart`, `pubspec.yaml`

- [ ] **Step 1: Xác nhận `S07`/`S08`/`S09` chết**

Run: `grep -rnE '\bS0[789]\b' lib test | grep -v 'screens_profile.dart'`
Expected: không ra dòng nào (route `s07`/`s08`/`s09` trong `lib/prototype/app.dart` dựng `TabShell(5)`, `PersonalProfileEditView`, `HealthProfileView`, không dựng ba class này).

- [ ] **Step 2: Xoá ba class** `S07`, `S08`, `S09` (và các `State`/widget riêng tư chỉ chúng dùng) khỏi `lib/prototype/screens/screens_profile.dart`. Chạy `flutter analyze`: nếu còn `unused_element` hay `unused_import` ở file đó thì xoá nốt cái nó chỉ ra.

- [ ] **Step 3: Bỏ `firebase_auth`**

Run: `grep -rn firebase_auth lib test` → không ra gì. Rồi `flutter pub remove firebase_auth`.

- [ ] **Step 4: Analyze + test + build**

```bash
flutter analyze 2>&1 | grep -E '^\s*(error|warning)' | grep -v medication_plans_model
flutter test
flutter build apk --debug --dart-define-from-file=env.json
```

Expected: analyze không in gì, test pass, build ra `build/app/outputs/flutter-apk/app-debug.apk`.

- [ ] **Step 5: Commit**

```bash
git add -A lib/prototype pubspec.yaml pubspec.lock
git commit -m "chore: xoá S07/S08/S09 chết và firebase_auth không ai dùng"
```

---

### Task 11: DFOI-209 · Đi tay trên máy thật

Không có test tự động nào bắt được những chỗ này. Cài APK từ Task 10, đi từng dòng, ghi kết quả vào comment Jira ở Task 12. DFOI-214 (QA của Thịnh) đi phần auth kỹ hơn — đây là phần tối thiểu để chuyển DFOI-209 sang Done.

- [ ] Nút back hệ thống ở p11, p07, p09, p32: lùi đúng một màn; ở màn đầu của chế độ dược sĩ thì đóng app.
- [ ] Tài khoản dược sĩ đã duyệt, đăng nhập ở S02 → vào thẳng p11. Tắt app, mở lại → vẫn p11.
- [ ] Đăng xuất ở p36 → về S02; "Tiếp tục với Google" hiện bộ chọn tài khoản.
- [ ] Tài khoản thường, dòng dược sĩ ở màn hồ sơ → p03; bỏ dở, back → về app người dùng.
- [ ] DFOI-24 AC2: trong SQL editor `update pharmacist_applications set status = 'PENDING' where user_id = '<id>'` và `update users set role = 'PATIENT' where id = '<id>'` → đăng nhập vào S14, mở chế độ dược sĩ thấy p05, lùi về app người dùng được. Xong thì `select review_pharmacist_application('<application id>', '<admin id>', true, null);` → mở lại app vào p11.
- [ ] Đặt `suspended = true` cho một dược sĩ trong SQL editor, ghi `suspension_reason` → mở app vào p49 với đúng lý do đó (Task 2); "Xem thu nhập" vẫn mở được p29.
- [ ] Đổi ảnh ở p08 → p07 đổi ngay; sang app người dùng (nếu còn đường sang) thấy cùng ảnh.
- [ ] `select fcm_token from users where email = '<tài khoản vừa đăng nhập>'` khác null (DFOI-24 AC4).

---

### Task 12: Cập nhật Jira

Làm sau khi Task 1–11 xong. Mỗi comment theo khuôn đã dùng (bảng AC | Tình trạng | Ở đâu), tiếng Việt, ghi commit.

- [ ] **DFOI-24:** comment trạng thái AC1–AC4. AC1: đăng nhập email; đăng nhập SĐT xác thực qua Zalo ZNS để sau (D2). DoD Spring Boot: Spring Boot mới xong phần auth, chưa có endpoint dược sĩ nào đi qua nó — gate trạng thái hiện nằm ở `Auth.resolve()` + RLS; DFOI-169 và DFOI-197 giữ nguyên để nối sau (D1).
- [ ] **DFOI-25:** comment AC2/AC3 xong; đề nghị sửa lời AC2 ("`pharmacist_profiles`" thay "`users`").
- [ ] **DFOI-194:** comment AC1–AC5. AC5 hiện qua `verify_credential()` trong SQL editor (mục "Việc của Admin trong lúc dev" của CLAUDE.md); web Admin làm sau.
- [ ] **DFOI-208:** comment AC1–AC4. AC3/AC4 qua `review_payout_change()`; AC4 báo trên p32, không push (D4). AC5: chưa có job trả tiền tháng (Sec 3.7.3) — khi dựng, đọc `payout_accounts` VERIFIED có `verified_at` mới nhất, đừng đọc PENDING.
- [ ] **DFOI-209:** thay comment 21/09 (còn ghi "chưa merge vào `user-app`"): nhánh chính giờ là `feat/merge-pharmacist`, kết quả Task 11.
- [ ] **Báo Thịnh** (comment trên DFOI-197 hoặc nhắn): `POST /pharmacist/apply` của Spring Boot ghi vào cột 013 đã xoá (`specialty`, `license_path`, `bank_account_*`) nên luôn lỗi; `/review` sống lại sau 017.
- [ ] Chuyển DFOI-24, 25, 194, 208, 209 sang Done — **hỏi bạn trước khi chuyển**.

---

## Không nằm trong plan

- Web Admin — làm sau (D3). Plan chỉ dựng hàm SQL gọi tay.
- Gỡ tự duyệt hồ sơ (014) — giữ trong lúc dev. Vẫn là điều kiện chặn phát hành.
- Đăng nhập bằng số điện thoại + Zalo ZNS — story riêng (D2).
- Push FCM khi đề nghị bị từ chối (D4).
- Sửa `POST /pharmacist/apply` của Spring Boot — repo của Thịnh.
- Tài khoản chỉ đọc khi CME hết hạn — DFOI-194 ghi rõ là ngoài phạm vi.
