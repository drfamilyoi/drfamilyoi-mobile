import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_fonts/src/google_fonts_base.dart' as fonts;
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_chat_controller.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_chat_widgets.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'consultation_chat_test.dart' show ChatRepo;
import 'consultation_test.dart' as f;
import 'dfoi_299_test.dart';

class RenderManifest implements AssetManifest {
  @override
  List<String> listAssets() => [
    'Regular',
    'Medium',
    'SemiBold',
    'Bold',
  ].map((v) => 'fonts/SourceSerif4-$v.ttf').toList();
  @override
  List<AssetMetadata>? getAssetVariants(String key) => null;
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  testWidgets(
    'render all chat states at 360x640 and 1.3x including keyboard and pharmacist bubbles',
    (t) async {
      await t.runAsync(() async {
        for (final variant in ['regular', '500', '600', '700']) {
          await (FontLoader('SourceSerif4_$variant')..addFont(
                File(
                  'build/SourceSerif4-$variant.ttf',
                ).readAsBytes().then(ByteData.sublistView),
              ))
              .load();
        }
        await (FontLoader(
              'packages/phosphoricons_flutter/PhosphorDuotone',
            )..addFont(
              rootBundle.load(
                'packages/phosphoricons_flutter/lib/fonts/Phosphor-Duotone.ttf',
              ),
            ))
            .load();
      });
      final oldManifest = fonts.assetManifest;
      fonts.assetManifest = RenderManifest();
      t.binding.defaultBinaryMessenger.setMockMessageHandler('flutter/assets', (
        message,
      ) async {
        final path = const StringCodec().decodeMessage(message)!;
        final names = {
          'Regular': 'regular',
          'Medium': '500',
          'SemiBold': '600',
          'Bold': '700',
        };
        for (final entry in names.entries) {
          if (path == 'fonts/SourceSerif4-${entry.key}.ttf') {
            return ByteData.sublistView(
              await File('build/SourceSerif4-${entry.value}.ttf').readAsBytes(),
            );
          }
        }
        final asset = File('build/unit_test_assets/$path');
        return await asset.exists()
            ? ByteData.sublistView(await asset.readAsBytes())
            : null;
      });
      addTearDown(() {
        fonts.assetManifest = oldManifest;
        t.binding.defaultBinaryMessenger.setMockMessageHandler(
          'flutter/assets',
          null,
        );
      });
      t.view.physicalSize = const Size(360, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final capture = GlobalKey();
      Future<void> shot(String name) async {
        await t.pump(const Duration(milliseconds: 200));
        final boundary =
            capture.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        await t.runAsync(() async {
          final img = await boundary.toImage(pixelRatio: 2);
          final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
          await Directory('docs/dfoi-299-render').create(recursive: true);
          await File(
            'docs/dfoi-299-render/$name.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          img.dispose();
        });
        expect(t.takeException(), isNull);
      }

      final r = ChatRepo()..value = detail();
      final api = Api();
      r.history.addAll([
        message(
          'a',
          1,
          DateTime(2026, 10, 18, 23, 59),
          text: 'Chào bạn, mình đã xem hồ sơ. Bạn uống thuốc liều bao nhiêu?',
        ),
        message(
          'b',
          2,
          today,
          own: true,
          text:
              'Tôi uống thuốc mỗi sáng. https://example.test/duong-dan-rat-dai-khong-co-khoang-trang-de-kiem-tra-xuong-dong',
        ),
      ]);
      await t.pumpWidget(app(view(r, api), capture: capture, scale: 1.3));
      await t.pumpAndSettle();
      await shot('active-empty-composer');
      await menu(t);
      await shot('active-menu');
      await tap(t, find.text('Thông tin phiên'));
      await shot('information-sheet');
      await t.drag(
        find.byType(SingleChildScrollView).last,
        const Offset(0, -250),
      );
      await t.pumpAndSettle();
      await shot('information-sheet-bottom');
      await tap(t, find.text('Đóng'));
      await finish(t);
      await shot('end-confirmation');
      await tap(t, find.text('Huỷ'));
      await t.drag(find.byType(ListView), const Offset(0, 600));
      await t.pumpAndSettle();
      await shot('opening-and-midnight');
      await t.enterText(key('message-input'), ' \n ');
      await t.pump();
      await shot('whitespace-composer');
      await t.enterText(
        key('message-input'),
        'Tôi có nên thay đổi giờ uống thuốc không?',
      );
      await t.pump();
      await shot('typed-composer');
      await t.pumpWidget(
        app(view(r, api), capture: capture, scale: 1.3, keyboard: 260),
      );
      await t.pumpAndSettle();
      await t.drag(find.byType(ListView), const Offset(0, -600));
      await t.pumpAndSettle();
      await shot('keyboard-and-scroll');
      await t.pumpWidget(app(view(r, api), capture: capture, scale: 1.3));
      await t.pumpAndSettle();
      r.heldSend = Completer();
      await t.tap(key('message-send'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await shot('sending-clock');
      r.failSend = true;
      r.heldSend!.complete();
      r.heldSend = null;
      await t.pumpAndSettle();
      await shot('retryable-failure');
      r.failSend = false;
      r.sendFailure = const ConsultationFailure(409, 4014);
      await tap(t, find.text('Chạm để gửi lại'));
      await t.ensureVisible(
        find.text('Tin nhắn này bị trùng mã và không thể gửi lại.'),
      );
      await t.pumpAndSettle();
      await shot('conflict-no-retry');
      await t.pumpWidget(const SizedBox());
      final empty = ChatRepo()..value = detail();
      await t.pumpWidget(app(view(empty, Api()), capture: capture, scale: 1.3));
      await t.pumpAndSettle();
      await shot('empty-thread');
      await t.pumpWidget(const SizedBox());
      for (final state in ['unrated', 'rated', 'unknown', 'loading']) {
        final done = ChatRepo()
          ..value = detail(
            status: ConsultationStatus.completed,
            start: today.subtract(const Duration(minutes: 27)),
            end: today,
          );
        done.history.addAll([
          message(
            'x',
            1,
            today,
            text: 'Bạn nên trao đổi với bác sĩ trước khi đổi thuốc.',
          ),
          message('y', 2, today, own: true, text: 'Cảm ơn dược sĩ ạ.'),
        ]);
        final completed = Api()
          ..value = workspace(rating: state == 'rated' ? 5 : null);
        if (state == 'unknown') {
          completed.failure = const ConsultationException(404, 'missing');
        }
        if (state == 'loading') completed.held = Completer();
        await t.pumpWidget(
          app(view(done, completed), capture: capture, scale: 1.3),
        );
        await t.pumpAndSettle();
        expect(t.getBottomRight(key('complaint')).dy, lessThanOrEqualTo(640));
        expect(t.getBottomRight(key('complaint')).dx, lessThanOrEqualTo(360));
        await shot('completed-$state');
        await t.pumpWidget(const SizedBox());
        if (state == 'loading') completed.held!.complete(workspace());
      }
      final pending = ConsultationChatItem(
        'pending',
        f.session,
        f.pharmacist,
        'Tôi đang xem lại đơn thuốc.',
      );
      final saved = ConsultationChatItem(
        'saved',
        f.session,
        f.pharmacist,
        'Uống thuốc sau bữa ăn theo chỉ định.',
        delivery: ConsultationDelivery.saved,
        message: message('saved', 1, today),
      );
      final failed = ConsultationChatItem(
        'failed',
        f.session,
        f.pharmacist,
        'Lời khuyên chưa xác nhận',
        delivery: ConsultationDelivery.failed,
      )..failure = const ConsultationFailure(0, 0);
      await t.pumpWidget(
        app(
          Scaffold(
            body: SafeArea(
              child: ListView(
                children: [
                  ConsultationMessageBubble(
                    item: saved,
                    own: true,
                    onRetry: () {},
                  ),
                  ConsultationMessageBubble(
                    item: ConsultationChatItem(
                      'peer',
                      f.session,
                      f.patient,
                      'Tôi có thể uống cùng bữa ăn không?',
                    ),
                    own: false,
                    onRetry: () {},
                  ),
                  ConsultationMessageBubble(
                    item: pending,
                    own: true,
                    onRetry: () {},
                  ),
                  ConsultationMessageBubble(
                    item: failed,
                    own: true,
                    onRetry: () {},
                  ),
                ],
              ),
            ),
          ),
          capture: capture,
          scale: 1.3,
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await shot('pharmacist-shared-bubbles');
      await t.pumpWidget(const SizedBox());
    },
  );
}
