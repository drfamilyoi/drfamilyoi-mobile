import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'consultation_models.dart';
import 'consultation_repository.dart';
import 'consultation_routing.dart';
import 'consultation_typing.dart';

enum ConsultationDelivery { sending, saved, failed }

class ConsultationChatItem {
  final String id, sessionId, senderId, content;
  ConsultationDelivery delivery;
  ConsultationMessage? message;
  ConsultationFailure? failure;
  ConsultationChatItem(
    this.id,
    this.sessionId,
    this.senderId,
    this.content, {
    this.delivery = ConsultationDelivery.sending,
    this.message,
  });
}

/// Shared TEXT store: account/session scoped; no patient UI or duty assumptions.
class ConsultationChatController extends ChangeNotifier {
  /// Phiên chat đang hiện trên màn hình (`sessionId|role`): push tin nhắn của đúng phiên đó
  /// không bật thông báo, màn tự tải lại.
  static final onScreen = <String>{};
  static bool isOnScreen(String sessionId, ConsultationRole role) =>
      onScreen.contains('$sessionId|$role');

  final ConsultationChatRepository repository;
  final String sessionId;
  final ConsultationRole role;
  final String? _account;
  final Stream<ConsultationPush>? pushes;
  final Stream<void>? reconnections;
  final String Function() newId;
  final TypingLink? typing;
  StreamSubscription<void>? _peerTyping;
  Timer? _peerTypingOff;
  Timer? _typingCooldown;

  /// Bên kia vừa gõ trong 4 giây qua.
  bool peerTyping = false;
  StreamSubscription<ConsultationPush>? _pushes;
  StreamSubscription<void>? _reconnections;
  StreamSubscription<String?>? _accounts;
  Timer? _timer;
  bool _disposed = false, _invalidated = false, _visible = false;
  bool _busy = false, _again = false;
  bool _sending = false;
  int _readVersion = 0;
  // POST /end vừa trả COMPLETED: phiên đã đóng hẳn, không để một GET cũ mở lại ô nhắn.
  bool _ended = false;
  DateTime?
  _endedAt; // giờ kết thúc từ POST /end, giữ qua một GET cũ còn ACTIVE
  bool loading = true;
  bool _authorized = false;
  String cursor = '0', draft = '';
  String? validation;
  ConsultationDetail? current;
  ConsultationFailure? error;
  final _items = <String, ConsultationChatItem>{};
  // Gửi/thử lại trong lúc một request khác đang chạy: chờ tới lượt, vẫn một request một lúc.
  // `replay`: xếp hàng từ retry() — có thể đã lưu, nên luôn gửi lại đúng như cũ.
  final _queued = <({String id, bool replay})>[];
  ConsultationChatController(
    this.repository, {
    required this.sessionId,
    required this.role,
    this.pushes,
    this.reconnections,
    Stream<String?>? accounts,
    String Function()? newId,
    this.typing,
  }) : _account = repository.accountId,
       newId = newId ?? _uuid {
    _peerTyping = typing?.peer.listen((_) {
      if (!_valid) return;
      peerTyping = true;
      _peerTypingOff?.cancel();
      _peerTypingOff = Timer(const Duration(seconds: 4), () {
        peerTyping = false;
        _notify();
      });
      _notify();
    });
    _accounts = accounts?.listen((account) {
      if (account != _account) _clear();
    });
    // Không có tài khoản thì không bao giờ tải: báo hết phiên thay vì quay mãi.
    if (_account == null) {
      loading = false;
      error = const ConsultationFailure(401, 0);
    }
  }
  static String _uuid() {
    final random = Random.secure();
    final b = List.generate(16, (_) => random.nextInt(256));
    b[6] = (b[6] & 15) | 64;
    b[8] = (b[8] & 63) | 128;
    final h = b.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }

  bool get _valid =>
      !_disposed &&
      !_invalidated &&
      _account != null &&
      repository.accountId == _account;
  bool get polling => _timer != null;
  bool get accountValid => _valid;
  bool get canCompose =>
      _valid &&
      _authorized &&
      !_ended &&
      current?.session.status == ConsultationStatus.active;
  // Đang có request chạy thì tin mới xếp hàng (`_queued`), không bị bỏ.
  bool get canSend => canCompose;
  List<ConsultationChatItem> get items {
    final saved = _items.values.where((e) => e.message != null).toList()
      ..sort(
        (a, b) => BigInt.parse(
          a.message!.sequence,
        ).compareTo(BigInt.parse(b.message!.sequence)),
      );
    return [...saved, ..._items.values.where((e) => e.message == null)];
  }

  void setDraft(String text) {
    if (!_valid) return;
    draft = text;
    // Báo "đang nhập" tối đa 2 giây một lần.
    if (typing != null &&
        text.isNotEmpty &&
        canCompose &&
        _typingCooldown?.isActive != true) {
      _typingCooldown = Timer(const Duration(seconds: 2), () {});
      typing!.send();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
    _pushes?.cancel();
    _pushes = null;
    _reconnections?.cancel();
    _reconnections = null;
  }

  void _clear() {
    if (_disposed) return;
    _invalidated = true;
    _readVersion++;
    _cancelMessageReads();
    _authorized = false;
    _again = false;
    _stop();
    _items.clear();
    _queued.clear();
    cursor = '0';
    draft = '';
    current = null;
    validation = null;
    loading = false;
    error = const ConsultationFailure(401, 0);
    _notify();
  }

  void setVisible(bool value) {
    if (!_valid || _visible == value) return;
    _visible = value;
    _stop();
    value
        ? onScreen.add('$sessionId|$role')
        : onScreen.remove('$sessionId|$role');
    if (!value) return;
    _pushes = pushes?.listen((push) {
      if (push.sessionId == sessionId &&
          push.role == role &&
          (push.type == 'CONSULTATION_MESSAGE' ||
              push.type == 'CONSULTATION_STATE')) {
        refresh();
      }
    });
    _reconnections = reconnections?.listen((_) => refresh());
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!_busy) refresh();
    });
    refresh();
  }

  void _check(ConsultationDetail detail) {
    final s = detail.session;
    if (s.id != sessionId ||
        (role == ConsultationRole.patient ? s.patientId : s.pharmacistId) !=
            _account) {
      throw const ConsultationFailure(403, 4012);
    }
  }

  void _merge(ConsultationMessage m) {
    final s = current!.session;
    if (m.sessionId != sessionId ||
        (m.senderId != s.patientId && m.senderId != s.pharmacistId)) {
      throw const ConsultationFailure(502, 4008);
    }
    final old = _items[m.id];
    if (old != null &&
        (old.content != m.content || old.senderId != m.senderId)) {
      throw const ConsultationFailure(409, 4014);
    }
    _items[m.id] = ConsultationChatItem(
      m.id,
      m.sessionId,
      m.senderId,
      m.content,
      delivery: ConsultationDelivery.saved,
      message: m,
    );
  }

  Future<void> refresh() async {
    if (!_valid) {
      if (!_disposed && !_invalidated) _clear();
      return;
    }
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    final version = ++_readVersion;
    try {
      do {
        final before = cursor;
        final page = await repository.messages(sessionId, after: before);
        if (!_valid || version != _readVersion) return;
        _check(page.detail);
        if (BigInt.parse(page.nextAfter) < BigInt.parse(before) ||
            (page.hasMore &&
                BigInt.parse(page.nextAfter) <= BigInt.parse(before))) {
          throw const ConsultationFailure(502, 4008);
        }
        current = _adopt(page.detail);
        for (final m in page.items) {
          _merge(m);
        }
        cursor = page
            .nextAfter; // GET only; POST/highWater/push never advance history.
        _authorized = true;
        error = null;
        loading = false;
        _notify();
        if (_visible && repository is ConsultationRoomAcknowledgements) {
          // Only a visible, successfully loaded room acknowledges rendered history.
          unawaited(
            (repository as ConsultationRoomAcknowledgements)
                .entered(sessionId, cursor)
                .catchError((Object _) {}),
          );
        }
        if (!page.hasMore || !_visible) break;
      } while (_valid);
    } on ConsultationFailure catch (e) {
      if (_valid && version == _readVersion) {
        error = e;
        if (e.status == 401 || e.status == 403) {
          _clear();
          error = e;
        }
      }
    } catch (_) {
      if (_valid && version == _readVersion) {
        error = const ConsultationFailure(0, 0);
      }
    } finally {
      // A user retry can supersede this GET. Its late completion must not
      // release the POST's busy flag or apply an obsolete response/error.
      if (version == _readVersion) {
        _busy = false;
        if (!_valid && !_disposed && !_invalidated) _clear();
        if (_valid) {
          loading = false;
          _notify();
        }
        if (!_dequeue() && _again && _visible && _valid) {
          _again = false;
          refresh();
        }
      }
    }
  }

  Future<bool> send() async {
    if (!canSend) return false;
    final content = draft;
    if (content.trim().isEmpty ||
        content.contains('\u0000') ||
        content.runes.length > 4000) {
      validation =
          'Nhập tin nhắn không trống, tối đa 4000 ký tự, không chứa NUL.';
      _notify();
      return false;
    }
    final item = ConsultationChatItem(newId(), sessionId, _account!, content);
    _items[item.id] = item;
    draft = '';
    validation = null;
    if (_busy) {
      // gửi ngay khi request đang chạy xong, đúng id và nội dung này
      _queued.add((id: item.id, replay: false));
      _notify();
      return true;
    }
    await _send(item);
    return true;
  }

  Future<void> retry(String id) async {
    final item = _items[id];
    if (!_valid ||
        !_authorized ||
        item == null ||
        item.delivery != ConsultationDelivery.failed ||
        item.failure?.code == 4014) {
      return;
    }
    if (_busy && !_sending) {
      // Prioritize the explicit exact-ID retry over a slow background poll.
      _readVersion++;
      _cancelMessageReads();
      _busy = false;
      _again = false;
    }
    // Even after completion, the server may reconcile an already-saved exact replay.
    if (_busy) {
      item.delivery = ConsultationDelivery.sending;
      item.failure = null;
      _queued.add((id: item.id, replay: true));
      _notify();
      return;
    }
    await _send(item);
  }

  Future<void> _send(ConsultationChatItem item) async {
    _busy = true;
    _sending = true;
    item.delivery = ConsultationDelivery.sending;
    item.failure = null;
    _notify();
    try {
      final result = await repository.sendMessage(
        item.sessionId,
        item.id,
        item.content,
      );
      if (!_valid) return;
      _check(result.detail);
      if (result.message.id != item.id ||
          result.message.content != item.content ||
          result.message.senderId != item.senderId) {
        throw const ConsultationFailure(502, 4008);
      }
      current = _adopt(result.detail);
      _merge(result.message);
    } on ConsultationFailure catch (e) {
      if (_valid) {
        item.delivery = ConsultationDelivery.failed;
        item.failure = e;
        if (e.code == 4013) _authorized = false;
        if (e.status == 401 || e.status == 403) _clear();
      }
    } catch (_) {
      if (_valid) {
        item.delivery = ConsultationDelivery.failed;
        item.failure = const ConsultationFailure(0, 0);
      }
    } finally {
      _sending = false;
      _busy = false;
      if (!_valid && !_disposed && !_invalidated) _clear();
      if (_valid) {
        _notify();
        // Reconcile ambiguous outcomes and intervening incoming messages through GET.
        _again = false;
        await refresh();
      }
    }
  }

  void _cancelMessageReads() {
    final source = repository, actor = _account;
    if (actor != null && source is ConsultationMessageReadCancellation) {
      (source as ConsultationMessageReadCancellation).cancelMessageReads(
        sessionId,
        accountId: actor,
      );
    }
  }

  /// Gửi tin xếp hàng kế tiếp. Trả true khi đã bắt đầu một POST (POST đó tự tải lại sau).
  bool _dequeue() {
    while (_valid && _queued.isNotEmpty) {
      final next = _queued.removeAt(0);
      final item = _items[next.id];
      // Một GET đã đối chiếu xong tin này: không gửi lại.
      if (item == null || item.delivery == ConsultationDelivery.saved) continue;
      if (!next.replay && !canCompose) {
        // Tin mới chưa từng POST mà phiên đã đóng: không gửi, báo như máy chủ báo (4013).
        item.delivery = ConsultationDelivery.failed;
        item.failure = const ConsultationFailure(409, 4013);
        _notify();
        continue;
      }
      unawaited(_send(item));
      return true;
    }
    return false;
  }

  /// Máy chủ vừa xác nhận phiên đã kết thúc (`ConsultationApi.end` trả COMPLETED): khoá ô nhắn
  /// và hiện "đã kết thúc" ngay, kể cả khi lượt tải lại sau đó lỗi. COMPLETED là trạng thái cuối.
  void markCompleted({DateTime? endedAt}) {
    if (!_valid) return;
    _ended = true;
    _endedAt = endedAt ?? _endedAt;
    if (current != null) current = _adopt(current!);
    _notify();
  }

  ConsultationDetail _adopt(ConsultationDetail d) {
    final s = d.session;
    if (!_ended || s.status != ConsultationStatus.active) return d;
    return ConsultationDetail(
      ConsultationSession(
        id: s.id,
        patientId: s.patientId,
        pharmacistId: s.pharmacistId,
        patientName: s.patientName,
        pharmacistName: s.pharmacistName,
        topic: s.topic,
        requestNote: s.requestNote,
        status: ConsultationStatus.completed,
        createdAt: s.createdAt,
        expiresAt: s.expiresAt,
        acceptedAt: s.acceptedAt,
        endedAt: s.endedAt ?? _endedAt,
        endedBy: s.endedBy,
        cancelledBy: s.cancelledBy,
      ),
      d.serverNow,
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _readVersion++;
    _cancelMessageReads();
    _peerTyping?.cancel();
    _peerTypingOff?.cancel();
    _typingCooldown?.cancel();
    typing?.close();
    if (_visible) onScreen.remove('$sessionId|$role');
    _stop();
    _accounts?.cancel();
    _items.clear();
    _queued.clear();
    draft = '';
    cursor = '0';
    current = null;
    super.dispose();
  }
}
