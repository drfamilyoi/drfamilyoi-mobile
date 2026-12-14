// FE-17 / FE-18: PharmacistRepo.submitApplication (một POST multipart tới BE) và applicationStatus
// (đọc pharmacist_applications). Dựng Supabase bằng MockClient như family_service_test.dart.
import 'dart:convert';
import 'dart:typed_data';

import 'package:drfamilyoi_mobile_pharmacist/features/ai/ai_chat_api.dart' show aiBackendUrl;
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/backend.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/pharmacist_repo.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/rules.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/vietqr.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

http.Response _json(Object? body, {int status = 200}) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

/// PostgREST trả object khi client xin một dòng (.maybeSingle), ngược lại là mảng.
http.Response _rows(http.Request r, List<Map<String, dynamic>> data) {
  final single = (r.headers['Accept'] ?? '').contains('vnd.pgrst.object');
  if (!single) return _json(data);
  if (data.length == 1) return _json(data.first);
  return _json({
    'code': 'PGRST116',
    'message': 'JSON object requested, multiple (or no) rows returned',
    'details': 'Results contain ${data.length} rows, application/vnd.pgrst.object+json requires 1 row',
    'hint': null,
  }, status: 406);
}

late List<http.Request> sent;
http.Response Function(http.Request) rest = (r) => _json([]);

PickedDoc _doc() => PickedDoc('anh.jpg', Uint8List(1024));

ApplicationDraft _draft() => ApplicationDraft.current
  ..clear()
  ..certificateName = 'Trần Minh Khoa'
  ..licenceNumber = '257/CCHN-D-SYT-TV'
  ..licenceIssuer = 'Sở Y tế Trà Vinh'
  ..licenceIssuedOn = DateTime(2019, 8, 21)
  ..specialties = ['Dược lâm sàng']
  ..pharmacyName = 'Nhà thuốc kiểm thử'
  ..pharmacyAddress = 'Địa chỉ kiểm thử'
  ..pharmacyPhone = '0900000000'
  ..pharmacyGppNumber = '1234/HCM-GPP'
  ..pharmacyLogo = _doc()
  ..certificate = _doc()
  ..idDocuments = [_doc(), _doc()]
  ..portrait = _doc()
  ..termsAccepted = true
  ..payout = const PayoutInput(bin: '970436', account: '0071 000 412', holder: 'TRAN MINH KHOA');

Matcher _pharmError(String message) =>
    throwsA(isA<PharmError>().having((e) => e.message, 'message', message));

/// MockClient của BE: ghi lại request multipart rồi trả `reply`.
class _BeClient extends http.BaseClient {
  final Future<http.StreamedResponse> Function(http.BaseRequest) reply;
  http.BaseRequest? request;
  _BeClient(this.reply);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    this.request = request;
    return reply(request);
  }
}

http.StreamedResponse _beResponse(int status, Object body) =>
    http.StreamedResponse(Stream.value(utf8.encode(jsonEncode(body))), status,
        headers: {'content-type': 'application/json'});

Future<void> _signIn() => Supabase.instance.client.auth.signInWithPassword(email: 'p@test', password: 'x');

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      publishableKey: 'key',
      httpClient: MockClient((req) async {
        if (req.url.path == '/auth/v1/token') {
          return _json({
            'access_token': 'tok-123',
            'refresh_token': 'ref',
            'expires_in': 3600,
            'token_type': 'bearer',
            'user': {'id': 'user-1', 'app_metadata': {}, 'user_metadata': {}},
          });
        }
        if (req.url.path == '/auth/v1/logout') return http.Response('', 204);
        sent.add(req);
        final res = rest(req);
        // postgrest đọc response.request!.method nên mock phải gắn request vào.
        return http.Response.bytes(res.bodyBytes, res.statusCode, headers: res.headers, request: req);
      }),
      authOptions: const FlutterAuthClientOptions(detectSessionInUri: false, localStorage: EmptyLocalStorage()),
    );
  });
  setUp(() {
    sent = [];
    rest = (r) => _json([]);
    Backend.ready = false;
  });
  tearDown(() async {
    Backend.ready = false;
    ApplicationDraft.current.clear();
    await Supabase.instance.client.auth.signOut();
  });

  group('FE-17 submitApplication', () {
    test('A: có Backend nhưng chưa đăng nhập thì báo phiên hết hạn (FE-17/08)', () async {
      Backend.ready = true;
      final be = _BeClient((_) async => _beResponse(201, {'applicationId': 'x'}));
      await expectLater(PharmacistRepo.submitApplication(_draft(), client: be),
          _pharmError('Phiên đăng nhập đã hết hạn.'));
      expect(be.request, isNull, reason: 'không có token thì không gọi BE');
    });

    test('N: 201 trả id, gửi multipart có Bearer và xoá bản nháp (FE-17/09)', () async {
      await _signIn();
      Backend.ready = true;
      final be = _BeClient((_) async => _beResponse(201, {'applicationId': 'app-1', 'status': 'PENDING'}));
      final draft = _draft();
      final id = await PharmacistRepo.submitApplication(draft, client: be);
      expect(id, 'app-1');
      final req = be.request! as http.MultipartRequest;
      expect(req.method, 'POST');
      expect(req.url.toString(), '$aiBackendUrl/api/v1/pharmacist-applications');
      expect(req.headers['Authorization'], 'Bearer tok-123');
      expect(req.fields['licenceNumber'], '257/CCHN-D-SYT-TV');
      expect(draft.certificateName, isEmpty, reason: 'draft.clear() chạy sau 201');
      expect(draft.certificate, isNull);
      expect(draft.termsAccepted, isFalse);
    });

    test('A: 409 báo đã có hồ sơ và giữ bản nháp (FE-17/10)', () async {
      await _signIn();
      Backend.ready = true;
      final be = _BeClient((_) async => _beResponse(409, {'error': 'An application already exists'}));
      final draft = _draft();
      await expectLater(PharmacistRepo.submitApplication(draft, client: be),
          _pharmError('Tài khoản này đã có hồ sơ dược sĩ đang xử lý.'));
      expect(draft.certificateName, 'Trần Minh Khoa');
      expect(draft.termsAccepted, isTrue);
    });

    test('A: mất mạng thì báo không gửi được và giữ bản nháp (FE-17/11)', () async {
      await _signIn();
      Backend.ready = true;
      final be = _BeClient((_) async => throw http.ClientException('offline'));
      final draft = _draft();
      await expectLater(PharmacistRepo.submitApplication(draft, client: be),
          _pharmError('Không gửi được hồ sơ. Kiểm tra kết nối rồi thử lại.'));
      expect(draft.certificateName, 'Trần Minh Khoa');
    });
  });

  group('FE-18 applicationStatus', () {
    test('A: chưa có Backend thì trả hồ sơ mẫu PENDING, không gọi mạng (FE-18/01)', () async {
      final s = await PharmacistRepo.applicationStatus();
      expect(s.status, 'PENDING');
      expect(s.isPending, isTrue);
      expect(sent, isEmpty);
    });

    test('N: không có dòng nào thì NONE và lọc theo user_id (FE-18/02)', () async {
      await _signIn();
      Backend.ready = true;
      rest = (r) => _rows(r, []);
      final s = await PharmacistRepo.applicationStatus();
      expect(s.status, 'NONE');
      expect(s.isPending, isFalse);
      expect(s.isApproved, isFalse);
      expect(s.isRejected, isFalse);
      final q = sent.single;
      expect(q.url.path, endsWith('/pharmacist_applications'));
      expect(q.url.queryParameters['user_id'], 'eq.user-1');
    });

    test('N: REJECTED trả lý do và hai mốc thời gian (FE-18/03)', () async {
      await _signIn();
      Backend.ready = true;
      rest = (r) => _rows(r, [
            {
              'status': 'REJECTED',
              'rejection_reason': 'Ảnh CCHN bị mờ',
              'created_at': '2026-09-24T03:00:00Z',
              'reviewed_at': '2026-09-25T08:30:00Z',
            }
          ]);
      final s = await PharmacistRepo.applicationStatus();
      expect(s.isRejected, isTrue);
      expect(s.reason, 'Ảnh CCHN bị mờ');
      expect(s.submittedAt, DateTime.utc(2026, 9, 24, 3));
      expect(s.reviewedAt, DateTime.utc(2026, 9, 25, 8, 30));
    });

    test('N: APPROVED chưa có reviewed_at thì reviewedAt null (FE-18/04)', () async {
      await _signIn();
      Backend.ready = true;
      rest = (r) => _rows(r, [
            {
              'status': 'APPROVED',
              'rejection_reason': null,
              'created_at': '2026-09-24T03:00:00Z',
              'reviewed_at': null,
            }
          ]);
      final s = await PharmacistRepo.applicationStatus();
      expect(s.isApproved, isTrue);
      expect(s.reason, isNull);
      expect(s.reviewedAt, isNull);
    });
  });
}
