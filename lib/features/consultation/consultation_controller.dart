import 'dart:async';
import 'package:flutter/foundation.dart';
import 'consultation_models.dart';
import 'consultation_repository.dart';
import 'consultation_request_cooldown.dart';
import 'consultation_routing.dart';
import 'pharmacist_directory_live.dart';

class ConsultationController extends ChangeNotifier {
  final ConsultationRepository repository;
  final String? sessionId;
  final Future<List<ConsultationPharmacist>> Function()? readOnDuty;
  final String? _account;
  StreamSubscription<ConsultationPush>? _pushes;
  StreamSubscription<void>? _reconnections;
  StreamSubscription<String?>? _accounts;
  StreamSubscription<PharmacistDirectoryChange>? _directoryChanges;
  // DFOI-491: trạng thái ca vừa nhận qua Realtime, đè lên trang danh bạ đọc trong [_overrideFor] (BE cache trang
  // 30 s, nên một lần đọc thường ngay sau đó còn có thể trả trạng thái cũ).
  final _dutyOverrides = <String, (bool, Duration)>{};
  static const _overrideFor = Duration(seconds: 40);
  Timer? _freshDirectoryTimer;
  bool _freshNext = false;
  Timer? _timer;
  Timer? _dutyPoll;
  bool _dutyReading = false, _dutyResync = false;
  List<ConsultationPharmacist>? _onDuty;
  Completer<void>? _readDone;
  bool _invalidated = false;
  String? _nextDirectoryCursor;
  final _directoryCursors = <String>{};
  bool _directoryLoaded = false;
  bool get directoryLoaded => _valid && _directoryLoaded;
  bool get hasDutySnapshot => _valid && _onDuty != null;
  int _directoryGeneration = 0;
  bool loadingMorePharmacists = false;
  ConsultationFailure? morePharmacistsError;
  bool get hasMorePharmacists => _valid && _nextDirectoryCursor != null;
  bool _againDirectory = false;
  bool _disposed = false, _visible = false, _busy = false, _again = false;
  bool loading = true, submitting = false, uncertainCreate = false;
  ConsultationFailure? _refreshError, _actionError;
  ConsultationFailure? get error => _actionError ?? _refreshError;
  String? validation, selectedId;
  List<ConsultationPharmacist> _pharmacists = [];
  List<ConsultationPharmacist> get pharmacists {
    final onDuty = _onDuty;
    if (onDuty == null) return _pharmacists;
    final active = {for (final card in onDuty) card.id: card};
    final listed = _pharmacists.map((p) => p.id).toSet();
    final now = _elapsed;
    bool isOnDuty(String id) {
      final override = _dutyOverrides[id];
      return override != null && override.$2 > now ? override.$1 : active.containsKey(id);
    }
    return [
      for (final card in onDuty)
        if (!listed.contains(card.id) && isOnDuty(card.id)) card,
      for (final card in _pharmacists)
        (active[card.id] ?? card).withDuty(isOnDuty(card.id)),
    ];
  }
  List<ConsultationSession> requests = [];
  ConsultationDetail? current;
  // Additive read metadata only: each page is anchored at receipt, not fetch time.
  final Duration Function()? elapsedNow;
  Duration get _elapsed => elapsedNow?.call() ?? _clock.elapsed;
  final Stopwatch _clock = Stopwatch()..start();
  final Map<String, (DateTime, Duration)> _anchors = {};
  ConsultationFailure? directoryError, requestsError;
  DateTime? serverTimeFor(String id) {
    final anchor = _anchors[id];
    return anchor?.$1.add(_elapsed - anchor.$2);
  }

  ConsultationController(
    this.repository, {
    this.sessionId,
    this.elapsedNow,
    this.readOnDuty,
    Stream<ConsultationPush>? pushes,
    Stream<void>? reconnections,
    Stream<String?>? accounts,
    Stream<PharmacistDirectoryChange>? directoryChanges,
  }) : _account = repository.accountId {
    _directoryChanges = directoryChanges?.listen(_directoryChanged);
    _pushes = pushes?.listen((push) {
      if (push.role == ConsultationRole.patient &&
          _visible &&
          (sessionId == null || sessionId == push.sessionId)) {
        refresh(refreshDirectory: false);
      }
    });
    _reconnections = reconnections?.listen((_) {
      if (_visible) refresh(refreshDirectory: false);
    });
    _accounts = accounts?.listen((account) {
      if (account == _account || _disposed) return;
      _invalidated = true;
      _timer?.cancel();
      _timer = null;
      _dutyPoll?.cancel();
      _dutyPoll = null;
      _onDuty = null;
      _pharmacists = [];
      requests = [];
      _anchors.clear();
      current = null;
      selectedId = null;
      loading = false;
      _actionError = const ConsultationFailure(401, 0);
      notifyListeners();
    });
  }
  void _directoryChanged(PharmacistDirectoryChange change) {
    if (!_valid || sessionId != null) return;
    _dutyOverrides[change.pharmacistId] = (change.onDuty, _elapsed + _overrideFor);
    final changed = _applyDutyOverrides();
    if (readOnDuty != null) {
      if (_dutyReading) _dutyResync = true;
      _notify();
      unawaited(_refreshDuty());
      return;
    }
    if (changed) _notify();
    // Chỉ mới có trang đầu: đọc lại trang đó bỏ qua cache (dược sĩ chưa có trong trang, giá đổi, thứ hạng đổi).
    // Đã tải thêm trang thì chỉ sửa thẻ tại chỗ, không đặt lại danh sách dưới tay người đang cuộn.
    if (!_visible || _directoryCursors.length > 1 || loadingMorePharmacists) return;
    _freshDirectoryTimer?.cancel();
    _freshDirectoryTimer = Timer(const Duration(milliseconds: 800), () {
      if (!_valid || !_visible) return;
      _freshNext = true;
      refresh(refreshDirectory: true);
    });
  }

  /// Áp các trạng thái ca còn hạn lên [pharmacists]; true khi có thẻ đổi.
  bool _applyDutyOverrides() {
    final now = _elapsed;
    _dutyOverrides.removeWhere((_, o) => o.$2 <= now);
    if (_dutyOverrides.isEmpty) return false;
    var changed = false;
    final next = [
      for (final p in _pharmacists)
        if (_dutyOverrides[p.id] case (final onDuty, _) when onDuty != p.onDuty)
          (() {
            changed = true;
            return p.withDuty(onDuty);
          })()
        else
          p,
    ];
    if (changed) _pharmacists = next;
    return changed;
  }

  Future<void> _refreshDuty() async {
    final read = readOnDuty;
    if (read == null || !validAccount || !_visible || _dutyReading) return;
    _dutyReading = true;
    try {
      final latest = await read();
      if (!_valid || !_visible || _dutyResync) return;
      _onDuty = latest;
      _dutyOverrides.clear();
      _notify();
    } catch (_) {
      // Keep the last result during a transient outage.
    } finally {
      _dutyReading = false;
      if (_dutyResync) {
        _dutyResync = false;
        unawaited(_refreshDuty());
      }
    }
  }

  bool get _valid =>
      !_disposed && !_invalidated && repository.accountId == _account;
  bool get validAccount => _valid && _account != null;
  bool get lastReadSucceeded => _refreshError == null;
  bool get reading => _busy;
  bool get polling => _timer != null;
  bool get canSubmit =>
      !_busy &&
      !loading &&
      _valid &&
      !submitting &&
      !uncertainCreate &&
      selectedId != null &&
      pharmacists.any((p) => p.id == selectedId && p.onDuty);
  void select(String id) {
    if (_valid &&
        !submitting &&
        pharmacists.any((p) => p.id == id && p.onDuty)) {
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
    // Danh sách dược sĩ: mỗi lần hiện lại là snapshot mới (snapshot cũ giữ nguyên danh sách tới 15 phút). Khi đang
    // hiện, hub S31 làm mới cả màn mỗi 5 giây (`reconcile(refreshDirectory: true)`).
    _dutyPoll?.cancel();
    _dutyPoll = null;
    if (visible && readOnDuty != null) {
      unawaited(_refreshDuty());
      _dutyPoll = Timer.periodic(const Duration(seconds: 2), (_) => _refreshDuty());
    }
    if (visible) refresh(refreshDirectory: sessionId == null);
  }

  void _schedule() {
    _timer?.cancel();
    _timer = null;
    final waiting =
        current?.session.status == ConsultationStatus.pending ||
        requests.any((s) => s.status == ConsultationStatus.pending);
    if (_visible && _valid && waiting) {
      _timer = Timer.periodic(const Duration(seconds: 5), (_) {
        if (!_busy && !submitting) refresh(refreshDirectory: false);
      });
    }
  }

  void _notify() {
    if (_valid) notifyListeners();
  }

  Future<void> loadMorePharmacists() async {
    final cursor = _nextDirectoryCursor;
    if (!_valid || cursor == null || loadingMorePharmacists || _busy) return;
    final generation = _directoryGeneration;
    loadingMorePharmacists = true;
    morePharmacistsError = null;
    _notify();
    try {
      final page = await repository.directory(afterId: cursor);
      if (!_valid || generation != _directoryGeneration) return;
      final next = page.nextCursor ?? page.nextAfterId;
      if (next != null && !_directoryCursors.add(next)) {
        throw const ConsultationFailure(502, 4008);
      }
      final seen = _pharmacists.map((p) => p.id).toSet();
      _pharmacists = [..._pharmacists, ...page.items.where((p) => seen.add(p.id))];
      _applyDutyOverrides();
      _nextDirectoryCursor = next;
    } catch (e) {
      if (_valid && generation == _directoryGeneration) {
        if (e is ConsultationFailure && e.code == 4401) {
          await refresh();
          return;
        }
        morePharmacistsError = e is ConsultationFailure ? e : const ConsultationFailure(0, 0);
      }
    } finally {
      if (_valid && generation == _directoryGeneration) {
        loadingMorePharmacists = false;
        _notify();
      }
    }
  }

  Future<void> refresh({bool refreshDirectory = true}) async {
    if (!_valid) return;
    if (_busy || submitting) {
      _again = true;
      _againDirectory = _againDirectory || refreshDirectory;
      return _readDone?.future;
    }
    _busy = true;
    final done = _readDone = Completer<void>();
    try {
      if (sessionId != null) {
        final detail = await repository.detail(sessionId!);
        if (!_valid) return;
        if (detail.session.id != sessionId ||
            detail.session.patientId != _account) {
          throw const ConsultationFailure(403, 4012);
        }
        current = detail;
        if (detail.session.status == ConsultationStatus.rejected) {
          consultationRequestCooldown.rejected(
            _account!,
            detail.session.pharmacistId,
            detail.session.id,
          );
        }
        _anchors[sessionId!] = (detail.serverNow, _elapsed);
      } else {
        Future<void> readDirectory() async {
          if (!refreshDirectory && _directoryLoaded) return;
          ++_directoryGeneration;
          loadingMorePharmacists = false;
          morePharmacistsError = null;
          try {
            final repo = repository;
            final fresh = _freshNext;
            _freshNext = false;
            final page = fresh && repo is FreshDirectoryReader
                ? await (repo as FreshDirectoryReader).freshDirectory()
                : await repository.directory();
            if (!_valid) return;
            final seen = <String>{};
            _pharmacists = page.items.where((p) => seen.add(p.id)).toList();
            _applyDutyOverrides();
            _nextDirectoryCursor = page.nextCursor ?? page.nextAfterId;
            _directoryCursors.clear();
            if (_nextDirectoryCursor case final cursor?) _directoryCursors.add(cursor);
            _directoryLoaded = true;
            directoryError = null;
          } catch (e) {
            if (!_valid) return;
            directoryError = e is ConsultationFailure
                ? e
                : const ConsultationFailure(0, 0);
          } finally {
            if (_valid) {
              loading = false;
              _notify();
            }
          }
        }

        requestsError = null;
        // Keep each successful status independently if another status fails.
        Future<void> readRequests(ConsultationStatus status) async {
          final own = <ConsultationSession>[];
          final anchors = <String, (DateTime, Duration)>{};
          try {
            String? cursor;
            final visited = <String>{};
            do {
              final page = await repository.sessions(
                afterId: cursor,
                status: status,
              );
              if (!_valid) return;
              own.addAll(page.items);
              for (final item in page.items) {
                anchors[item.id] = (page.serverNow, _elapsed);
              }
              cursor = page.nextAfterId;
              if (cursor != null && !visited.add(cursor)) {
                throw const ConsultationFailure(502, 4008);
              }
            } while (cursor != null);
            if (!_valid) return;
            final removed = requests
                .where((s) => s.status == status)
                .map((s) => s.id)
                .toSet();
            _anchors.removeWhere((id, _) => removed.contains(id));
            _anchors.addAll(anchors);
            requests =
                {
                    for (final s in [
                      ...requests.where((s) => s.status != status),
                      ...own,
                    ])
                      s.id: s,
                  }.values.toList()
                  ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
          } catch (e) {
            if (!_valid) return;
            requestsError = e is ConsultationFailure
                ? e
                : const ConsultationFailure(0, 0);
          }
        }

        // These reads are independent: a slow directory must not delay starting
        // pending/active reads and multiply the user's wait by three.
        await Future.wait([
          readDirectory(),
          readRequests(ConsultationStatus.pending),
          readRequests(ConsultationStatus.active),
        ]);
        if (!_valid) return;
        if (!pharmacists.any((p) => p.id == selectedId && p.onDuty)) {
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
      _readDone = null;
      done.complete();
      if (_valid) {
        loading = false;
        _schedule();
        _notify();
      }
      if (_again && _visible && _valid) {
        _again = false;
        final newBrowse = _againDirectory;
        _againDirectory = false;
        refresh(refreshDirectory: newBrowse);
      }
    }
  }

  /// Wait for a queued reveal/read too before acting on the resulting authority.
  Future<void> reconcile({bool refreshDirectory = false}) async {
    await refresh(refreshDirectory: refreshDirectory);
    while (_valid && _readDone != null) {
      await _readDone!.future;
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
      if (_valid) refresh(refreshDirectory: false);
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
      if (_valid &&
          result.session.id == sessionId &&
          result.session.patientId == _account) {
        if (result.session.status == ConsultationStatus.cancelled) {
          consultationRequestCooldown.cancelled(
            _account!,
            result.session.pharmacistId,
          );
        }
        current = result;
        _anchors[sessionId!] = (result.serverNow, _elapsed);
      }
    } on ConsultationFailure catch (e) {
      if (_valid) _actionError = e;
    } catch (_) {
      if (_valid) _actionError = const ConsultationFailure(0, 0);
    } finally {
      submitting = false;
      if (_valid) {
        _notify();
        await refresh(refreshDirectory: false);
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _dutyPoll?.cancel();
    _clock.stop();
    _timer?.cancel();
    _timer = null;
    _pushes?.cancel();
    _reconnections?.cancel();
    _accounts?.cancel();
    _directoryChanges?.cancel();
    _freshDirectoryTimer?.cancel();
    super.dispose();
  }
}
