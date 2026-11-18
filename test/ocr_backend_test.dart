// DFOI-41: OcrService gọi Gemini trên BE trước, lỗi gì cũng quay về ML Kit trên máy.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drfamilyoi_mobile_pharmacist/features/rx/ocr_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final _onDevice = OcrResult(
  drugs: [OcrDrug(name: 'ML Kit', dosage: '', instructions: '', confidence: 0.5, isLowConfidence: true)],
  sourceInfo: 'Đọc chữ trên máy (ML Kit)',
  rawText: '',
);

void main() {
  late File photo;
  setUpAll(() async {
    photo = File('${(await Directory.systemTemp.createTemp('ocr')).path}/rx.jpg')
      ..writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xE0]);
  });

  OcrService service(MockClient client, {String? token = 'tok', OcrResult? onDevice}) => OcrService(
        client: client,
        baseUrl: 'https://be.test/',
        accessToken: () => token,
        onDevice: (_) async => onDevice ?? _onDevice,
        timeout: const Duration(milliseconds: 200),
      );

  http.Response json(Object body, [int status = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: {'content-type': 'application/json'});

  test('đọc bằng Gemini trên BE: tên kèm hàm lượng, liều mỗi lần, số ngày', () async {
    late http.Request sent;
    final result = await service(MockClient((req) async {
      sent = req;
      return json({
        'drugs': [
          {'name': 'Eperison (Savi Eperisone 50)', 'strength': '50 mg', 'perTime': '1 viên',
            'instructions': 'Ngày 2 lần: sáng 1 viên, chiều 1 viên', 'durationDays': 10},
          {'name': 'Meloxicam (Melobic ODT 7.5)', 'strength': '7,5 mg', 'perTime': '1 viên',
            'instructions': 'Sau ăn', 'durationDays': null},
          {'name': 'Cồn xoa bóp', 'strength': '', 'perTime': '', 'instructions': 'xoa lưng đau'},
        ],
      });
    })).analyzePrescription(photo);

    expect(sent.method, 'POST');
    expect(sent.url.toString(), 'https://be.test/ai/prescription-ocr');
    expect(sent.headers['Authorization'], 'Bearer tok');
    expect(sent.headers['content-type'], startsWith('multipart/form-data'));
    expect(latin1.decode(sent.bodyBytes), contains('name="image"'));

    expect(result.sourceInfo, isEmpty); // no "Gemini trên máy chủ" on S22 (Fu, 18/11/2026)
    expect(result.drugs.map((d) => d.name),
        ['Eperison (Savi Eperisone 50) 50 mg', 'Meloxicam (Melobic ODT 7.5) 7,5 mg', 'Cồn xoa bóp']);
    expect(result.drugs.map((d) => d.dosage), ['1 viên', '1 viên', '']);
    expect(result.drugs.map((d) => d.durationDays), [10, null, null]);
    expect(result.drugs.first.instructions, 'Ngày 2 lần: sáng 1 viên, chiều 1 viên');
    // Không có liều mỗi lần thì vẫn đánh dấu để người dùng kiểm ở S19, như ML Kit.
    expect(result.drugs.map((d) => d.isLowConfidence), [false, false, true]);
  });

  test('bổ sung thời hạn từ máy khi thuốc, hàm lượng và liều mỗi ngày khớp', () async {
    const raw = '1. Thuốc A 5mg SL: 30 viên\nSáng: 1, tối: 1';
    final local = OcrResult(drugs: parsePrescription(raw), sourceInfo: '', rawText: raw);
    final result = await service(MockClient((_) async => json({
      'drugs': [
        {'name': 'Thuốc A', 'strength': '5 mg', 'perTime': '1 viên', 'instructions': '2 lần/ngày'},
        {'name': 'Thuốc A', 'strength': '10 mg', 'perTime': '1 viên', 'instructions': '2 lần/ngày'},
        {'name': 'Thuốc A', 'strength': '5 mg', 'perTime': '1 viên', 'instructions': '3 lần/ngày'},
      ],
    })), onDevice: local).analyzePrescription(photo);

    expect(result.drugs.map((d) => d.durationDays), [15, null, null]);
    expect(result.drugs.first.durationInferred, isTrue);
  });

  group('quay về ML Kit', () {
    Future<void> fallsBack(MockClient client, {String? token = 'tok'}) async {
      final result = await service(client, token: token).analyzePrescription(photo);
      expect(result, same(_onDevice));
    }

    test('BE lỗi (503 chưa có key, 502, 429)', () async {
      for (final status in [503, 502, 429, 401]) {
        await fallsBack(MockClient((_) async => json({'error': 'x'}, status)));
      }
    });

    test('mất mạng', () => fallsBack(MockClient((_) => throw const SocketException('offline'))));

    test('Render ngủ quá lâu', () => fallsBack(MockClient((_) => Completer<http.Response>().future)));

    test('JSON hỏng', () => fallsBack(MockClient((_) async => http.Response('<html>', 200))));

    OcrResult local(String rawText, {bool drug = false}) => OcrResult(
          drugs: drug ? _onDevice.drugs : const [],
          sourceInfo: 'Đọc chữ trên máy (ML Kit)',
          rawText: rawText,
        );

    test('Gemini không thấy thuốc: tin Gemini, không lấy "thuốc" ML Kit đoán ra (OCR_002)', () async {
      final empty = MockClient((_) async => json({'drugs': []}));
      await expectLater(service(empty, onDevice: local('Hoá đơn tiền điện', drug: true)).analyzePrescription(photo),
          throwsA(OcrFailure.noDrugs));
    });

    test('ảnh không có chữ nào (OCR_001)', () async {
      for (final client in [
        MockClient((_) async => json({'drugs': []})),
        MockClient((_) => throw const SocketException('offline')),
      ]) {
        await expectLater(service(client, onDevice: local('  ')).analyzePrescription(photo),
            throwsA(OcrFailure.unreadable));
      }
    });

    test('máy chủ lỗi và ML Kit có chữ mà không ra thuốc: vẫn là không phải đơn thuốc (OCR_002)', () async {
      final down = MockClient((_) async => json({'error': 'x'}, 502));
      await expectLater(service(down, onDevice: local('HOA DON TIEN DIEN')).analyzePrescription(photo),
          throwsA(OcrFailure.noDrugs));
    });

    test('ML Kit cũng hỏng (OCR_003)', () async {
      final ocr = OcrService(
        client: MockClient((_) async => json({'error': 'x'}, 503)),
        baseUrl: 'https://be.test',
        accessToken: () => 'tok',
        onDevice: (_) => throw StateError('mlkit'),
      );
      await expectLater(ocr.analyzePrescription(photo), throwsA(OcrFailure.service));
    });

    test('chưa đăng nhập: không gọi BE', () async {
      var called = false;
      await fallsBack(MockClient((_) async {
        called = true;
        return json({'drugs': []});
      }), token: null);
      expect(called, isFalse);
    });
  });
}
