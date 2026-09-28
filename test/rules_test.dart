// ponytail: một file test cho toàn bộ logic thuần — BR-14 và BR-06.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/backend.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/pharmacist_repo.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/rules.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/vietqr.dart';

PickedDoc _doc([int bytes = 1024]) =>
    PickedDoc('anh.jpg', Uint8List(bytes));

/// Hồ sơ đủ cả ba bước, tên chủ tài khoản khớp CCHN.
ApplicationDraft _completeDraft() => ApplicationDraft.current
  ..clear()
  ..certificateName = 'Trần Minh Khoa'
  ..licenceNumber = '04-1198/HCM-CCHN'
  ..specialties = ['Dược lâm sàng']
  ..certificate = _doc()
  ..idDocuments = [_doc(), _doc()]
  ..portrait = _doc()
  ..termsAccepted = true
  ..payout = const PayoutInput(
      bin: '970436', account: '0071 000 412', holder: 'TRAN MINH KHOA');

void main() {
  group('BR-14 · tên chủ tài khoản phải trùng CCHN', () {
    test('khớp khi ngân hàng in không dấu', () {
      expect(
          payoutNameMatchesCertificate('TRAN MINH KHOA', 'Trần Minh Khoa'), isTrue);
    });

    test('khớp khi chứng chỉ có học hàm DS.', () {
      expect(payoutNameMatchesCertificate('TRAN MINH KHOA', 'DS. Trần Minh Khoa'),
          isTrue);
    });

    test('khớp khi thừa khoảng trắng', () {
      expect(
          payoutNameMatchesCertificate('  tran   minh  khoa ', 'Trần Minh Khoa'),
          isTrue);
    });

    test('chặn khi khác người', () {
      expect(payoutNameMatchesCertificate('NGUYEN VAN A', 'Trần Minh Khoa'),
          isFalse);
    });

    test('chặn khi thiếu tên đệm', () {
      expect(payoutNameMatchesCertificate('TRAN KHOA', 'Trần Minh Khoa'), isFalse);
    });

    test('chặn khi chuỗi rỗng', () {
      expect(payoutNameMatchesCertificate('', ''), isFalse);
      expect(payoutNameMatchesCertificate('   ', 'Trần Minh Khoa'), isFalse);
    });

    test('đ không bị nuốt thành rỗng', () {
      expect(normalizeName('Đỗ Văn Anh Khoa'), 'DO VAN ANH KHOA');
    });
  });

  group('BR-06 · mật khẩu', () {
    test('đủ 12 ký tự, có hoa/thường/số', () {
      final r = PasswordRules.of('MatKhauManh12');
      expect(r.longEnough, isTrue);
      expect(r.mixedCase, isTrue);
      expect(r.ok, isTrue);
    });

    test('ngắn hơn 12 thì trượt', () {
      expect(PasswordRules.of('MatKhau12').longEnough, isFalse);
    });

    test('thiếu số thì trượt', () {
      expect(PasswordRules.of('MatKhauRatDaiNhung').mixedCase, isFalse);
    });

    test('Supabase báo trùng mật khẩu cũ thì không ok', () {
      expect(PasswordRules.of('MatKhauManh12', notReused: false).ok, isFalse);
    });
  });

  group('chuẩn hoá đầu vào', () {
    test('email', () {
      expect(normalizeEmail('  Khoa@AnDuoc.VN '), 'khoa@anduoc.vn');
      expect(isValidEmail('khoa.tran@anduoc.vn'), isTrue);
      expect(isValidEmail('khoa@anduoc'), isFalse);
      expect(isValidEmail('khoa tran@anduoc.vn'), isFalse);
    });

    test('số điện thoại về E.164', () {
      expect(normalizePhone('0901234567'), '+84901234567');
      expect(normalizePhone('+84 901 234 567'), '+84901234567');
      expect(normalizePhone('84901234567'), '+84901234567');
      expect(normalizePhone('012345'), isNull);
      expect(normalizePhone('0001234567'), isNull);
    });

    test('số CCHN', () {
      expect(isValidLicenceNumber('04-1198/HCM-CCHN'), isTrue);
      expect(isValidLicenceNumber('04-1198/HCM'), isTrue);
      expect(isValidLicenceNumber('linh tinh'), isFalse);
    });
  });

  // DFOI-23 · cổng nộp hồ sơ. `Backend.ready` là false trong test nên không có
  // lời gọi mạng nào — đúng thứ cần kiểm: mọi ràng buộc phải chặn TRƯỚC khi
  // chạm Supabase Storage.
  group('DFOI-23 · nộp hồ sơ', () {
    tearDown(ApplicationDraft.current.clear);

    test('hồ sơ đầy đủ và khớp tên thì qua', () async {
      final draft = _completeDraft();
      expect(draft.step1Complete, isTrue);
      expect(draft.step2Complete, isTrue);
      expect(draft.step3Complete, isTrue);
      await expectLater(PharmacistRepo.submitApplication(draft), completes);
    });

    test('BR-14 · sai tên chủ tài khoản thì chặn, không tải tệp nào lên', () {
      final draft = _completeDraft();
      draft.payout = draft.payout.copyWith(holder: 'NGUYEN VAN A');
      expect(draft.payoutNameMatches, isFalse);
      expect(
          PharmacistRepo.submitApplication(draft),
          throwsA(isA<PharmError>().having((e) => e.message, 'message',
              contains('không trùng tên trên chứng chỉ'))));
    });

    test('thiếu ảnh chân dung thì chặn', () {
      final draft = _completeDraft()..portrait = null;
      expect(draft.step2Complete, isFalse);
      expect(PharmacistRepo.submitApplication(draft),
          throwsA(isA<PharmError>()));
    });

    test('chưa tick điều khoản thì chặn', () {
      final draft = _completeDraft()..termsAccepted = false;
      expect(draft.step2Complete, isFalse);
      expect(PharmacistRepo.submitApplication(draft),
          throwsA(isA<PharmError>()));
    });

    test('tệp quá 5 MB thì chặn', () {
      final draft = _completeDraft()..certificate = _doc(6 * 1024 * 1024);
      expect(
          PharmacistRepo.submitApplication(draft),
          throwsA(isA<PharmError>()
              .having((e) => e.message, 'message', contains('5 MB'))));
    });
  });

  group('BR-58 · khung giờ sinh slot đặt lịch', () {
    test('08:00–12:00 với lượt 30 phút cho 8 slot', () {
      const p = Period(weekday: 4, startsAt: '08:00', endsAt: '12:00');
      expect(p.slots(30), 8);
      expect(p.slots(45), 5);
      expect(p.endsAfterStart, isTrue);
    });

    test('giờ kết thúc trước giờ bắt đầu bị từ chối', () {
      const p = Period(weekday: 4, startsAt: '14:00', endsAt: '09:00');
      expect(p.endsAfterStart, isFalse);
      expect(PharmacistRepo.savePeriods([p], 30), throwsA(isA<PharmError>()));
    });
  });

  group('DFOI-192 AC2 · khung giờ chồng nhau', () {
    ({int weekday, String startsAt, String endsAt}) p(
            int d, String a, String b) =>
        (weekday: d, startsAt: a, endsAt: b);

    test('tuần sạch thì không có khung nào xấu', () {
      expect(
          firstBadPeriod([p(2, '08:00', '12:00'), p(3, '13:00', '17:00')]),
          isNull);
    });

    test('hai khung nối đuôi nhau không tính là chồng', () {
      expect(firstBadPeriod([p(2, '08:00', '12:00'), p(2, '12:00', '17:00')]),
          isNull);
    });

    test('chồng một phần bị bắt', () {
      expect(firstBadPeriod([p(2, '08:00', '12:00'), p(2, '11:00', '15:00')]),
          1);
    });

    test('khung nằm gọn trong khung khác bị bắt', () {
      expect(firstBadPeriod([p(5, '08:00', '18:00'), p(5, '10:00', '11:00')]),
          1);
    });

    test('cùng giờ nhưng khác ngày thì không sao', () {
      expect(firstBadPeriod([p(2, '08:00', '12:00'), p(6, '08:00', '12:00')]),
          isNull);
    });

    test('khung rỗng bị bắt', () {
      expect(firstBadPeriod([p(4, '09:00', '09:00')]), 0);
    });

    test('savePeriods từ chối khung chồng nhau', () {
      expect(
          PharmacistRepo.savePeriods(const [
            Period(weekday: 2, startsAt: '08:00', endsAt: '12:00'),
            Period(weekday: 2, startsAt: '11:30', endsAt: '14:00'),
          ], 30),
          throwsA(isA<PharmError>()));
    });
  });

  group('BR-13 · định dạng tệp được chấp nhận', () {
    PickedDoc doc(String name) => PickedDoc(name, Uint8List(8));

    test('jpg, png, webp, pdf đều qua', () {
      for (final n in ['cchn.jpg', 'a.JPEG', 'b.png', 'c.webp', 'd.pdf']) {
        expect(doc(n).unsupported, isFalse, reason: n);
      }
    });

    test('định dạng khác bị chặn', () {
      for (final n in ['cchn.heic', 'a.docx', 'b.zip']) {
        expect(doc(n).unsupported, isTrue, reason: n);
      }
    });

    test('tên không có đuôi được cho qua, không chặn ảnh máy ảnh', () {
      expect(doc('khong-co-duoi').unsupported, isFalse);
      expect(doc('khong-co-duoi').contentType, 'image/jpeg');
    });
  });

  test('số tài khoản chỉ lộ 4 số cuối', () {
    expect(PayoutAccount.sampleVerified.masked, '••••0412');
  });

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

  group('VietQR', () {
    // Dựng độc lập bằng Python (CRC-16/CCITT-FALSE, kiểm "123456789" → 29B1).
    const vcb = '00020101021138540010A00000072701240006970436011000710004120208'
        'QRIBFTTA53037045802VN63049253';

    test('dựng đúng từng ký tự', () {
      expect(buildVietQr('970436', '0071 000 412'), vcb);
    });

    test('đọc ra BIN và số tài khoản', () {
      final r = parseVietQr(vcb)!;
      expect(r.bin, '970436');
      expect(r.account, '0071000412');
      expect(bankByBin(r.bin)!.shortName, 'Vietcombank');
    });

    test('từ chối CRC sai, QR thẻ, và chuỗi bất kỳ', () {
      expect(parseVietQr(vcb.replaceRange(vcb.length - 4, null, '0000')), isNull);
      final card = buildVietQr('970436', '0071000412')
          .replaceFirst('QRIBFTTA', 'QRIBFTTC');
      expect(parseVietQr(card), isNull);
      expect(parseVietQr('https://example.com'), isNull);
      expect(parseVietQr(''), isNull);
    });

    test('đọc tên chủ tài khoản ở tag 59 nếu QR có', () {
      expect(parseVietQr(vcb)!.holder, isNull);
      const named = '00020101021138540010A00000072701240006970436011000710004120208'
          'QRIBFTTA53037045802VN5914TRAN MINH KHOA63045B0A';
      final r = parseVietQr(named)!;
      expect((r.bin, r.account, r.holder), ('970436', '0071000412', 'TRAN MINH KHOA'));
    });

    test('QR có số tiền vẫn đọc được tài khoản', () {
      final r = parseVietQr(buildVietQr('970422', '123456789', amount: 30000))!;
      expect((r.bin, r.account), ('970422', '123456789'));
    });

    test('PayoutInput cần ngân hàng có thật và số tài khoản hợp lệ', () {
      const ok = PayoutInput(bin: '970436', account: '0071 000 412', holder: 'A');
      expect(ok.complete, isTrue);
      expect(ok.copyWith(bin: '000000').complete, isFalse);
      expect(ok.copyWith(account: '12').complete, isFalse);
      expect(ok.copyWith(holder: ' ').complete, isFalse);
    });

    test('PayoutAccount dựng QR khi có BIN, không có thì thôi', () {
      Map<String, dynamic> row(String? bin) => {
            'id': 'x', 'bank_bin': bin, 'bank_name': 'VCB',
            'account_number': '0071000412', 'account_holder_name': 'A',
            'status': 'VERIFIED',
          };
      expect(PayoutAccount.fromRow(row('970436')).qrPayload, vcb);
      expect(PayoutAccount.fromRow(row(null)).qrPayload, isNull);
    });
  });

  group('PickedDoc · loại tệp theo nội dung', () {
    PickedDoc doc(String name, List<int> head) =>
        PickedDoc(name, Uint8List.fromList([...head, ...List.filled(32, 0)]));

    test('HEIC đã bị image_picker nén thành JPEG nhưng giữ tên .heic', () {
      final d = doc('scaled_IMG_1234.heic', [0xFF, 0xD8, 0xFF, 0xE0]);
      expect(d.unsupported, isFalse);
      expect(d.extension, 'jpg');
      expect(d.contentType, 'image/jpeg');
      expect(d.avatarProblem, isNull);
    });

    test('HEIC thật (chưa nén) vẫn bị chặn', () {
      final d = doc('IMG_1234.heic', [0, 0, 0, 0x18, ...'ftypheic'.codeUnits]);
      expect(d.unsupported, isTrue);
    });

    test('nhận PNG, WEBP, PDF theo nội dung dù tên sai', () {
      expect(doc('a.heic', [0x89, 0x50, 0x4E, 0x47]).extension, 'png');
      expect(doc('a.bin', [...'RIFF'.codeUnits, 0, 0, 0, 0, ...'WEBP'.codeUnits]).extension,
          'webp');
      expect(doc('a', '%PDF-1.7'.codeUnits).extension, 'pdf');
    });

    test('không nhận ra nội dung thì xét tên như cũ', () {
      expect(doc('anh.jpg', [1, 2, 3]).unsupported, isFalse);
      expect(doc('anh', [1, 2, 3]).unsupported, isFalse);
      expect(doc('anh.gif', [1, 2, 3]).unsupported, isTrue);
    });
  });
}
