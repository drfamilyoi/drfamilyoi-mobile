// DFOI-335 · Nhấn giữ tệp đính kèm để lưu về máy; tiến trình trên bong bóng chat.
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/attachment_downloads.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_attachments.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_chat_controller.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_chat_widgets.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'consultation_attachments_test.dart' show FakeStore;
import 'consultation_test.dart' as f show session;

class FakeDownloader implements AttachmentDownloader {
  bool needsPermission = false, failEnqueue = false;
  final enqueued = <(String, String, String, String)>[];
  final rows = <int, DownloadRow>{};
  final cancelled = <int>[];

  @override
  Future<bool> needsStoragePermission() async => needsPermission;

  @override
  Future<int> enqueue({required String url, required String name, required String mime, required String kind}) async {
    if (failEnqueue) throw StateError('DownloadManager unavailable');
    enqueued.add((url, name, mime, kind));
    final id = enqueued.length;
    rows[id] = DownloadRow(id, 'pending');
    return id;
  }

  @override
  Future<List<DownloadRow>> query(List<int> ids) async => [for (final id in ids) ?rows[id]];

  @override
  Future<void> cancel(int id) async {
    cancelled.add(id);
    rows.remove(id);
  }
}

ConsultationAttachment _att(String id, String name, String mime, {int size = 2048}) =>
    ConsultationAttachment(id: id, path: 'p/$id/$name', name: name, mimeType: mime, sizeBytes: size);

void main() {
  late FakeDownloader d;
  late AttachmentDownloads saves;
  var granted = true;

  setUp(() {
    consultationAttachments = FakeStore();
    d = FakeDownloader();
    granted = true;
    // Không để timer tự hỏi: test gọi poll() bằng tay.
    saves = AttachmentDownloads(downloader: d, requestStorage: () async => granted, pollEvery: const Duration(hours: 1));
    attachmentDownloads = saves;
  });

  group('tracker', () {
    test('saves the signed file into the folder of its kind and follows its progress to done', () async {
      final v = _att('v1', 'ho.mp4', 'video/mp4');
      await saves.save(v);
      expect(d.enqueued.single, ('https://cdn.test/p/v1/ho.mp4', 'ho.mp4', 'video/mp4', 'video'));
      expect(saves.of('v1')!.state, SaveState.saving);
      expect(saves.of('v1')!.fraction, isNull);

      d.rows[1] = const DownloadRow(1, 'running', downloaded: 512, total: 2048);
      await saves.poll();
      expect(saves.of('v1')!.fraction, .25);

      d.rows[1] = const DownloadRow(1, 'paused', downloaded: 1024, total: 2048);
      await saves.poll();
      expect(saves.of('v1')!.state, SaveState.waitingForNetwork);
      expect(saves.of('v1')!.active, true);

      d.rows[1] = const DownloadRow(1, 'done', downloaded: 2048, total: 2048);
      await saves.poll();
      expect(saves.of('v1')!.state, SaveState.saved);
      await saves.poll(); // không còn gì đang tải: timer dừng
      expect(savedFolder(AttachmentKind.video), 'Movies/DrFamilyOi');
    });

    test('a failed save can be started again', () async {
      final a = _att('a1', 'anh.jpg', 'image/jpeg');
      await saves.save(a);
      d.rows[1] = const DownloadRow(1, 'failed');
      await saves.poll();
      expect(saves.of('a1')!.state, SaveState.failed);
      await saves.save(a);
      expect(d.enqueued.length, 2);
      expect(saves.of('a1')!.state, SaveState.saving);
      await saves.cancel(a);
      await saves.poll();
    });

    test('saving twice while running enqueues once', () async {
      final a = _att('a1', 'anh.jpg', 'image/jpeg');
      await saves.save(a);
      await saves.save(a);
      expect(d.enqueued.length, 1);
      await saves.cancel(a);
      expect(d.cancelled, [1]);
      expect(saves.of('a1'), isNull);
      await saves.poll();
    });

    test('cancelled from the notification: the download disappears and the tile resets', () async {
      await saves.save(_att('a1', 'anh.jpg', 'image/jpeg'));
      d.rows.clear();
      await saves.poll();
      expect(saves.of('a1'), isNull);
      await saves.poll();
    });

    test('no storage permission on old Android: nothing is enqueued', () async {
      d.needsPermission = true;
      granted = false;
      await saves.save(_att('a1', 'anh.jpg', 'image/jpeg'));
      expect(d.enqueued, isEmpty);
      expect(saves.of('a1'), isNull);
    });

    test('DownloadManager unavailable: the tile shows the failure', () async {
      d.failEnqueue = true;
      await saves.save(_att('a1', 'anh.jpg', 'image/jpeg'));
      expect(saves.of('a1')!.state, SaveState.failed);
    });
  });

  group('chat bubble', () {
    ConsultationChatItem saved(List<ConsultationAttachment> files) {
      final m = ConsultationMessage(
        id: 'm1', sessionId: f.session, senderId: 'p', messageType: 'ATTACHMENT', content: '',
        sequence: '1', createdAt: DateTime.utc(2026, 10, 30), attachments: files,
      );
      return ConsultationChatItem('m1', f.session, 'p', '', delivery: ConsultationDelivery.saved, message: m);
    }

    Future<void> pumpBubble(WidgetTester tester, List<ConsultationAttachment> files) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(body: ConsultationMessageBubble(item: saved(files), own: false, onRetry: () {}))));
      await tester.pump();
    }

    Future<void> openSheet(WidgetTester tester, String id) async {
      await tester.longPress(find.byKey(ValueKey('attachment-$id')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    Future<void> confirmPublicSave(WidgetTester tester) async {
      await tester.tap(find.byKey(const ValueKey('attachment-save')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Lưu tệp y tế ra bộ nhớ công khai?'), findsOneWidget);
      await tester.tap(find.text('Vẫn lưu'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('long-press an image, save it, and watch the bar on the tile until the ✓', (tester) async {
      await pumpBubble(tester, [_att('a1', 'anh.jpg', 'image/jpeg'), _att('v1', 'ho.mp4', 'video/mp4')]);
      await openSheet(tester, 'a1');
      expect(find.text('Vào Pictures/DrFamilyOi'), findsOneWidget);
      await confirmPublicSave(tester);
      expect(d.enqueued.single.$4, 'image');
      expect(find.byKey(const ValueKey('save-progress-a1')), findsOneWidget);
      expect(find.byKey(const ValueKey('save-progress-v1')), findsNothing);

      d.rows[1] = const DownloadRow(1, 'running', downloaded: 1024, total: 2048);
      await saves.poll();
      await tester.pump();
      expect(find.text('50%'), findsOneWidget);

      d.rows[1] = const DownloadRow(1, 'done', downloaded: 2048, total: 2048);
      await saves.poll();
      await tester.pump();
      expect(find.byKey(const ValueKey('save-progress-a1')), findsNothing);
      expect(find.byKey(const ValueKey('save-done-a1')), findsOneWidget);
      await saves.poll();
    });

    testWidgets('cancelling the public-storage warning does not enqueue download', (tester) async {
      await pumpBubble(tester, [_att('a1', 'anh.jpg', 'image/jpeg')]);
      await openSheet(tester, 'a1');
      await tester.tap(find.byKey(const ValueKey('attachment-save')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Lưu tệp y tế ra bộ nhớ công khai?'), findsOneWidget);
      await tester.tap(find.text('Hủy'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(d.enqueued, isEmpty);
    });

    testWidgets('a document row shows its progress and can be cancelled from the long-press sheet', (tester) async {
      await pumpBubble(tester, [_att('d1', 'xet-nghiem.pdf', 'application/pdf')]);
      await openSheet(tester, 'd1');
      expect(find.text('Vào Download/DrFamilyOi'), findsOneWidget);
      await confirmPublicSave(tester);

      d.rows[1] = const DownloadRow(1, 'running', downloaded: 1024, total: 2048);
      await saves.poll();
      await tester.pump();
      expect(find.text('Đang lưu · 50%'), findsOneWidget);
      expect(find.byKey(const ValueKey('save-progress-d1')), findsOneWidget);

      await openSheet(tester, 'd1');
      await tester.tap(find.byKey(const ValueKey('attachment-save-cancel')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(d.cancelled, [1]);
      expect(find.byKey(const ValueKey('save-progress-d1')), findsNothing);
      expect(find.text('Tài liệu · 2 KB'), findsOneWidget);
      await saves.poll();
    });

    testWidgets('a failed save marks the tile', (tester) async {
      d.failEnqueue = true;
      await pumpBubble(tester, [_att('v1', 'ho.mp4', 'video/mp4')]);
      await openSheet(tester, 'v1');
      await confirmPublicSave(tester);
      expect(find.byKey(const ValueKey('save-failed-v1')), findsOneWidget);
    });
  });
}
