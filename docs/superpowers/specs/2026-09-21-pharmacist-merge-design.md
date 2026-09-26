# Gộp app dược sĩ vào app người dùng

**Ngày:** 21/09/2026 · **Nhánh:** `feat/merge-pharmacist` (worktree, tách khỏi `user-app`)

## Mục tiêu

Một APK duy nhất chứa cả app người dùng (`lib/prototype/`, 55 màn) và app dược sĩ
(`lib/pharmacist/`, 49 màn). App người dùng là nền. Vào chế độ dược sĩ bằng hai
đường: dòng trong hồ sơ cá nhân, và một dòng mới dưới "Chưa có tài khoản?" ở màn
đăng nhập.

Hai repo mọc từ cùng gốc `376941f` nên `git` merge được, nhưng đây **không** phải
một lần merge nhánh. Code dược sĩ được mang sang như một thư mục, còn phần dính
vào nhau — auth, schema, điều hướng — viết tay.

## Xuất phát điểm

| | App người dùng (`user-app`) | App dược sĩ (`origin/dev`) |
|---|---|---|
| Code | `lib/prototype/` + `lib/features/` + `lib/screens/` | `lib/pharmacist/` (19 file, khép kín) |
| Entry | `main.dart` → `DrFamilyOiApp`, route `s01` | `main.dart` → `PharmacistApp`, route `p01` |
| Theme | `prototype/design.dart`, `T.green` | `pharmacist/design.dart`, `T.primary` |
| Auth | `features/auth/auth_service.dart` — OTP trước, mật khẩu sau | `pharmacist/data/session.dart` — `Auth`, `PharmStage` |
| Schema | `migrations/001–012` | `database/pharmacist.sql` |
| pubspec, `android/` | **bao trùm** bản dược sĩ | tập con |

Không có file nào trùng đường dẫn. `pubspec.yaml` và `android/` của `user-app`
đã đủ cho code dược sĩ — **không thêm dependency, không sửa Gradle.**

## Những quyết định đã chốt

1. **Một Supabase duy nhất** — project `jneuoddkouwtrlaepgpc` (project hiện tại
   của `user-app`). Schema dược sĩ được port sang đó.
2. **Giữ cả hai theme**, chế độ dược sĩ chạy trong `MaterialApp` lồng.
3. **Một phiên đăng nhập.** Đăng ký dược sĩ vẫn là luồng riêng nhưng được sắp
   lại cho khớp thứ tự của app người dùng: xác thực email trước.
4. **Lần đăng nhập sau vào thẳng chế độ dùng lần trước**, cờ lưu trong
   `shared_preferences`.
5. **`s54` bị xoá**, thay bằng `p03/p04/p44` đã nối thật.
6. **Giữ `auto_approve_application()` tạm thời** để test end-to-end khi chưa có
   admin. Đánh dấu rõ là bản dev.
7. **Màn cài đặt/tài khoản trùng nhau giữa hai chế độ thì để nguyên** — ngoài
   phạm vi lần này.

## Kiến trúc

### Cầu nối

File mới duy nhất ở tầng trên cùng, `lib/mode_switch.dart`:

```dart
import 'pharmacist/app.dart' as pharm;

Future<void> enterPharmacistMode(BuildContext c, {String route = 'p11'}) =>
    Navigator.of(c, rootNavigator: true).push(
      MaterialPageRoute(builder: (_) => pharm.PharmacistApp(initialRoute: route)),
    );
```

`PharmacistApp` nhận thêm tham số `initialRoute` (mặc định `p01`, giữ nguyên
hành vi cũ). Chế độ dược sĩ là một route toàn màn hình chứa `MaterialApp` lồng —
thoát ra là `pop`.

Hai `design.dart` cùng khai báo `T`, `serif`, `go`. Chúng không bao giờ gặp nhau:
hai library tách biệt, và hai điểm nối đều import có prefix.

### Chuyển chế độ

**Vào** — `lib/prototype/screens/screens_profile.dart:154`, nhãn đổi theo
`PharmStage`:

| Trạng thái | Nhãn | Đích |
|---|---|---|
| chưa nộp hồ sơ | Đăng ký làm dược sĩ | `p03` |
| chờ duyệt | Hồ sơ dược sĩ đang chờ duyệt | `p05` |
| bị từ chối | Hồ sơ bị từ chối · nộp lại | `p05` |
| đã duyệt | **Chuyển sang chế độ dược sĩ** | `p11` |

**Ra** — một dòng mới trong `p36` (Cài đặt & thông báo, `screens_i.dart:609`):
"Chuyển sang chế độ người dùng" → `pop`.

**Nhớ chế độ** — một `bool` trong `shared_preferences`, ghi ở cả hai lần chuyển.
`main.dart` đọc sau khi phân giải phiên; vào thẳng chế độ dược sĩ chỉ khi cờ bật
**và** stage là `approved`. Mọi trường hợp khác — cờ bật nhưng hồ sơ đang chờ
duyệt, bị từ chối, bị tạm ngưng, hoặc chưa đăng nhập — đều rơi về chế độ người
dùng; dòng trong hồ sơ vẫn là đường vào. Gỡ app là mất cờ.

### Auth

Một lần `Supabase.initialize` set cả `auth.supabaseReady` lẫn `Backend.ready`.
`Auth.listen()` chạy cùng. Một `auth.users`, một JWT, một `signOut`.

Đăng ký dược sĩ, sắp lại theo thứ tự "xác thực email trước":

```
S02 "Hoặc đăng ký làm dược sĩ?"  →  [chế độ dược sĩ]
  p50 email → p38 OTP → p39 mật khẩu → p51 hồ sơ → p41 điều khoản
                                                        ↓
                    p03 nghề → p04 giấy tờ → p44 nhận tiền → p05 chờ duyệt
```

`p38`, `p39`, `p41` đã có sẵn. `p38` nhận thêm route arg `'signup:<email>'` —
đúng cách `S03` đang làm. `p50` và `p51` là hai màn mới, chỉ là vỏ giao diện
theo phong cách dược sĩ.

**Không viết logic auth mới.** Cả năm bước gọi
`features/auth/auth_service.dart` có sẵn: `emailTaken`, `sendSignUpOtp`,
`verifySignUpOtp`, `createAccount`, `signUpDraft`. Nhờ vậy luật "OTP trước, tài
khoản sau" chỉ có một bản cài đặt duy nhất.

`Auth.signUp()` ở `session.dart:133` **bị xoá**: không chỗ nào gọi, và nó gọi
thẳng `Backend.auth.signUp()` — đúng thứ CLAUDE.md cấm, vì nó tạo tài khoản mà
bỏ qua xác thực email, mở lại đúng lỗ chiếm tài khoản mà thứ tự OTP-trước đã bịt.

Người đã đăng nhập bấm dòng trong hồ sơ thì bỏ qua năm bước tài khoản, vào thẳng
`p03`.

### Migration `013_pharmacist_merge.sql`

Port từ `database/pharmacist.sql` sang project `jneuoddkouwtrlaepgpc`:

- Bảng: `pharmacist_profiles`, `pharmacist_credentials`, `payout_accounts`,
  `availability_periods`, `account_requests`, kèm RLS của từng bảng.
- **Thay hẳn** `pharmacist_applications` của `007`, không bồi cột. Hai bên khác
  tên cột (`license_path` vs `certificate_path`, `bank_account_number` vs
  `account_number`) và mỗi bên có NOT NULL bên kia không có — không thêm được
  cột NOT NULL vào bảng đã có dữ liệu, và các NOT NULL của `007` sẽ chặn mọi
  insert từ `p03/p04/p44`. Bảng của `007` chưa từng có dòng nào; migration chốt
  điều đó bằng một câu đếm trước khi drop.
- Policy `storage.objects` cho bucket giấy tờ hành nghề.
- `touch_updated_at()`, `is_admin()`.
- `auto_approve_application()` kèm comment `ponytail:` ghi rõ đây là bản dev.

Không port `provision_user()` — trigger `001` của `user-app` đã làm việc đó.

`014_drop_auto_approve.sql` viết sẵn, **không chạy**, để lúc BE
`review_pharmacist_application()` sống thì có cái gỡ ngay.

> **Rủi ro đã biết:** `auto_approve_application()` cho phép một insert từ client
> tự cấp `PHARMACIST` cho chính mình. Đây là vi phạm có chủ đích quy tắc số 1
> trong CLAUDE.md, chấp nhận được trên project dev, **không được phát hành**.
> `014` là điều kiện chặn trước khi lên production.

### Test

- Mang sang `test/pharmacist_routes_test.dart` và `test/rules_test.dart` từ
  `origin/dev`. Tám file test sẵn có của `user-app` giữ nguyên.
- Thêm một test cho hàm quyết định nhãn/đích của dòng trong hồ sơ, phủ cả bốn
  `PharmStage`. Tách phần quyết định ra thành hàm thuần để test không cần dựng
  widget.

## Ngoài phạm vi

- **Gộp** các màn trùng: `p36/p40/p41/p42/p43` với `s44/s53/s47/s42`. Cả hai bộ
  cùng tồn tại, mỗi bộ phục vụ một chế độ. Lần này chỉ động vào chúng đúng hai
  chỗ tối thiểu: thêm một dòng "chuyển chế độ" vào `p36`, và cho `p41` biết nó
  đang là bước trong luồng đăng ký hay đang được mở từ cài đặt.
- Tư vấn real-time, thanh toán, Agora.
- Đổi theme cho khớp giữa hai chế độ.
- Đẩy code lên remote. Không `git push` nếu chưa hỏi.
