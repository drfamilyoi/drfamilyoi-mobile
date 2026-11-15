import 'dart:async';
import 'package:flutter/material.dart';

class ConsultationAttentionSnapshot {
  final bool appointmentDue, pharmacistMessage, patientMessage;
  final DateTime serverNow;
  final DateTime? nextAppointmentAt;
  final Map<String, int> unreadBySession;
  const ConsultationAttentionSnapshot({
    required this.appointmentDue,
    required this.pharmacistMessage,
    this.patientMessage = false,
    this.unreadBySession = const {},
    required this.serverNow,
    this.nextAppointmentAt,
  });
  factory ConsultationAttentionSnapshot.fromJson(Map<String, dynamic> json) =>
      ConsultationAttentionSnapshot(
        appointmentDue: json['appointmentDue'] == true,
        pharmacistMessage: json['pharmacistMessage'] == true,
        patientMessage: json['patientMessage'] == true,
        unreadBySession: Map.unmodifiable({
          for (final entry in (json['unreadBySession'] as Map? ?? {}).entries)
            if (entry.key is String && entry.value is int && entry.value > 0)
              entry.key as String: entry.value as int,
        }),
        serverNow: DateTime.parse(json['serverNow'] as String),
        nextAppointmentAt: DateTime.tryParse(
          json['nextAppointmentAt'] as String? ?? '',
        ),
      );
}

/// Server-owned receipts survive logout/relaunch; visiting a tab never clears them.
class ConsultationAttentionController extends ChangeNotifier
    with WidgetsBindingObserver {
  final String? Function() accountId;
  final Future<ConsultationAttentionSnapshot> Function() read;
  ConsultationAttentionController({
    required this.accountId,
    required this.read,
  });
  bool appointmentDue = false,
      pharmacistMessage = false,
      patientMessage = false;
  bool get pharmacistAlert => pharmacistMessage;
  bool get patientAlert => appointmentDue || patientMessage;
  Map<String, int> unreadBySession = const {};
  String? _account;
  int _epoch = 0;
  bool _started = false, _foreground = true, _disposed = false;
  int? _reading;
  bool _refreshAgain = false;
  Timer? _poll, _due;
  StreamSubscription<dynamic>? _auth;

  void start(Stream<dynamic> accounts) {
    if (_started || _disposed) return;
    _started = true;
    _foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    _auth = accounts.listen((_) => refresh());
    _poll = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_foreground) refresh();
    });
    refresh();
  }

  Future<void> refresh() async {
    if (_disposed) return;
    final actor = accountId();
    if (actor != _account) {
      _account = actor;
      _epoch++;
      _refreshAgain = false;
      _due?.cancel();
      appointmentDue = pharmacistMessage = patientMessage = false;
      unreadBySession = const {};
      notifyListeners();
    }
    if (actor == null || !_foreground) return;
    if (_reading == _epoch) {
      _refreshAgain = true;
      return;
    }
    final epoch = _epoch;
    _reading = epoch;
    try {
      final snapshot = await read();
      if (_disposed || epoch != _epoch || actor != accountId()) return;
      appointmentDue = snapshot.appointmentDue;
      pharmacistMessage = snapshot.pharmacistMessage;
      patientMessage = snapshot.patientMessage;
      unreadBySession = Map.unmodifiable(snapshot.unreadBySession);
      _due?.cancel();
      final next = snapshot.nextAppointmentAt;
      if (next != null) {
        final delay = next.difference(snapshot.serverNow);
        _due = Timer(delay.isNegative ? Duration.zero : delay, () {
          if (!_disposed &&
              _foreground &&
              epoch == _epoch &&
              actor == accountId()) {
            appointmentDue = true;
            notifyListeners();
            refresh();
          }
        });
      }
      notifyListeners();
    } catch (_) {
      // An outage must not clear an existing badge or expose another account's state.
    } finally {
      if (_reading == epoch) {
        _reading = null;
        if (_refreshAgain && !_disposed && _foreground) {
          _refreshAgain = false;
          unawaited(refresh());
        }
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      refresh();
    } else {
      _due?.cancel();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _epoch++;
    _auth?.cancel();
    _poll?.cancel();
    _due?.cancel();
    if (_started) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}

/// Counts only incoming unread messages for this consultation, never requests.
class ConsultationUnreadIcon extends StatelessWidget {
  final ConsultationAttentionController controller;
  final String sessionId;
  final Widget child;
  final EdgeInsets padding;
  const ConsultationUnreadIcon({
    super.key,
    required this.controller,
    required this.sessionId,
    required this.child,
    this.padding = const EdgeInsets.all(8),
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (_, _) {
      final count = controller.unreadBySession[sessionId] ?? 0;
      return Padding(
        padding: padding,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            child,
            if (count > 0)
              Positioned(
                right: -9,
                top: -9,
                child: Semantics(
                  label: '$count tin nhắn chưa đọc',
                  child: Container(
                    key: ValueKey('consultation-unread-$sessionId'),
                    constraints: const BoxConstraints(
                      minWidth: 18,
                      minHeight: 18,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFC62828),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      count > 99 ? '99+' : '$count',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        height: 1,
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}

class ConsultationAttentionIcon extends StatelessWidget {
  final ConsultationAttentionController controller;
  final bool pharmacist;
  final bool appointmentOnly;
  final Widget child;
  const ConsultationAttentionIcon({
    super.key,
    required this.controller,
    required this.child,
    this.pharmacist = false,
    this.appointmentOnly = false,
  });
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (_, _) => Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        if (appointmentOnly
            ? controller.appointmentDue
            : pharmacist
            ? controller.pharmacistAlert
            : controller.patientAlert)
          Positioned(
            right: -9,
            top: -5,
            child: Semantics(
              label: 'Có tư vấn cần chú ý',
              child: Container(
                key: const ValueKey('consultation-attention-badge'),
                width: 15,
                height: 15,
                // Viền trắng: trên thanh nổi xanh của v2, đỏ không viền chỉ 2.1:1.
                decoration: BoxDecoration(
                  color: const Color(0xFFC62828),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
                alignment: Alignment.center,
                child: const Text(
                  '!',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    height: 1,
                    fontWeight: FontWeight.bold,
                    decoration: TextDecoration.none,
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}
