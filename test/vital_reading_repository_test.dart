import 'dart:convert';

import 'package:drfamilyoi_mobile_pharmacist/screens/vitals_tracking/supabase_vital_reading_repository.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/vitals_tracking/vital_reading.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/vitals_tracking/vital_reading_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  final from = DateTime.utc(2026, 9, 1);
  final to = DateTime.utc(2026, 9, 30);
  final row = {
    'id': 'bp-1',
    'metric_type': 'blood_pressure',
    'systolic': 128,
    'diastolic': 82,
    'heart_rate': 72,
    'is_medication_taken': true,
    'glucose_value': null,
    'glucose_context': null,
    'insulin_units': null,
    'measured_at': '2026-09-20T08:00:00Z',
    'note': null,
  };

  test('loads own filtered readings in descending timestamp order', () async {
    late http.Request captured;
    final client = _client((request) async {
      captured = request;
      return http.Response(
        jsonEncode([row]),
        200,
        headers: {'content-type': 'application/json'},
        request: request,
      );
    });
    final repository = SupabaseVitalReadingRepository(
      client,
      userId: () => 'user-1',
    );

    final readings = await repository.load(
      metricType: VitalMetricType.bloodPressure,
      from: from,
      to: to,
    );

    expect(readings.single.id, 'bp-1');
    final url = Uri.decodeFull(captured.url.toString());
    expect(url, contains('user_id=eq.user-1'));
    expect(url, contains('metric_type=eq.blood_pressure'));
    expect(url, contains('heart_rate'));
    expect(url, contains('is_medication_taken'));
    expect(url, contains('insulin_units'));
    expect(url, contains('measured_at=gte.'));
    expect(url, contains('measured_at=lte.'));
    expect(url, contains('order=measured_at.desc'));
  });

  test('create sends ownership and delete scopes by id and owner', () async {
    final requests = <http.Request>[];
    final client = _client((request) async {
      requests.add(request);
      if (request.method == 'POST' || request.method == 'PATCH') {
        return http.Response(
          jsonEncode(row),
          201,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }
      return http.Response('', 204, request: request);
    });
    final repository = SupabaseVitalReadingRepository(
      client,
      userId: () => 'user-1',
    );
    await repository.create(
      VitalReading.bloodPressure(
        systolic: 128,
        diastolic: 82,
        heartRate: 72,
        isMedicationTaken: true,
        measuredAt: DateTime(2026, 9, 20, 15),
      ),
    );
    await repository.update(
      VitalReading.bloodPressure(
        id: 'bp-1',
        systolic: 130,
        diastolic: 84,
        heartRate: 74,
        measuredAt: DateTime(2026, 9, 20, 16, 30),
      ),
    );
    await repository.delete('bp-1');

    expect(jsonDecode(requests.first.body)['user_id'], 'user-1');
    expect(jsonDecode(requests.first.body)['heart_rate'], 72);
    expect(jsonDecode(requests.first.body)['is_medication_taken'], isTrue);
    expect(jsonDecode(requests.first.body)['insulin_units'], isNull);
    final update = requests.firstWhere((request) => request.method == 'PATCH');
    final updateUrl = Uri.decodeFull(update.url.toString());
    expect(updateUrl, contains('id=eq.bp-1'));
    expect(updateUrl, contains('user_id=eq.user-1'));
    expect(jsonDecode(update.body)['systolic'], 130);
    final deleteUrl = Uri.decodeFull(requests.last.url.toString());
    expect(deleteUrl, contains('id=eq.bp-1'));
    expect(deleteUrl, contains('user_id=eq.user-1'));
  });

  test(
    'maps authentication and Supabase errors without exposing details',
    () async {
      final noAuth = SupabaseVitalReadingRepository(
        _client((request) async => http.Response('[]', 200, request: request)),
      );
      await expectLater(
        noAuth.load(from: from, to: to),
        throwsA(
          isA<VitalReadingRepositoryException>()
              .having(
                (error) => error.type,
                'type',
                VitalReadingFailureType.authentication,
              )
              .having(
                (error) => error.userMessage,
                'message',
                vitalAuthenticationErrorMessage,
              ),
        ),
      );

      final failing = SupabaseVitalReadingRepository(
        _client(
          (request) async => http.Response(
            '{"message":"boom"}',
            500,
            headers: {'content-type': 'application/json'},
            request: request,
          ),
        ),
        userId: () => 'user-1',
      );
      await expectLater(
        failing.load(from: from, to: to),
        throwsA(
          isA<VitalReadingRepositoryException>()
              .having(
                (error) => error.type,
                'type',
                VitalReadingFailureType.unknown,
              )
              .having(
                (error) => error.userMessage,
                'message',
                isNot(contains('boom')),
              ),
        ),
      );
    },
  );

  test('maps unreachable server failures to the connection message', () async {
    final repository = SupabaseVitalReadingRepository(
      _client((request) async {
        throw http.ClientException(
          'Failed host lookup: secret.supabase.co',
          request.url,
        );
      }),
      userId: () => 'user-1',
    );

    await expectLater(
      repository.load(from: from, to: to),
      throwsA(
        isA<VitalReadingRepositoryException>()
            .having(
              (error) => error.type,
              'type',
              VitalReadingFailureType.connection,
            )
            .having(
              (error) => error.userMessage,
              'message',
              vitalConnectionErrorMessage,
            ),
      ),
    );
  });

  test('maps database permission failures to authorization', () async {
    final repository = SupabaseVitalReadingRepository(
      _client(
        (request) async => http.Response(
          jsonEncode({
            'message': 'permission denied for table vital_readings',
            'code': '42501',
          }),
          403,
          headers: {'content-type': 'application/json'},
          request: request,
        ),
      ),
      userId: () => 'user-1',
    );

    await expectLater(
      repository.load(from: from, to: to),
      throwsA(
        isA<VitalReadingRepositoryException>().having(
          (error) => error.userMessage,
          'message',
          vitalAuthorizationErrorMessage,
        ),
      ),
    );
  });
}

SupabaseClient _client(Future<http.Response> Function(http.Request) handler) =>
    SupabaseClient(
      'https://example.supabase.co',
      'publishable-test-key',
      httpClient: MockClient(handler),
    );
