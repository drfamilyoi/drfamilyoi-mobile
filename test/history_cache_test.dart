// BE docs/redis.md: lịch sử đọc qua BE (cache) trước, lỗi thì RPC trực tiếp.
import 'dart:convert';

import 'package:drfamilyoi_mobile_pharmacist/features/payments/consultation_history_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  const totals = {'spentVnd': 120000, 'refundedVnd': 0};
  late int direct;
  SupabaseClient db() => SupabaseClient('http://localhost', 'k',
      httpClient: MockClient((req) async {
        direct++;
        expect(req.url.path, '/rest/v1/rpc/consultation_history_totals');
        return http.Response(jsonEncode({'spentVnd': 1, 'refundedVnd': 0}), 200,
            headers: {'content-type': 'application/json'}, request: req);
      }));
  setUp(() => direct = 0);

  test('BE trả lời thì không gọi Supabase', () async {
    final api = HistoryApi(db(), (rpc, params) async {
      expect(rpc, 'consultation_history_totals');
      expect(params['p_month'], '2026-11-01');
      return totals;
    });
    final t = await api.totals('PATIENT', DateTime(2026, 11, 5));
    expect(t.spentVnd, 120000);
    expect(direct, 0);
  });

  test('BE lỗi thì gọi thẳng RPC', () async {
    final api = HistoryApi(db(), (rpc, params) async => throw StateError('503'));
    final t = await api.totals('PATIENT', DateTime(2026, 11, 5));
    expect(t.spentVnd, 1);
    expect(direct, 1);
  });
}
