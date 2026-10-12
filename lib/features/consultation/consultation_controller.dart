import 'dart:async';
import 'package:flutter/foundation.dart';
import 'consultation_models.dart';
import 'consultation_repository.dart';
import 'consultation_routing.dart';

class ConsultationController extends ChangeNotifier {
  final ConsultationRepository repository;
  final String? sessionId;
  final String? _account;
  StreamSubscription<ConsultationPush>? _pushes;
  StreamSubscription<void>? _reconnections;
  StreamSubscription<String?>? _accounts;
  Timer? _timer;
  bool _disposed = false, _visible = false, _busy = false, _again = false;
  bool loading = true, submitting = false, uncertainCreate = false;
  ConsultationFailure? _refreshError, _actionError;
  ConsultationFailure? get error => _actionError ?? _refreshError;
  String? validation, selectedId;
  List<ConsultationPharmacist> pharmacists = [];
  List<ConsultationSession> requests = [];
  ConsultationDetail? current;
  ConsultationController(
    this.repository, {
    this.sessionId,
    Stream<ConsultationPush>? pushes,
    Stream<void>? reconnections,
    Stream<String?>? accounts,
  }) : _account = repository.accountId {
    _pushes = pushes?.listen((push) {
      if (push.role == ConsultationRole.patient &&
          _visible &&
          (sessionId == null || sessionId == push.sessionId)) {
        refresh();
      }
    });
    _reconnections = reconnections?.listen((_) {
      if (_visible) refresh();
    });
    _accounts = accounts?.listen((account) {
      if (account == _account || _disposed) return;
      _timer?.cancel();
      _timer = null;
      pharmacists = [];
      requests = [];
      current = null;
      selectedId = null;
      loading = false;
      _actionError = const ConsultationFailure(401, 0);
      notifyListeners();
    });
  }
  bool get _valid => !_disposed && repository.accountId == _account;
  bool get polling => _timer != null;
  bool get canSubmit =>
      !loading &&
      _valid &&
      !submitting &&
      !uncertainCreate &&
      selectedId != null &&
      pharmacists.any((p) => p.id == selectedId && p.onDuty);
  void select(String id) {
    if (!submitting && pharmacists.any((p) => p.id == id && p.onDuty)) {
      selectedId = id;
      if (!uncertainCreate) _actionError = null;
      validation = null;
      _notify();
    }
  }

  void setVisible(bool visible) {
    if (_disposed) return;
    if (_visible == visible) return;
    _visible = visible;
    _timer?.cancel();
    _timer = null;
    if (visible) refresh();
  }

  void _schedule() {
    _timer?.cancel();
    _timer = null;
    final waiting =
        current?.session.status == ConsultationStatus.pending ||
        requests.any((s) => s.status == ConsultationStatus.pending);
    if (_visible && _valid && waiting) {
      _timer = Timer.periodic(const Duration(seconds: 5), (_) => refresh());
    }
  }

  void _notify() {
    if (_valid) notifyListeners();
  }

  Future<void> refresh() async {
    if (!_valid) return;
    if (_busy || submitting) {
      _again = true;
      return;
    }
    _busy = true;
    try {
      if (sessionId != null) {
        final detail = await repository.detail(sessionId!);
        if (!_valid) return;
        current = detail;
      } else {
        final directory = <ConsultationPharmacist>[];
        String? cursor;
        final visited = <String>{};
        do {
          final page = await repository.directory(afterId: cursor);
          if (!_valid) return;
          directory.addAll(page.items);
          cursor = page.nextAfterId;
          if (cursor != null && !visited.add(cursor)) {
            throw const ConsultationFailure(502, 4008);
          }
        } while (cursor != null);
        final own = <ConsultationSession>[];
        // Separate full keyset traversals: no imposed session cap or history UI.
        for (final status in [
          ConsultationStatus.pending,
          ConsultationStatus.active,
        ]) {
          cursor = null;
          visited.clear();
          do {
            final page = await repository.sessions(
              afterId: cursor,
              status: status,
            );
            if (!_valid) return;
            own.addAll(page.items);
            cursor = page.nextAfterId;
            if (cursor != null && !visited.add(cursor)) {
              throw const ConsultationFailure(502, 4008);
            }
          } while (cursor != null);
        }
        if (!_valid) return;
        pharmacists = directory;
        requests = {for (final s in own) s.id: s}.values.toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
        if (!directory.any((p) => p.id == selectedId && p.onDuty)) {
          selectedId = null;
        }
      }
      _refreshError = null;
    } on ConsultationFailure catch (e) {
      if (_valid) _refreshError = e;
    } catch (_) {
      if (_valid) _refreshError = const ConsultationFailure(0, 0);
    } finally {
      _busy = false;
      if (_valid) {
        loading = false;
        _schedule();
        _notify();
      }
      if (_again && _visible && _valid) {
        _again = false;
        refresh();
      }
    }
  }

  Future<ConsultationDetail?> submit(String topic, String? note) async {
    if (!canSubmit || _busy) return null;
    if (topic.trim().isEmpty ||
        topic.trim().runes.length > 200 ||
        (note?.trim().runes.length ?? 0) > 2000) {
      validation = 'Nhập chủ đề từ 1–200 ký tự; ghi chú tối đa 2000 ký tự.';
      _notify();
      return null;
    }
    submitting = true;
    _actionError = null;
    validation = null;
    _notify();
    try {
      final result = await repository.create(selectedId!, topic, note);
      return _valid ? result : null;
    } on ConsultationFailure catch (e) {
      if (_valid) {
        _actionError = e;
        uncertainCreate = e.uncertain;
        if (e.code == 4004) selectedId = null;
      }
      return null;
    } catch (_) {
      if (_valid) {
        uncertainCreate = true;
        _actionError = const ConsultationFailure(0, 0, uncertain: true);
      }
      return null;
    } finally {
      submitting = false;
      _notify();
      if (_valid) refresh();
    }
  }

  /// Only a deliberate user acknowledgement can allow another non-idempotent POST.
  void acknowledgeUncertainCreate() {
    uncertainCreate = false;
    _actionError = null;
    _notify();
  }

  Future<void> cancel() async {
    if (!_valid ||
        _busy ||
        submitting ||
        current?.session.status != ConsultationStatus.pending) {
      return;
    }
    submitting = true;
    _actionError = null;
    _timer?.cancel();
    _timer = null;
    _notify();
    try {
      final result = await repository.cancel(sessionId!);
      if (_valid) current = result;
    } on ConsultationFailure catch (e) {
      if (_valid) _actionError = e;
    } catch (_) {
      if (_valid) _actionError = const ConsultationFailure(0, 0);
    } finally {
      submitting = false;
      if (_valid) {
        _notify();
        await refresh();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    _pushes?.cancel();
    _reconnections?.cancel();
    _accounts?.cancel();
    super.dispose();
  }
}
