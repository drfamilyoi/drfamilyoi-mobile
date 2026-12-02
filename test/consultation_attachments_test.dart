// DFOI-335 · Tệp đính kèm của ghi chú và chat tư vấn.
import 'dart:async';
import 'dart:convert';

import 'package:drfamilyoi_mobile_pharmacist/features/consultation/attachment_viewers.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_attachments.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_chat_controller.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_chat_widgets.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_checkout_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_repository.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_routing.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/consultation/consultation_payment_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:video_player/video_player.dart';

import 'consultation_chat_test.dart' show ChatRepo, flush;
import 'consultation_test.dart' as f show session, event;

const _pdf = PickedAttachment(path: '/tmp/a.pdf', name: 'xet-nghiem.pdf', mimeType: 'application/pdf', sizeBytes: 2048);
const _jpg = PickedAttachment(path: '/tmp/b.jpg', name: 'don-thuoc.jpg', mimeType: 'image/jpeg', sizeBytes: 4096);

class FakeStore implements ConsultationAttachmentStore {
  final uploads = <String>[];
  final links = <(String, List<String>)>[];
  final failNames = <String>{};
  bool failLink = false;
  Completer<void>? gate; // uploads wait here while set
  List<ConsultationAttachment> note = const [];
  var _n = 0;

  @override
  Future<ConsultationAttachment> upload(PickedAttachment file) async {
    uploads.add(file.name);
    if (gate != null) await gate!.future;
    if (failNames.contains(file.name)) throw const ConsultationFailure(0, 4301);
    final id = '00000000-0000-4000-8000-00000000000${++_n}';
    return ConsultationAttachment(
        id: id, path: 'u/$id/${file.name}', name: file.name, mimeType: file.mimeType, sizeBytes: file.sizeBytes);
  }

  @override
  Future<void> linkToPayment(String paymentId, List<String> ids) async {
    links.add((paymentId, List.of(ids)));
    if (failLink) throw const ConsultationFailure(0, 4302);
  }

  @override
  Future<List<ConsultationAttachment>> noteAttachments({String? sessionId, String? bookingId}) async => note;

  @override
  Future<String> signedUrl(String path) async => 'https://cdn.test/$path';
}

ConsultationChatController _chat(ChatRepo r, FakeStore s) => ConsultationChatController(r,
    sessionId: f.session, role: ConsultationRole.patient, newId: () => f.event, attachments: s);

/// Không gọi nền tảng: initialize/play/pause chỉ đổi value.
class FakeVideo extends VideoPlayerController {
  final bool fail;
  FakeVideo({this.fail = false}) : super.networkUrl(Uri.parse('https://cdn.test/v.mp4'));
  @override
  Future<void> initialize() async {
    if (fail) throw StateError('no codec');
    value = value.copyWith(
        isInitialized: true, duration: const Duration(seconds: 75), size: const Size(1280, 720));
  }

  @override
  Future<void> play() async => value = value.copyWith(isPlaying: true);
  @override
  Future<void> pause() async => value = value.copyWith(isPlaying: false);
  @override
  Future<void> seekTo(Duration position) async => value = value.copyWith(position: position);
  // Lớp cha gọi nền tảng; test không có player thật để giải phóng.
  @override
  // ignore: must_call_super
  Future<void> dispose() async {}
}

void main() {
  group('acceptAttachments', () {
    test('keeps supported files and reports type, size and count limits', () {
      final r = acceptAttachments([
        (path: '/a', name: 'anh.PNG', size: 10),
        (path: '/b', name: 'virus.exe', size: 10),
        (path: '/c', name: 'phim.mp4', size: maxAttachmentBytes + 1),
        (path: '/d', name: 'toa.pdf', size: 10),
      ], already: 3);
      expect(r.files.map((e) => (e.name, e.mimeType)), [('anh.PNG', 'image/png'), ('toa.pdf', 'application/pdf')]);
      expect(r.error, isNotNull);

      final full = acceptAttachments([(path: '/a', name: 'a.jpg', size: 1), (path: '/b', name: 'b.jpg', size: 1)],
          already: maxAttachmentFiles - 1);
      expect(full.files.length, 1);
      expect(full.error, 'Mỗi lần gửi tối đa $maxAttachmentFiles tệp.');
    });

    test('a file name can never escape its storage folder', () {
      final sanitized = safeAttachmentName('../../x/y.pdf');
      expect(sanitized, '____x_y.pdf');
      expect(sanitized.contains('..'), false);
      final long = safeAttachmentName('${'a' * 300}.docx');
      expect(long.length, 200);
      expect(long.endsWith('.docx'), true);
    });
  });

  test('messages parse attachments and default to none', () {
    final m = ConsultationMessage.fromJson({
      'id': 'm', 'sessionId': 's', 'senderId': 'u', 'messageType': 'ATTACHMENT', 'content': '',
      'sequence': '3', 'createdAt': '2026-10-30T01:00:00Z',
      'attachments': [
        {'id': 'a', 'path': 'u/a/x.pdf', 'name': 'x.pdf', 'mimeType': 'application/pdf', 'sizeBytes': 12}
      ],
    });
    expect(m.attachments.single.kind, AttachmentKind.document);
    final old = ConsultationMessage.fromJson({
      'id': 'm', 'sessionId': 's', 'senderId': 'u', 'messageType': 'TEXT', 'content': 'hi',
      'sequence': '1', 'createdAt': '2026-10-30T01:00:00Z',
    });
    expect(old.attachments, isEmpty);
  });

  group('HTTP sendMessage', () {
    late List<Map<String, dynamic>> bodies;
    late HttpConsultationRepository repo;
    setUp(() {
      bodies = [];
      repo = HttpConsultationRepository(
        client: MockClient((req) async {
          bodies.add(jsonDecode(req.body) as Map<String, dynamic>);
          return http.Response('{}', 500);
        }),
        baseUrl: Uri.parse('https://be.test'),
        identity: () => const ConsultationIdentity('u1', 'tok'),
      );
    });

    test('files make an ATTACHMENT message whose caption may be empty', () async {
      await expectLater(
          repo.sendMessage(f.session, f.event, '', attachmentIds: ['00000000-0000-4000-8000-000000000001']),
          throwsA(isA<ConsultationFailure>()));
      expect(bodies.single['messageType'], 'ATTACHMENT');
      expect(bodies.single['attachmentIds'], ['00000000-0000-4000-8000-000000000001']);
      expect(bodies.single['content'], '');
    });

    test('an empty text message without files never reaches the server', () async {
      await expectLater(repo.sendMessage(f.session, f.event, '  '), throwsA(isA<ConsultationFailure>()));
      expect(bodies, isEmpty);
    });
  });

  group('chat controller', () {
    test('uploads every file first, then posts the ids with an empty caption', () async {
      final r = ChatRepo(), s = FakeStore(), c = _chat(r, s);
      await c.refresh();
      c.addFiles([_pdf, _jpg]);
      expect(c.hasDraft, true);
      await c.send();
      await flush();
      expect(s.uploads, ['xet-nghiem.pdf', 'don-thuoc.jpg']);
      expect(r.sends.single.$3, '');
      expect(r.sentAttachments.single.length, 2);
      expect(c.draftFiles, isEmpty);
      expect(c.items.single.delivery, ConsultationDelivery.saved);
    });

    test('a failed upload never posts; retry uploads only what is missing and keeps the ids', () async {
      final r = ChatRepo(), s = FakeStore()..failNames.add('don-thuoc.jpg'), c = _chat(r, s);
      await c.refresh();
      c.addFiles([_pdf, _jpg]);
      c.setDraft('Toa của tôi');
      await c.send();
      await flush();
      final item = c.items.single;
      expect(item.delivery, ConsultationDelivery.failed);
      expect(item.failure?.code, 4301);
      expect(r.sends, isEmpty);

      s.failNames.clear();
      await c.retry(item.id);
      await flush();
      expect(s.uploads, ['xet-nghiem.pdf', 'don-thuoc.jpg', 'don-thuoc.jpg']);
      expect(r.sends.single.$3, 'Toa của tôi');
      expect(r.sentAttachments.single, item.uploadedIds);
    });

    test('at most five files per message', () async {
      final r = ChatRepo(), c = _chat(r, FakeStore());
      await c.refresh();
      c.addFiles(List.filled(7, _jpg));
      expect(c.draftFiles.length, maxAttachmentFiles);
    });
  });

  testWidgets('a bubble shows saved attachments and hides an empty caption', (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    consultationAttachments = FakeStore();
    final message = ConsultationMessage(
      id: 'm1', sessionId: f.session, senderId: 'p', messageType: 'ATTACHMENT', content: '',
      sequence: '1', createdAt: DateTime.utc(2026, 10, 30),
      attachments: const [
        ConsultationAttachment(id: 'a1', path: 'p/a1/ket-qua.pdf', name: 'ket-qua.pdf', mimeType: 'application/pdf', sizeBytes: 3 * 1024 * 1024),
      ],
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ConsultationMessageBubble(
          item: ConsultationChatItem('m1', f.session, 'p', '', delivery: ConsultationDelivery.saved, message: message),
          own: false,
          onRetry: () {},
        ),
      ),
    ));
    expect(find.text('ket-qua.pdf'), findsOneWidget);
    expect(find.text('Tài liệu · 3.0 MB'), findsOneWidget);
    expect(find.byType(SelectableText), findsNothing);
  });

  group('in-app viewers', () {
    ConsultationAttachment att(String id, String name, String mime) =>
        ConsultationAttachment(id: id, path: 'p/$id/$name', name: name, mimeType: mime, sizeBytes: 2048);
    ConsultationChatItem saved(List<ConsultationAttachment> files) {
      final m = ConsultationMessage(
        id: 'm1', sessionId: f.session, senderId: 'p', messageType: 'ATTACHMENT', content: '',
        sequence: '1', createdAt: DateTime.utc(2026, 10, 30), attachments: files,
      );
      return ConsultationChatItem('m1', f.session, 'p', '', delivery: ConsultationDelivery.saved, message: m);
    }

    testWidgets('tapping an image opens the photo viewer at that image among the message images', (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      consultationAttachments = FakeStore();
      final files = [
        att('a1', 'mat-truoc.jpg', 'image/jpeg'),
        att('v1', 'ho.mp4', 'video/mp4'),
        att('a2', 'mat-sau.jpg', 'image/jpeg'),
      ];
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(body: ConsultationMessageBubble(item: saved(files), own: false, onRetry: () {}))));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('attachment-a2')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(AttachmentPhotoViewer), findsOneWidget);
      expect(find.text('2/2'), findsOneWidget);
      expect(find.text('mat-sau.jpg'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('viewer-close')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(AttachmentPhotoViewer), findsNothing);
    });

    testWidgets('tapping a video opens the in-app player', (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      consultationAttachments = FakeStore();
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: ConsultationMessageBubble(
                  item: saved([att('v1', 'ho.mp4', 'video/mp4')]), own: true, onRetry: () {}))));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('attachment-v1')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(AttachmentVideoPlayer), findsOneWidget);
    });

    testWidgets('the player plays, pauses and shows the duration', (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      consultationAttachments = FakeStore();
      final video = FakeVideo();
      await tester.pumpWidget(MaterialApp(
          home: AttachmentVideoPlayer(video: att('v1', 'ho.mp4', 'video/mp4'), controllerFor: (_) => video)));
      await tester.pump();
      await tester.pump();
      expect(video.value.isPlaying, true);
      expect(find.text('01:15'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('video-play-pause')));
      await tester.pump();
      expect(video.value.isPlaying, false);
      // Đang dừng thì điều khiển không tự ẩn.
      await tester.pump(const Duration(seconds: 4));
      expect(find.byKey(const ValueKey('video-play-pause')).hitTestable(), findsOneWidget);
    });

    testWidgets('a video that cannot play offers a retry', (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      consultationAttachments = FakeStore();
      var fail = true;
      await tester.pumpWidget(MaterialApp(
          home: AttachmentVideoPlayer(
              video: att('v1', 'ho.mp4', 'video/mp4'), controllerFor: (_) => FakeVideo(fail: fail))));
      await tester.pump();
      await tester.pump();
      expect(find.text('Không phát được video.'), findsOneWidget);
      fail = false;
      await tester.tap(find.text('Thử lại'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Không phát được video.'), findsNothing);
      expect(find.text('01:15'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
    });
  });

  group('chat media tiles', () {
    Widget bubble(ConsultationChatItem item, {bool own = false}) => MaterialApp(
          home: Scaffold(body: ConsultationMessageBubble(item: item, own: own, onRetry: () {})),
        );
    ConsultationAttachment att(String id, String name, String mime) =>
        ConsultationAttachment(id: id, path: 'p/$id/$name', name: name, mimeType: mime, sizeBytes: 2048);
    ConsultationChatItem saved(List<ConsultationAttachment> files, {String sender = 'p'}) {
      final m = ConsultationMessage(
        id: 'm1', sessionId: f.session, senderId: sender, messageType: 'ATTACHMENT', content: '',
        sequence: '1', createdAt: DateTime.utc(2026, 10, 30), attachments: files,
      );
      return ConsultationChatItem('m1', f.session, sender, '', delivery: ConsultationDelivery.saved, message: m);
    }

    testWidgets('images and videos are squares for both sides; documents stay a row', (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      consultationAttachments = FakeStore();
      final files = [
        att('a1', 'don.jpg', 'image/jpeg'),
        att('a2', 'ho.mp4', 'video/mp4'),
        att('a3', 'kq.pdf', 'application/pdf'),
      ];
      for (final own in [false, true]) {
        await tester.pumpWidget(bubble(saved(files), own: own));
        await tester.pump();
        expect(tester.getSize(find.byKey(const ValueKey('attachment-a1'))), const Size(96, 96));
        expect(tester.getSize(find.byKey(const ValueKey('attachment-a2'))), const Size(96, 96));
        expect(find.byIcon(PhosphorIconsFill.playCircle), findsOneWidget);
        expect(find.text('kq.pdf'), findsOneWidget);
        expect(tester.getSize(find.byKey(const ValueKey('attachment-a3'))).height, lessThan(96));
      }
    });

    testWidgets('a single image or video is one large square', (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      consultationAttachments = FakeStore();
      await tester.pumpWidget(bubble(saved([att('a1', 'don.jpg', 'image/jpeg')])));
      await tester.pump();
      expect(tester.getSize(find.byKey(const ValueKey('attachment-a1'))), const Size(180, 180));
      await tester.pumpWidget(bubble(saved([att('a2', 'ho.mp4', 'video/mp4')])));
      await tester.pump();
      expect(tester.getSize(find.byKey(const ValueKey('attachment-a2'))), const Size(180, 180));
    });

    testWidgets('the composer shows picked files as square thumbnails with a remove button', (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      const mp4 = PickedAttachment(path: '/tmp/c.mp4', name: 'ho.mp4', mimeType: 'video/mp4', sizeBytes: 9000);
      final removed = <int>[];
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(body: ComposerAttachmentTiles(files: const [_jpg, mp4, _pdf], onRemove: removed.add))));
      for (var i = 0; i < 3; i++) {
        expect(tester.getSize(find.byKey(ValueKey('attachment-draft-$i'))), const Size(64, 64));
      }
      expect(find.descendant(of: find.byKey(const ValueKey('attachment-draft-0')), matching: find.byType(Image)),
          findsOneWidget);
      expect(find.byIcon(PhosphorIconsFill.playCircle), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('attachment-draft-2')), matching: find.text('PDF')),
          findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('attachment-draft-remove-1')));
      expect(removed, [1]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a message still sending shows its picked image and video as squares', (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      const mp4 = PickedAttachment(path: '/tmp/c.mp4', name: 'ho.mp4', mimeType: 'video/mp4', sizeBytes: 9000);
      final item = ConsultationChatItem('m2', f.session, 'u', '', files: const [_jpg, mp4, _pdf]);
      await tester.pumpWidget(bubble(item, own: true));
      await tester.pump();
      final squares = find.descendant(of: find.byType(LocalAttachmentPreview), matching: find.byType(ClipRRect));
      expect(squares, findsNWidgets(2));
      for (final e in squares.evaluate()) {
        expect(e.size, const Size(96, 96));
      }
      expect(find.byIcon(PhosphorIconsFill.playCircle), findsOneWidget);
      expect(find.textContaining('xet-nghiem.pdf'), findsOneWidget);
    });
  });

  group('payment view', () {
    const fee = ConsultationFee(feeVnd: 30000);
    const headers = {'content-type': 'application/json; charset=utf-8'};

    (ConsultationCheckoutApi, List<String>) api() {
      final calls = <String>[];
      return (
        ConsultationCheckoutApi(
          client: MockClient((req) async {
            calls.add(req.url.path);
            if (req.url.path.endsWith('/checkout')) {
              return http.Response(
                  jsonEncode({
                    'code': 0,
                    'data': {
                      'paymentId': 'pay-1', 'reference': 'DFOI1', 'amount': 30000, 'checkoutUrl': 'https://gw.test',
                      'fee': {'tier': 1, 'multiplier': 1, 'feeVnd': 30000},
                    }
                  }),
                  201,
                  headers: headers);
            }
            return http.Response(jsonEncode({'status': 'PENDING'}), 200, headers: headers);
          }),
          baseUrl: Uri.parse('https://be.test'),
          identity: () => const ConsultationIdentity('u1', 'tok'),
        ),
        calls
      );
    }

    Future<void> pay(WidgetTester tester, ConsultationPaymentView view) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      await tester.pumpWidget(MaterialApp(home: view));
      await tester.ensureVisible(find.text('Thanh toán 30.000₫'));
      await tester.pump();
      await tester.tap(find.text('Thanh toán 30.000₫'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
    }

    testWidgets('links the already uploaded files to the payment before opening the gateway', (tester) async {
      final (a, calls) = api();
      final s = FakeStore();
      final opened = <Uri>[];
      await pay(
          tester,
          ConsultationPaymentView(
              api: a,
              store: s,
              pharmacistId: 'd1',
              pharmacistName: 'DS Lan',
              fee: fee,
              topic: 'Liều',
              attachmentIds: const ['a1', 'a2'],
              openUrl: (u) async {
                opened.add(u);
                return true;
              }));
      expect(s.uploads, isEmpty);
      expect(calls.first, '/api/v1/consultations/checkout');
      expect(s.links.single.$1, 'pay-1');
      expect(s.links.single.$2, ['a1', 'a2']);
      expect(opened.single, Uri.parse('https://gw.test'));
    });

    testWidgets('a failed link never opens the gateway', (tester) async {
      final (a, _) = api();
      final s = FakeStore()..failLink = true;
      final opened = <Uri>[];
      await pay(
          tester,
          ConsultationPaymentView(
              api: a,
              store: s,
              pharmacistId: 'd1',
              pharmacistName: 'DS Lan',
              fee: fee,
              topic: 'Liều',
              attachmentIds: const ['a1'],
              openUrl: (u) async {
                opened.add(u);
                return true;
              }));
      expect(opened, isEmpty);
      expect(find.text('Chưa đính kèm được tệp vào yêu cầu. Vui lòng thử lại.'), findsOneWidget);
    });
  });

  group('note uploads on the consultation screen', () {
    test('upload starts on pick; only finished files count and failures block sending', () async {
      final s = FakeStore()..failNames.add('don-thuoc.jpg');
      final u = NoteAttachmentUploads(store: s);
      u.add([_pdf, _jpg]);
      expect(u.uploading, true);
      expect(u.blocker, 'Đang tải tệp lên, vui lòng chờ xong rồi gửi.');
      await flush();
      expect(s.uploads, ['xet-nghiem.pdf', 'don-thuoc.jpg']);
      expect(u.ids.length, 1);
      expect(u.hasFailed, true);
      expect(u.blocker, isNotNull);

      u.retry(u.items.last);
      expect(u.items.last.state, NoteUploadState.uploading);
      await flush();
      expect(u.items.last.state, NoteUploadState.failed);
      s.failNames.clear();
      u.retry(u.items.last);
      await flush();
      expect(u.blocker, isNull);
      expect(u.ids.length, 2);

      u.remove(u.items.first);
      expect(u.ids.length, 1);
    });

    testWidgets('square tiles show upload state; failed ones retry on tap', (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      final s = FakeStore()
        ..failNames.add('don-thuoc.jpg')
        ..gate = Completer<void>();
      final u = NoteAttachmentUploads(store: s)..add([_pdf, _jpg]);
      await tester.pumpWidget(
          MaterialApp(home: Scaffold(body: NoteAttachmentPicker(uploads: u, showBlocker: true))));
      expect(find.byKey(const ValueKey('note-upload-busy-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('note-upload-busy-1')), findsOneWidget);
      expect(find.text('Đang tải tệp lên, vui lòng chờ xong rồi gửi.'), findsOneWidget);
      expect(tester.getSize(find.byKey(const ValueKey('note-upload-0'))), const Size(76, 76));
      s.gate!.complete();
      s.gate = null;
      await tester.pump();
      expect(find.byKey(const ValueKey('note-upload-busy-0')), findsNothing);
      expect(find.byKey(const ValueKey('note-upload-retry-0')), findsNothing);
      expect(find.byKey(const ValueKey('note-upload-retry-1')), findsOneWidget);
      expect(find.text('Có tệp chưa tải lên được. Bấm "Thử lại" hoặc bỏ tệp đó.'), findsOneWidget);
      s.failNames.clear();
      await tester.tap(find.byKey(const ValueKey('note-upload-retry-1')));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const ValueKey('note-upload-retry-1')), findsNothing);
      expect(find.textContaining('vui lòng chờ'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('note-upload-remove-0')));
      await tester.pump();
      expect(u.items.single.file.name, 'don-thuoc.jpg');
    });

    testWidgets('image shows a thumbnail, video a play icon, a document its icon; + only while room is left',
        (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      const mp4 = PickedAttachment(path: '/tmp/c.mp4', name: 'ho.mp4', mimeType: 'video/mp4', sizeBytes: 9000);
      final u = NoteAttachmentUploads(store: FakeStore())..add([_jpg, mp4, _pdf]);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: NoteAttachmentPicker(uploads: u))));
      await tester.pump();
      expect(find.descendant(of: find.byKey(const ValueKey('note-upload-0')), matching: find.byType(Image)),
          findsOneWidget);
      final play = tester.widget<PhosphorIcon>(
          find.descendant(of: find.byKey(const ValueKey('note-upload-1')), matching: find.byType(PhosphorIcon)).first);
      expect(play.icon, PhosphorIconsFill.playCircle);
      expect(find.descendant(of: find.byKey(const ValueKey('note-upload-2')), matching: find.text('PDF')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('note-attach')), findsOneWidget);
      expect(find.text('ĐÍNH KÈM · 3/5'), findsOneWidget);
      u.add([_pdf, _pdf]);
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const ValueKey('note-attach')), findsNothing);
    });
  });
}
