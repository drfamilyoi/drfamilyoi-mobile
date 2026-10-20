import 'dart:async';
import 'package:flutter/material.dart';

class ConsultationAttentionSnapshot {
  final bool appointmentDue, pharmacistMessage;
  final DateTime serverNow;
  final DateTime? nextAppointmentAt;
  const ConsultationAttentionSnapshot({
    required this.appointmentDue,
    required this.pharmacistMessage,
    required this.serverNow,
    this.nextAppointmentAt,
  });
  factory ConsultationAttentionSnapshot.fromJson(Map<String, dynamic> json) =>
      ConsultationAttentionSnapshot(
        appointmentDue: json['appointmentDue'] == true,
        pharmacistMessage: json['pharmacistMessage'] == true,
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
  bool appointmentDue = false, pharmacistMessage = false;
  bool get pharmacistAlert => appointmentDue || pharmacistMessage;
  String? _account;
  int _epoch = 0;
  bool _started = false, _foreground = true, _disposed = false;
  int? _reading;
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
      _due?.cancel();
      appointmentDue = pharmacistMessage = false;
      notifyListeners();
    }
    if (actor == null || !_foreground || _reading == _epoch) return;
    final epoch = _epoch;
    _reading = epoch;
    try {
      final snapshot = await read();
      if (_disposed || epoch != _epoch || actor != accountId()) return;
      appointmentDue = snapshot.appointmentDue;
      pharmacistMessage = snapshot.pharmacistMessage;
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
      if (_reading == epoch) _reading = null;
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

class ConsultationAttentionIcon extends StatelessWidget {
  final ConsultationAttentionController controller;
  final bool pharmacist;
  final Widget child;
  const ConsultationAttentionIcon({
    super.key,
    required this.controller,
    required this.child,
    this.pharmacist = false,
  });
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (_, _) => Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        if (pharmacist ? controller.pharmacistAlert : controller.appointmentDue)
          Positioned(
            right: -9,
            top: -5,
            child: Semantics(
              label: 'Có tư vấn cần chú ý',
              child: Container(
                key: const ValueKey('consultation-attention-badge'),
                width: 15,
                height: 15,
                decoration: const BoxDecoration(
                  color: Color(0xFFC62828),
                  shape: BoxShape.circle,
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
