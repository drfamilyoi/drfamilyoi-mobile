import 'dart:convert';
import 'package:http/http.dart' as http;
import 'consultation_models.dart';

class ConsultationIdentity {
  final String userId, accessToken;
  const ConsultationIdentity(this.userId, this.accessToken);
}

abstract interface class ConsultationRepository {
  String? get accountId;
  Future<ConsultationPage<ConsultationPharmacist>> directory({String? afterId});
  Future<ConsultationPage<ConsultationSession>> sessions({
    String? afterId,
    ConsultationStatus? status,
  });
  Future<ConsultationDetail> detail(String id);
  Future<ConsultationDetail> create(
    String pharmacistId,
    String topic,
    String? note,
  );
  Future<ConsultationDetail> cancel(String id);
}

abstract interface class ConsultationChatRepository {
  String? get accountId;
  Future<ConsultationMessagePage> messages(
    String sessionId, {
    String after = '0',
  });
  Future<ConsultationSendResult> sendMessage(
    String sessionId,
    String id,
    String content,
  );
}

abstract interface class ConsultationQueueRepository {
  String? get accountId;
  Future<ConsultationPendingPage> pending({ConsultationPendingCursor? after});
  Future<ConsultationDetail> accept(String id);
  Future<ConsultationDetail> reject(String id);
  Future<ConsultationDetail> detail(String id);
}

class HttpConsultationRepository
    implements
        ConsultationRepository,
        ConsultationChatRepository,
        ConsultationQueueRepository {
  final http.Client client;
  final Uri baseUrl;
  final ConsultationIdentity? Function() identity;
  final Duration readTimeout;
  HttpConsultationRepository({
    required this.client,
    required this.baseUrl,
    required this.identity,
    this.readTimeout = const Duration(seconds: 12),
  });
  @override
  String? get accountId => identity()?.userId;

  @override
  Future<ConsultationPendingPage> pending({
    ConsultationPendingCursor? after,
  }) async => ConsultationPendingPage.fromJson(
    await _request(
      'GET',
      '/pending',
      query: {
        'limit': '20',
        if (after != null) 'afterCreatedAt': after.createdAt,
        if (after != null) 'afterId': _id(after.id),
      },
    ),
  );
  @override
  Future<ConsultationDetail> accept(String id) async =>
      ConsultationDetail.fromJson(await _request('POST', '/${_id(id)}/accept'));
  @override
  Future<ConsultationDetail> reject(String id) async =>
      ConsultationDetail.fromJson(await _request('POST', '/${_id(id)}/reject'));

  @override
  Future<ConsultationMessagePage> messages(
    String sessionId, {
    String after = '0',
  }) async => ConsultationMessagePage.fromJson(
    await _request(
      'GET',
      '/${_id(sessionId)}/messages',
      query: {'after': consultationSequence(after), 'limit': '50'},
    ),
  );

  @override
  Future<ConsultationSendResult> sendMessage(
    String sessionId,
    String id,
    String content,
  ) async {
    if (content.trim().isEmpty ||
        content.contains('\u0000') ||
        content.runes.length > 4000) {
      throw const ConsultationFailure(400, 4001);
    }
    return ConsultationSendResult.fromJson(
      await _request(
        'POST',
        '/${_id(sessionId)}/messages',
        body: {'id': _id(id), 'content': content, 'messageType': 'TEXT'},
      ),
    );
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, dynamic>? body,
  }) async {
    final actor = identity(); // Read the live token for every operation.
    if (actor == null) throw const ConsultationFailure(401, 0);
    try {
      final uri = baseUrl
          .resolve('/api/v1/consultations$path')
          .replace(queryParameters: query);
      final headers = {
        'Authorization': 'Bearer ${actor.accessToken}',
        'Content-Type': 'application/json',
      };
      final response =
          await (method == 'GET'
                  ? client.get(uri, headers: headers)
                  : client.post(
                      uri,
                      headers: headers,
                      body: body == null ? null : jsonEncode(body),
                    ))
              .timeout(
                method == 'GET' ? readTimeout : const Duration(seconds: 40),
              );
      if (accountId != actor.userId) throw const ConsultationFailure(401, 0);
      if (response.statusCode == 401) throw const ConsultationFailure(401, 0);
      final j =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      if (response.statusCode < 200 ||
          response.statusCode >= 300 ||
          j['code'] != 0) {
        throw ConsultationFailure(
          response.statusCode,
          (j['code'] as num?)?.toInt() ?? 0,
          uncertain:
              method == 'POST' &&
              path.isEmpty &&
              response.statusCode >= 500 &&
              j['code'] != 4003,
        );
      }
      return j['data'] as Map<String, dynamic>;
    } on ConsultationFailure {
      rethrow;
    } catch (_) {
      throw ConsultationFailure(
        0,
        0,
        uncertain: method == 'POST' && path.isEmpty,
      );
    }
  }

  @override
  Future<ConsultationPage<ConsultationPharmacist>> directory({
    String? afterId,
  }) async {
    final j = await _request(
      'GET',
      '/pharmacists',
      query: {'limit': '100', 'afterId': ?afterId},
    );
    return ConsultationPage(
      (j['items'] as List)
          .map(
            (e) => ConsultationPharmacist.fromJson(e as Map<String, dynamic>),
          )
          .toList(),
      j['nextAfterId'] as String?,
      DateTime.parse(j['serverNow'] as String),
    );
  }

  @override
  Future<ConsultationPage<ConsultationSession>> sessions({
    String? afterId,
    ConsultationStatus? status,
  }) async {
    final j = await _request(
      'GET',
      '',
      query: {
        'limit': '100',
        'afterId': ?afterId,
        if (status != null) 'status': status.name.toUpperCase(),
      },
    );
    return ConsultationPage(
      (j['items'] as List)
          .map((e) => ConsultationSession.fromJson(e as Map<String, dynamic>))
          .toList(),
      j['nextAfterId'] as String?,
      DateTime.parse(j['serverNow'] as String),
    );
  }

  @override
  Future<ConsultationDetail> detail(String id) async =>
      ConsultationDetail.fromJson(await _request('GET', '/${_id(id)}'));
  @override
  Future<ConsultationDetail> create(
    String pharmacistId,
    String topic,
    String? note,
  ) async => ConsultationDetail.fromJson(
    await _request(
      'POST',
      '',
      body: {
        'pharmacistId': _id(pharmacistId),
        'topic': topic.trim(),
        'requestNote': note == null || note.trim().isEmpty ? null : note.trim(),
      },
    ),
  );
  @override
  Future<ConsultationDetail> cancel(String id) async =>
      ConsultationDetail.fromJson(await _request('POST', '/${_id(id)}/cancel'));
  String _id(String id) {
    if (!RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    ).hasMatch(id)) {
      throw const ConsultationFailure(400, 4001);
    }
    return id;
  }
}
