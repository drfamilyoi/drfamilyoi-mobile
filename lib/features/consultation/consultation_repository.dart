import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'consultation_models.dart';
import 'consultation_attention.dart';
import 'consultation_profile_models.dart';

abstract interface class ConsultationProfileRepository {
  String? get accountId;
  Future<PublicPharmacistProfile> profile(String id, {int offset = 0});
}

class ConsultationIdentity {
  final String userId, accessToken;
  const ConsultationIdentity(this.userId, this.accessToken);
}

/// DFOI-491: trang đầu danh bạ bỏ qua cache 30 s của BE (`fresh=true`), dùng ngay sau broadcast của 167.
abstract interface class FreshDirectoryReader {
  Future<ConsultationPage<ConsultationPharmacist>> freshDirectory();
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

  /// [attachmentIds] (DFOI-335): tệp đã tải lên; có tệp thì [content] là chú thích, được để trống.
  Future<ConsultationSendResult> sendMessage(
    String sessionId,
    String id,
    String content, {
    List<String> attachmentIds = const [],
  });
}

abstract interface class ConsultationMessageReadCancellation {
  void cancelMessageReads(String sessionId, {required String accountId});
}

abstract interface class ConsultationRoomAcknowledgements {
  Future<void> entered(String sessionId, String sequence);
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
        FreshDirectoryReader,
        ConsultationProfileRepository,
        ConsultationChatRepository,
        ConsultationMessageReadCancellation,
        ConsultationRoomAcknowledgements,
        ConsultationQueueRepository {
  final http.Client client;
  final Uri baseUrl;
  final ConsultationIdentity? Function() identity;
  final Duration readTimeout;
  final void Function()? onAttentionChanged;
  final _messageReads = <(String?, String), Set<Completer<void>>>{};
  HttpConsultationRepository({
    required this.client,
    required this.baseUrl,
    required this.identity,
    this.readTimeout = const Duration(seconds: 12),
    this.onAttentionChanged,
  });
  @override
  String? get accountId => identity()?.userId;

  @override
  Future<PublicPharmacistProfile> profile(String id, {int offset = 0}) async =>
      PublicPharmacistProfile.fromJson(
        await _request(
          'GET',
          '/pharmacists/${_id(id)}',
          query: {'offset': '$offset'},
        ),
      );

  Future<ConsultationAttentionSnapshot> attention() async =>
      ConsultationAttentionSnapshot.fromJson(
        await _request('GET', '/attention'),
      );

  @override
  Future<void> entered(String sessionId, String sequence) async {
    await _request(
      'POST',
      '/${_id(sessionId)}/entered',
      body: {'sequence': consultationSequence(sequence)},
      timeout: const Duration(seconds: 12),
    );
    onAttentionChanged?.call();
  }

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
  }) async {
    final key = (accountId, sessionId);
    final abort = Completer<void>();
    final reads = _messageReads.putIfAbsent(key, () => {});
    reads.add(abort);
    try {
      return ConsultationMessagePage.fromJson(
        await _request(
          'GET',
          '/${_id(sessionId)}/messages',
          query: {'after': consultationSequence(after), 'limit': '50'},
          abortTrigger: abort.future,
        ),
      );
    } finally {
      reads.remove(abort);
      if (reads.isEmpty && identical(_messageReads[key], reads)) {
        _messageReads.remove(key);
      }
    }
  }

  @override
  void cancelMessageReads(String sessionId, {required String accountId}) {
    final reads = _messageReads.remove((accountId, sessionId));
    for (final abort in reads ?? <Completer<void>>{}) {
      if (!abort.isCompleted) abort.complete();
    }
  }

  @override
  Future<ConsultationSendResult> sendMessage(
    String sessionId,
    String id,
    String content, {
    List<String> attachmentIds = const [],
  }) async {
    if ((attachmentIds.isEmpty && content.trim().isEmpty) ||
        attachmentIds.length > 5 ||
        content.contains('\u0000') ||
        content.runes.length > 4000) {
      throw const ConsultationFailure(400, 4001);
    }
    return ConsultationSendResult.fromJson(
      await _request(
        'POST',
        '/${_id(sessionId)}/messages',
        body: {
          'id': _id(id),
          'content': content,
          'messageType': attachmentIds.isEmpty ? 'TEXT' : 'ATTACHMENT',
          if (attachmentIds.isNotEmpty)
            'attachmentIds': [for (final a in attachmentIds) _id(a)],
        },
        timeout: const Duration(seconds: 15),
      ),
    );
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, dynamic>? body,
    Duration? timeout,
    Future<void>? abortTrigger,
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
      final abort = Completer<void>();
      void cancel() {
        if (!abort.isCompleted) abort.complete();
      }

      abortTrigger?.then((_) => cancel());
      final request = http.AbortableRequest(
        method,
        uri,
        abortTrigger: abort.future,
      )..headers.addAll(headers);
      if (body != null) request.body = jsonEncode(body);
      final response = await client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(
            timeout ??
                (method == 'GET' ? readTimeout : const Duration(seconds: 40)),
            onTimeout: () {
              cancel();
              throw TimeoutException('Consultation request timed out');
            },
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

  // The directory-only adapter keeps the Dart port compatible with existing consumers.
  // afterId here carries the opaque directory cursor; it is sent as cursor, never as UUID afterId.
  @override
  Future<ConsultationPage<ConsultationPharmacist>> freshDirectory() => _directory(null, fresh: true);

  @override
  Future<ConsultationPage<ConsultationPharmacist>> directory({
    String? afterId,
  }) => _directory(afterId);

  Future<ConsultationPage<ConsultationPharmacist>> _directory(String? afterId, {bool fresh = false}) async {
    final j = await _request(
      'GET',
      '/pharmacists',
      query: {'limit': '24', 'ranking': 'ranked-v1', 'cursor': ?afterId, if (fresh) 'fresh': 'true'},
    );
    if (!j.containsKey('nextCursor') || j['snapshotCursor'] is! String) {
      throw const ConsultationFailure(502, 4008);
    }
    return ConsultationPage(
      (j['items'] as List)
          .map(
            (e) => ConsultationPharmacist.fromJson(e as Map<String, dynamic>),
          )
          .toList(),
      null,
      DateTime.parse(j['serverNow'] as String),
      nextCursor: j['nextCursor'] as String?,
      snapshotCursor: j['snapshotCursor'] as String?,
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
