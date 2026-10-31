// DFOI-335 · Nhấn giữ một tệp đính kèm để lưu về máy. Việc tải giao cho DownloadManager của Android
// (`AttachmentDownloads.java`): chạy tiếp khi app ra nền hay bị tắt, và thông báo có thanh tiến trình
// là của hệ thống. App chỉ hỏi tiến trình để vẽ thanh tiến trình trên bong bóng chat; trạng thái này
// chỉ sống trong bộ nhớ, mở lại app thì ô trở về như chưa lưu (tệp vẫn nằm trong máy).
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../prototype/design.dart' show toast;
import 'consultation_attachments.dart';

enum SaveState { saving, waitingForNetwork, saved, failed }

class SaveProgress {
  final SaveState state;
  final int received, total;
  const SaveProgress(this.state, {this.received = 0, this.total = 0});

  /// Null khi chưa biết kích thước: thanh tiến trình chạy vô định.
  double? get fraction => total > 0 && received > 0 ? (received / total).clamp(0.0, 1.0) : null;
  bool get active => state == SaveState.saving || state == SaveState.waitingForNetwork;
}

/// Một dòng của DownloadManager. [status]: pending / running / paused / done / failed.
class DownloadRow {
  final int id;
  final String status;
  final int downloaded, total;
  const DownloadRow(this.id, this.status, {this.downloaded = 0, this.total = -1});
}

abstract class AttachmentDownloader {
  Future<bool> needsStoragePermission();
  Future<int> enqueue({required String url, required String name, required String mime, required String kind});

  /// Id đã bị huỷ (từ thông báo hay trình quản lý tải) không có dòng nào.
  Future<List<DownloadRow>> query(List<int> ids);
  Future<void> cancel(int id);
}

class AndroidAttachmentDownloader implements AttachmentDownloader {
  static const channel = MethodChannel('drfamilyoi/attachment_downloads');

  @override
  Future<bool> needsStoragePermission() async =>
      await channel.invokeMethod<bool>('needsStoragePermission') ?? false;

  @override
  Future<int> enqueue({required String url, required String name, required String mime, required String kind}) async =>
      (await channel.invokeMethod<int>('enqueue', {'url': url, 'name': name, 'mime': mime, 'kind': kind}))!;

  @override
  Future<List<DownloadRow>> query(List<int> ids) async {
    final rows = await channel.invokeListMethod<Map<Object?, Object?>>('query', {'ids': ids}) ?? const [];
    return [
      for (final r in rows)
        DownloadRow((r['id'] as num).toInt(), r['status'] as String,
            downloaded: (r['downloaded'] as num).toInt(), total: (r['total'] as num).toInt()),
    ];
  }

  @override
  Future<void> cancel(int id) => channel.invokeMethod<void>('cancel', {'id': id});
}

/// Nơi tệp được lưu, đúng thư mục của `AttachmentDownloads.java`.
String savedFolder(AttachmentKind kind) => switch (kind) {
      AttachmentKind.image => 'Pictures/DrFamilyOi',
      AttachmentKind.video => 'Movies/DrFamilyOi',
      AttachmentKind.document => 'Download/DrFamilyOi',
    };

class AttachmentDownloads extends ChangeNotifier {
  final AttachmentDownloader downloader;
  final Future<bool> Function() requestStorage;
  final Duration pollEvery;
  AttachmentDownloads({
    AttachmentDownloader? downloader,
    Future<bool> Function()? requestStorage,
    this.pollEvery = const Duration(milliseconds: 500),
  })  : downloader = downloader ?? AndroidAttachmentDownloader(),
        requestStorage = requestStorage ?? (() async => (await Permission.storage.request()).isGranted);

  final _progress = <String, SaveProgress>{};
  final _running = <String, (int, ConsultationAttachment)>{}; // id tệp → (id của DownloadManager, tệp)
  Timer? _timer;
  bool _polling = false;

  SaveProgress? of(String attachmentId) => _progress[attachmentId];

  /// Bắt đầu lưu; đang lưu rồi thì thôi. Lỗi báo bằng toast và ô hiện dấu lỗi.
  Future<void> save(ConsultationAttachment a) async {
    if (_progress[a.id]?.active ?? false) return;
    _set(a.id, SaveProgress(SaveState.saving, total: a.sizeBytes));
    try {
      if (await downloader.needsStoragePermission() && !await requestStorage()) {
        _progress.remove(a.id);
        notifyListeners();
        toast('Cần quyền bộ nhớ để lưu tệp về máy.', error: true);
        return;
      }
      final url = await consultationAttachments.signedUrl(a.path);
      final id = await downloader.enqueue(url: url, name: a.name, mime: a.mimeType, kind: a.kind.name);
      _running[a.id] = (id, a);
      _timer ??= Timer.periodic(pollEvery, (_) => poll());
    } catch (_) {
      _set(a.id, const SaveProgress(SaveState.failed));
      toast('Không lưu được "${a.name}". Nhấn giữ để thử lại.', error: true);
    }
  }

  Future<void> cancel(ConsultationAttachment a) async {
    final running = _running.remove(a.id);
    _progress.remove(a.id);
    notifyListeners();
    if (running == null) return;
    try {
      await downloader.cancel(running.$1);
    } catch (_) {}
  }

  @visibleForTesting
  Future<void> poll() async {
    if (_polling) return;
    if (_running.isEmpty) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    _polling = true;
    try {
      final byDownload = {for (final e in _running.entries) e.value.$1: e.key};
      final rows = await downloader.query(byDownload.keys.toList());
      final seen = <int>{};
      for (final r in rows) {
        final id = byDownload[r.id];
        final a = _running[id]?.$2;
        if (id == null || a == null) continue;
        seen.add(r.id);
        final total = r.total > 0 ? r.total : a.sizeBytes;
        switch (r.status) {
          case 'done':
            _running.remove(id);
            _progress[id] = SaveProgress(SaveState.saved, received: total, total: total);
            toast('Đã lưu "${a.name}" vào ${savedFolder(a.kind)}.');
          case 'failed':
            _running.remove(id);
            _progress[id] = const SaveProgress(SaveState.failed);
            toast('Không lưu được "${a.name}". Nhấn giữ để thử lại.', error: true);
          case 'paused':
            _progress[id] = SaveProgress(SaveState.waitingForNetwork, received: r.downloaded, total: total);
          default:
            _progress[id] = SaveProgress(SaveState.saving, received: r.downloaded, total: total);
        }
      }
      // Bị huỷ ngoài app (thông báo, trình quản lý tải): DownloadManager không còn dòng.
      for (final e in byDownload.entries) {
        if (seen.contains(e.key)) continue;
        _running.remove(e.value);
        _progress.remove(e.value);
      }
      notifyListeners();
    } catch (_) {
      // Lỗi kênh một lần thì lần hỏi sau thử lại; DownloadManager vẫn tải.
    } finally {
      _polling = false;
    }
  }

  void _set(String id, SaveProgress p) {
    _progress[id] = p;
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

/// Đổi được trong test.
AttachmentDownloads attachmentDownloads = AttachmentDownloads();
