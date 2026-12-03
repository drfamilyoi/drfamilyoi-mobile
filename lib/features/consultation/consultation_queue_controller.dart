import 'dart:async';
import 'package:flutter/foundation.dart';
import 'consultation_models.dart';
import 'consultation_repository.dart';
import 'consultation_routing.dart';

/// Own targeted TEXT inbox. Refreshes always restart the paired cursor.
class ConsultationQueueController extends ChangeNotifier {
  final ConsultationQueueRepository repository;
  final Stream<ConsultationPush>? pushes;
  final Stream<void>? reconnections;
  final String? _account;
  StreamSubscription<ConsultationPush>? _push;
  StreamSubscription<void>? _reconnect;
  StreamSubscription<String?>? _accounts;
  Timer? _timer;
  bool _disposed = false, _invalid = false, _visible = false, _again = false;
  bool busy = false, loading = true, authorized = false;
  Completer<void>? _readDone;
  String? actingId;
  String? _decliningId;
  ConsultationFailure? error;
  DateTime? serverNow;
  DateTime? waitingObservedAt;
  List<ConsultationPendingRequest> _items = [];
  List<ConsultationPendingRequest> get items {
    final decliningId = _decliningId;
    return decliningId == null ? _items : _items.where((item) => item.id != decliningId).toList();
  }
  final Map<String, ConsultationDetail> accepted = {};
  ConsultationQueueController(
    this.repository, {
    this.pushes,
    this.reconnections,
    Stream<String?>? accounts,
  }) : _account = repository.accountId {
    _accounts = accounts?.listen((id) {
      if (id != _account) _clear();
    });
  }
  bool get accountValid =>
      !_disposed &&
      !_invalid &&
      _account != null &&
      repository.accountId == _account;
  bool get polling => _timer != null;
  bool get canAct => accountValid && authorized && !busy;
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
    _push?.cancel();
    _push = null;
    _reconnect?.cancel();
    _reconnect = null;
  }

  void _clear() {
    _invalid = true;
    _again = false;
    _stop();
    _items = [];
    accepted.clear();
    serverNow = null;
    authorized = false;
    loading = false;
    busy = false;
    actingId = null;
    _decliningId = null;
    error = const ConsultationFailure(401, 0);
    _notify();
  }

  void setVisible(bool visible) {
    if (_visible == visible) return;
    _visible = visible;
    _stop();
    if (!visible || !accountValid) return;
    _push = pushes?.listen((p) {
      if (p.role == ConsultationRole.pharmacist &&
          (p.type == 'CONSULTATION_REQUEST' ||
              p.type == 'CONSULTATION_STATE')) {
        refresh();
      }
    });
    _reconnect = reconnections?.listen((_) => refresh());
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      // A slow read is already freshening the inbox. Do not queue another read
      // on every tick and keep reconcile/queue actions waiting indefinitely.
      if (!busy) refresh();
    });
    refresh();
  }

  void _failure(ConsultationFailure e) {
    error = e;
    authorized = false;
    if (e.status == 401 || e.status == 403) {
      authorized = false;
      _items = [];
      accepted.clear();
      serverNow = null;
    }
  }

  Future<void> reconcile() async {
    await refresh();
    while (accountValid && _readDone != null) {
      await _readDone!.future;
    }
  }

  Future<void> refresh() async {
    if (!accountValid) {
      if (!_disposed && !_invalid) _clear();
      return;
    }
    if (busy) {
      _again = true;
      return _readDone?.future;
    }
    busy = true;
    final done = _readDone = Completer<void>();
    _notify();
    try {
      final records = <String, ConsultationPendingRequest>{};
      ConsultationPendingCursor? cursor;
      final seen = <String>{};
      DateTime? now;
      do {
        final page = await repository.pending(after: cursor);
        if (!accountValid) return;
        for (final item in page.items) {
          records[item.id] = item;
        }
        now = page.serverNow;
        final next = page.nextCursor;
        if (next != null) {
          final key = '${next.createdAt}/${next.id}';
          if (!seen.add(key) ||
              (cursor != null &&
                  (DateTime.parse(
                        next.createdAt,
                      ).isBefore(DateTime.parse(cursor.createdAt)) ||
                      (DateTime.parse(next.createdAt) ==
                              DateTime.parse(cursor.createdAt) &&
                          next.id.compareTo(cursor.id) <= 0)))) {
            throw const ConsultationFailure(502, 4008);
          }
        }
        cursor = next;
      } while (cursor != null && accountValid);
      _items = records.values.toList()
        ..sort((a, b) {
          final time = a.createdAt.compareTo(b.createdAt);
          return time == 0 ? a.id.compareTo(b.id) : time;
        });
      serverNow = now;
      waitingObservedAt = DateTime.now();
      authorized = true;
      error = null;
    } on ConsultationFailure catch (e) {
      if (accountValid) _failure(e);
    } catch (_) {
      if (accountValid) _failure(const ConsultationFailure(0, 0));
    } finally {
      busy = false;
      _readDone = null;
      done.complete();
      loading = false;
      if (!accountValid && !_disposed && !_invalid) _clear();
      _notify();
      if (_again && _visible && accountValid) {
        _again = false;
        refresh();
      }
    }
  }

  void _check(ConsultationDetail d, String id) {
    if (d.session.id != id || d.session.pharmacistId != _account) {
      throw const ConsultationFailure(403, 4009);
    }
  }

  Future<ConsultationDetail?> decide(String id, {required bool accept}) async {
    if (!canAct || !items.any((e) => e.id == id)) return null;
    busy = true;
    actingId = id;
    if (!accept) _decliningId = id;
    error = null;
    _notify();
    ConsultationDetail? result;
    try {
      result = await (accept ? repository.accept(id) : repository.reject(id));
      if (!accountValid) return null;
      _check(result, id);
      if (result.session.status !=
          (accept ? ConsultationStatus.active : ConsultationStatus.rejected)) {
        throw const ConsultationFailure(502, 4008);
      }
      if (accept) accepted[id] = result;
      _items.removeWhere((e) => e.id == id);
    } on ConsultationFailure catch (e) {
      result = null;
      if (accountValid) {
        _failure(e);
        if (e.status != 401 && e.status != 403) {
          // A lost response may have committed. Never retry the POST automatically.
          try {
            final current = await repository.detail(id);
            if (!accountValid) return null;
            _check(current, id);
            if (current.session.status != ConsultationStatus.pending) {
              _items.removeWhere((i) => i.id == id);
            }
            if (current.session.status == ConsultationStatus.active) {
              accepted[id] = current;
              result = current;
            }
          } on ConsultationFailure catch (failure) {
            if (accountValid &&
                (failure.status == 401 || failure.status == 403)) {
              _failure(failure);
            }
          } catch (_) {
            /* Keep sanitized original failure until a fresh read succeeds. */
          }
        }
      }
    } catch (_) {
      if (accountValid) _failure(const ConsultationFailure(0, 0));
      result = null;
    } finally {
      busy = false;
      actingId = null;
      _decliningId = null;
      if (!accountValid && !_disposed && !_invalid) _clear();
      _notify();
      if (accountValid) {
        final failure = error;
        _again = false;
        await refresh();
        if (accountValid && failure != null && error == null) {
          error = failure;
          _notify();
        }
      }
    }
    return accountValid ? result : null;
  }

  @override
  void dispose() {
    _disposed = true;
    _stop();
    _accounts?.cancel();
    items.clear();
    accepted.clear();
    super.dispose();
  }
}
