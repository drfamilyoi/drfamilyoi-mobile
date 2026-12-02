import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SupabaseRedisCacheClient {
  static const String _edgeFunctionName = 'cached-query';
  static const Duration _defaultTimeout = Duration(seconds: 8);

  final SupabaseClient _client;
  final Duration _timeout;

  SupabaseRedisCacheClient({
    SupabaseClient? client,
    Duration timeout = _defaultTimeout,
  }) : _client = client ?? Supabase.instance.client,
       _timeout = timeout;

  Future<T> query<T>({
    required String action,
    Map<String, dynamic> params = const {},
    required T Function(dynamic rawData) parser,
    required Future<T> Function() fallback,
  }) async {
    if (action.trim().isEmpty) {
      throw ArgumentError.value(action, 'action', 'Action must not be empty');
    }

    try {
      final response = await _client.functions
          .invoke(
            _edgeFunctionName,
            body: {'action': action, 'params': params},
          )
          .timeout(_timeout);

      if (response.status != 200 || response.data is! Map) {
        return await fallback();
      }

      final payload = response.data as Map<dynamic, dynamic>;
      return parser(payload['data']);
    } catch (error) {
      // Fail-open to direct Supabase query so Redis/Edge downtime never blocks clinical reads.
      debugPrint('[SupabaseRedisCacheClient] fallback for $action: $error');
      return await fallback();
    }
  }

  Future<void> invalidateUserPlans() async {
    try {
      await _client.functions
          .invoke(
            _edgeFunctionName,
            body: const {'action': 'invalidate_user_plans'},
          )
          .timeout(_timeout);
    } catch (error) {
      debugPrint('[SupabaseRedisCacheClient] invalidation skipped: $error');
    }
  }
}

