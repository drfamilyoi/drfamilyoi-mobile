import 'dart:async';
import 'dart:convert';
import 'consultation_models.dart';
import 'consultation_repository.dart';

enum ConsultationRole { patient, pharmacist }

enum ConsultationDestinationKind { request, chat, requests }

/// DFOI-240/238/241 register handlers for these authorized, typed destinations.
class ConsultationDestination {
  final ConsultationRole role;
  final ConsultationDestinationKind kind;
  final ConsultationDetail detail;
  const ConsultationDestination(this.role, this.kind, this.detail);
}

class ConsultationPush {
  final String type, sessionId, eventId;
  final ConsultationRole role;
  const ConsultationPush(this.type, this.sessionId, this.eventId, this.role);
  static bool isConsultation(Map<String, dynamic> j) => const {
    'CONSULTATION_REQUEST',
    'CONSULTATION_STATE',
    'CONSULTATION_MESSAGE',
  }.contains(j['type']);
  static ConsultationPush? parse(Map<String, dynamic> j) {
    if (!isConsultation(j)) return null;
    final role = switch (j['recipient_role']) {
      'PATIENT' => ConsultationRole.patient,
      'PHARMACIST' => ConsultationRole.pharmacist,
      _ => null,
    };
    final id = j['session_id'], event = j['event_id'];
    final uuid = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    );
    if (role == null ||
        id is! String ||
        event is! String ||
        !uuid.hasMatch(id) ||
        !uuid.hasMatch(event)) {
      return null;
    }
    // Payload status/route is a hint only; current state and participant are fetched.
    return ConsultationPush(j['type'] as String, id, event, role);
  }
}

const consultationPayloadPrefix = 'consultation:';
String consultationLocalPayload(Map<String, dynamic> data) =>
    '$consultationPayloadPrefix${jsonEncode(data)}';
Map<String, dynamic>? decodeConsultationPayload(String? payload) {
  if (payload == null || !payload.startsWith(consultationPayloadPrefix)) {
    return null;
  }
  try {
    return jsonDecode(payload.substring(consultationPayloadPrefix.length))
        as Map<String, dynamic>;
  } catch (_) {
    return null;
  }
}

class ConsultationRouter {
  final ConsultationRepository repository;
  final _events = StreamController<ConsultationPush>.broadcast(sync: true);
  final _accounts = StreamController<String?>.broadcast(sync: true);
  Stream<String?> get accounts => _accounts.stream;
  Stream<ConsultationPush> get events => _events.stream;
  final Set<String> _seen = {};
  final List<({ConsultationPush push, String? account})> _pending = [];
  String? _account;
  ConsultationRole? _readyRole;
  bool _draining = false;
  bool _again = false;
  Future<bool> Function(ConsultationDestination)? onNavigate;

  /// A tapped `CONSULTATION_REQUEST` whose request this account can no longer see (taken by another pharmacist,
  /// re-assigned, gone): the pharmacist mode opens p15 with a message instead of doing nothing.
  void Function(ConsultationPush)? onUnavailable;
  void _unavailable(ConsultationPush push) {
    if (push.type != 'CONSULTATION_REQUEST') return;
    try {
      onUnavailable?.call(push);
    } catch (_) {}
  }

  ConsultationRouter(this.repository);

  void accountChanged(String? account) {
    if (_account == account) return;
    // An unbound cold-start push survives the initial restored identity only.
    if (_account != null || account == null) _pending.clear();
    _seen.clear();
    _account = account;
    _readyRole = null;
    _accounts.add(account);
  }

  void ready(ConsultationRole role) {
    _readyRole = role;
    retryPending();
  }

  void notReady() => _readyRole = null;
  void receive(Map<String, dynamic> data, {required bool open}) {
    final push = ConsultationPush.parse(data);
    if (push == null) return;
    final key = '${push.type}:${push.eventId}';
    if (_seen.add(key)) {
      if (_seen.length > 256) _seen.remove(_seen.first);
      _events.add(push);
    }
    // A foreground event must not consume a later notification tap.
    if (open &&
        !_pending.any(
          (p) => p.push.eventId == push.eventId && p.push.type == push.type,
        )) {
      if (_pending.length == 32) _pending.removeAt(0);
      _pending.add((push: push, account: _account));
    }
    retryPending();
  }

  Future<void> retryPending() async {
    if (_draining) {
      _again = true;
      return;
    }
    if (_readyRole == null || _account == null || onNavigate == null) {
      return;
    }
    _draining = true;
    try {
      for (final item in List.of(_pending)) {
        final account = _account, role = _readyRole;
        if (item.account != null && item.account != account) {
          _pending.remove(item);
          continue;
        }
        if (item.push.role != role) {
          _pending.remove(item);
          continue;
        }
        ConsultationDetail detail;
        try {
          detail = await repository.detail(item.push.sessionId);
        } on ConsultationFailure catch (e) {
          if (e.status == 403 || e.status == 404) {
            _pending.remove(item);
            _unavailable(item.push);
          }
          continue; // Network/auth failure: retry on resume/readiness, never trust payload.
        } catch (_) {
          continue;
        }
        if (_account != account ||
            _readyRole != role ||
            repository.accountId != account) {
          continue;
        }
        final session = detail.session;
        final owner = role == ConsultationRole.patient
            ? session.patientId
            : session.pharmacistId;
        if (owner != account) {
          _pending.remove(item);
          _unavailable(item.push);
          continue;
        }
        final chat =
            session.status == ConsultationStatus.active ||
            session.status == ConsultationStatus.completed;
        final destination = ConsultationDestination(
          role!,
          chat
              ? ConsultationDestinationKind.chat
              : role == ConsultationRole.patient
              ? ConsultationDestinationKind.request
              : ConsultationDestinationKind.requests,
          detail,
        );
        try {
          if (await onNavigate!(destination)) _pending.remove(item);
        } catch (_) {
          /* Keep destination for a later readiness retry. */
        }
      }
    } finally {
      _draining = false;
      if (_again) {
        _again = false;
        retryPending();
      }
    }
  }

  Future<void> dispose() async {
    await _events.close();
    await _accounts.close();
  }
}
