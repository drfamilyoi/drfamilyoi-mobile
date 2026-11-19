import 'support/render_fonts.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_profile_models.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_repository.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart' show appTheme;
import 'package:drfamilyoi_mobile_pharmacist/screens/consultation/pharmacist_profile_sheet.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/consultation/consultation_hub.dart';
import 'dfoi_297_test.dart' as hub;
import 'consultation_test.dart' as f;
import 'hub_fakes.dart';

Map<String, dynamic> profileJson({
  int? next,
  int count = 2,
  String feedback = 'Tư vấn rõ ràng, tận tâm.',
}) => {
  'id': f.pharmacist,
  'name': 'DS. Nguyễn Hoàng Mai',
  'bio': 'Dược sĩ chuyên hỗ trợ sử dụng thuốc an toàn.',
  'workplace': 'Nhà thuốc gia đình',
  'specialties': ['Dược lâm sàng', 'Tim mạch'],
  'languages': ['Tiếng Việt', 'English'],
  'yearsExperience': 6,
  'onDuty': true,
  'rating': count == 0 ? 0 : 4.5,
  'ratingCount': count,
  'histogram': {'5': count == 0 ? 0 : 1, '4': count == 0 ? 0 : 1},
  'reviews': count == 0
      ? []
      : [
          {
            'rating': 5,
            'feedback': feedback,
            'ratedAt': '2026-10-20T02:00:00Z',
          },
        ],
  'nextOffset': next,
};

class Profiles implements ConsultationProfileRepository {
  @override
  String? accountId = f.patient;
  Completer<PublicPharmacistProfile>? held;
  ConsultationFailure? failure;
  final calls = <int>[];
  Map<String, dynamic> value = profileJson();
  @override
  Future<PublicPharmacistProfile> profile(String id, {int offset = 0}) async {
    calls.add(offset);
    if (failure != null) throw failure!;
    return held == null
        ? PublicPharmacistProfile.fromJson(value)
        : held!.future;
  }
}

Widget app(Profiles repo, {GlobalKey? capture, double scale = 1}) =>
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: RepaintBoundary(key: capture, child: child!),
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showCustomerPharmacistProfile(
              context,
              f.pharmacist,
              repository: repo,
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
Future<void> open(
  WidgetTester t,
  Profiles repo, {
  GlobalKey? capture,
  double scale = 1,
}) async {
  await t.pumpWidget(app(repo, capture: capture, scale: scale));
  await t.tap(find.text('Open'));
  await t.pumpAndSettle();
}

Future<void> reveal(WidgetTester t, Finder target) async {
  await t.scrollUntilVisible(
    target,
    160,
    scrollable: find.byType(Scrollable).last,
    maxScrolls: 30,
  );
  await t.pumpAndSettle();
}

void main() {
  setUpAll(loadRenderFonts);
  final oldFetching = GoogleFonts.config.allowRuntimeFetching;
  GoogleFonts.config.allowRuntimeFetching = false;
  tearDownAll(() => GoogleFonts.config.allowRuntimeFetching = oldFetching);
  test(
    'profile HTTP uses authenticated pharmacist endpoint and review offset',
    () async {
      final repo = HttpConsultationRepository(
        client: MockClient((r) async {
          expect(
            r.url.path,
            '/api/v1/consultations/pharmacists/${f.pharmacist}',
          );
          expect(r.url.queryParameters['offset'], '20');
          expect(r.headers['Authorization'], 'Bearer token');
          return http.Response.bytes(
            utf8.encode(jsonEncode({'code': 0, 'data': profileJson()})),
            200,
          );
        }),
        baseUrl: Uri.parse('https://example.test'),
        identity: () => const ConsultationIdentity(f.patient, 'token'),
      );
      final p = await repo.profile(f.pharmacist, offset: 20);
      expect(p.yearsExperience, 6);
      expect(p.reviews.single.feedback, 'Tư vấn rõ ràng, tận tâm.');
    },
  );
  for (final target in ['name', 'avatar']) {
    testWidgets('hub $target opens profile immediately with skeleton', (
      t,
    ) async {
      final repo = Profiles()..held = Completer<PublicPharmacistProfile>();
      await t.pumpWidget(
        MaterialApp(
          home: S31ConsultationDirectory(
            repository: hub.HubRepository()..avatarUrl = 'https://example.invalid/avatar.png',
            profileRepository: repo,
            bookings: HubBookings(),
            eligibility: HubEligibility(),
          ),
        ),
      );
      await t.pumpAndSettle();
      final link = find.byKey(ValueKey('profile-$target-${f.pharmacist}'));
      await reveal(t, link);
      if (target == 'avatar') {
        expect(find.descendant(of: link, matching: find.byType(Image)), findsOneWidget);
      }
      await t.tap(link);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('profile-loading')), findsOneWidget);
      expect(repo.calls, [0]);
      repo.held!.complete(PublicPharmacistProfile.fromJson(profileJson()));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('profile-loading')), findsNothing);
      expect(find.text('DS. Nguyễn Hoàng Mai'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });
  }
  testWidgets(
    'profile displays public details and anonymous reviews; loads more with retry',
    (t) async {
      final repo = Profiles()..value = profileJson(next: 20);
      await open(t, repo);
      expect(find.text('DS. Nguyễn Hoàng Mai'), findsOneWidget);
      expect(find.text('4.5'), findsOneWidget);
      await reveal(t, find.text('6 năm'));
      expect(find.text('6 năm'), findsOneWidget);
      await reveal(t, find.text('Tư vấn rõ ràng, tận tâm.'));
      expect(find.text('Khách hàng ẩn danh'), findsOneWidget);
      final more = find.byKey(const ValueKey('profile-more'));
      await reveal(t, more);
      repo.failure = const ConsultationFailure(0, 0);
      await t.tap(more);
      await t.pumpAndSettle();
      expect(find.text('Tư vấn rõ ràng, tận tâm.'), findsOneWidget);
      expect(find.text('Thử lại đánh giá'), findsOneWidget);
      repo.failure = null;
      repo.value = profileJson(feedback: 'Dễ hiểu, chu đáo.');
      await reveal(t, more);
      await t.tap(more);
      await t.pumpAndSettle();
      expect(repo.calls, [0, 20, 20]);
      expect(find.text('Dễ hiểu, chu đáo.'), findsOneWidget);
      expect(more, findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'failure retries via skeleton; empty reviews show honest empty state',
    (t) async {
      final repo = Profiles()..failure = const ConsultationFailure(0, 0);
      await open(t, repo);
      expect(find.textContaining('Không thể kết nối máy chủ'), findsOneWidget);
      repo.failure = null;
      repo.held = Completer<PublicPharmacistProfile>();
      await t.tap(find.byKey(const ValueKey('profile-retry')));
      await t.pump();
      expect(find.byKey(const ValueKey('profile-loading')), findsOneWidget);
      repo.held!.complete(
        PublicPharmacistProfile.fromJson(profileJson(count: 0)),
      );
      await t.pumpAndSettle();
      await reveal(t, find.textContaining('Chưa có đánh giá.'));
      expect(find.textContaining('Chưa có đánh giá.'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('account switch and close discard old profile responses', (
    t,
  ) async {
    final repo = Profiles()..held = Completer<PublicPharmacistProfile>();
    await open(t, repo);
    repo.accountId = 'another-account';
    repo.held!.complete(PublicPharmacistProfile.fromJson(profileJson()));
    await t.pumpAndSettle();
    expect(find.text('DS. Nguyễn Hoàng Mai'), findsNothing);
    expect(find.textContaining('Phiên đăng nhập đã thay đổi'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    repo.held = Completer<PublicPharmacistProfile>();
    await open(t, repo);
    await t.tap(find.text('Đóng'));
    await t.pumpAndSettle();
    repo.held!.complete(PublicPharmacistProfile.fromJson(profileJson()));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('profile drag handle closes loading and ignores late response', (
    t,
  ) async {
    final repo = Profiles()..held = Completer<PublicPharmacistProfile>();
    await open(t, repo);
    expect(find.text('Đóng'), findsOneWidget);
    await t.drag(
      find.byKey(const ValueKey('profile-sheet-drag-handle')),
      const Offset(0, 180),
    );
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('profile-loading')), findsNothing);
    repo.held!.complete(PublicPharmacistProfile.fromJson(profileJson()));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('profile and loading layout render at 360px and 1.3 scale', (
    t,
  ) async {
    await t.runAsync(() => Directory('build').create(recursive: true));
    await t.runAsync(() async {
      final filled = FontLoader('packages/phosphoricons_flutter/PhosphorFill');
      filled.addFont(
        rootBundle.load(
          'packages/phosphoricons_flutter/lib/fonts/Phosphor-Fill.ttf',
        ),
      );
      await filled.load();
      final loader = FontLoader(
        'packages/phosphoricons_flutter/PhosphorDuotone',
      );
      loader.addFont(
        rootBundle.load(
          'packages/phosphoricons_flutter/lib/fonts/Phosphor-Duotone.ttf',
        ),
      );
      await loader.load();
    });
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final key = GlobalKey();
    final repo = Profiles()..held = Completer<PublicPharmacistProfile>();
    await open(t, repo, capture: key, scale: 1.3);
    Future<void> save(String name) async {
      expect(t.takeException(), isNull);
      final boundary =
          key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      await t.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('build/$name.png').writeAsBytes(data!.buffer.asUint8List());
        image.dispose();
      });
    }

    await save('customer-profile-skeleton');
    repo.held!.complete(PublicPharmacistProfile.fromJson(profileJson()));
    await t.pumpAndSettle();
    await save('customer-profile');
    await reveal(t, find.text('Tư vấn rõ ràng, tận tâm.'));
    await t.pumpAndSettle();
    await save('customer-profile-reviews');
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('profile sheet draws exactly one drag handle under the app theme', (t) async {
    final repo = Profiles();
    await t.pumpWidget(MaterialApp(
      theme: appTheme(),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showCustomerPharmacistProfile(context, f.pharmacist, repository: repo),
            child: const Text('Open'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    // Flutter's built-in handle is the private _DragHandle widget.
    expect(find.byWidgetPredicate((w) => w.runtimeType.toString() == '_DragHandle'), findsNothing);
    expect(find.byKey(const ValueKey('profile-sheet-drag-handle')), findsOneWidget);
  });
}
