import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:drfamilyoi_mobile_pharmacist/mode_switch.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/app.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/pharmacist_entry.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/design.dart' show back;
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/backend.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/session.dart'
    show PharmSession, PharmStage, currentSession;
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/registration.dart'
    show P03ApplicationInfo, P05PendingReview;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('khoá chế độ dược sĩ thì không còn app người dùng bên dưới',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      navigatorKey: rootNavigatorKey,
      navigatorObservers: [rootRouteObserver],
      initialRoute: 's14',
      onGenerateRoute: (s) => MaterialPageRoute(
          settings: s, builder: (_) => Text('route ${s.name}')),
    ));
    rootNavigatorKey.currentState!.pushNamed('s07');
    // Route chế độ dược sĩ không có tên.
    rootNavigatorKey.currentState!
        .push(MaterialPageRoute(builder: (_) => const Text('p06')));
    await tester.pumpAndSettle();
    expect(rootNavigatorKey.currentState!.canPop(), isTrue);

    lockPharmacistMode();
    await tester.pumpAndSettle();

    expect(rootNavigatorKey.currentState!.canPop(), isFalse,
        reason: 'back ở màn đầu chế độ dược sĩ phải đóng app, không về S14');
    expect(find.text('p06'), findsOneWidget);
  });

  testWidgets('khoá khi route trên cùng là app người dùng thì không làm gì',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      navigatorKey: rootNavigatorKey,
      navigatorObservers: [rootRouteObserver],
      initialRoute: 's14',
      onGenerateRoute: (s) => MaterialPageRoute(
          settings: s, builder: (_) => Text('route ${s.name}')),
    ));
    rootNavigatorKey.currentState!.pushNamed('s07');
    await tester.pumpAndSettle();

    lockPharmacistMode();
    await tester.pumpAndSettle();

    expect(rootNavigatorKey.currentState!.canPop(), isTrue);
  });

  testWidgets(
      'chế độ dược sĩ là route trên Navigator của DrFamilyOiApp, không thay app gốc',
      (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});

    // DrFamilyOiApp phải luôn là widget gốc — kể cả khi mở app thẳng vào chế
    // độ dược sĩ. Đây là điều bug cũ vi phạm: main.dart từng dựng thẳng
    // PharmacistApp làm widget gốc thay vì DrFamilyOiApp.
    await tester.pumpWidget(const DrFamilyOiApp());
    await tester.pump();
    expect(rootNavigatorKey.currentState!.canPop(), isFalse,
        reason: 'app người dùng mới mở, chưa có gì để pop');

    // Mở thẳng vào chế độ dược sĩ đi qua đúng enterPharmacistMode, thay cho
    // việc dựng thẳng PharmacistApp làm widget gốc như trước.
    unawaited(enterPharmacistMode(rootNavigatorKey.currentContext!, route: 'p11'));
    await tester.pump();
    // Các màn p* có animation không bao giờ dừng nên không dùng được
    // pumpAndSettle — bơm thêm một khoảng để transition đẩy route xong.
    await tester.pump(const Duration(milliseconds: 300));

    // Đây là thứ hỏng dưới bug cũ: dựng thẳng PharmacistApp làm widget gốc
    // của toàn app khiến rootNavigatorKey — được gắn vào MaterialApp của
    // DrFamilyOiApp — không còn được build ra Navigator nào cả, nên
    // rootNavigatorKey.currentState là null (test sẽ ném lỗi ngay ở dòng
    // trên, hoặc ở dòng dưới). Sau khi sửa, DrFamilyOiApp luôn là gốc và chế
    // độ dược sĩ chỉ được đẩy lên trên nó, nên root Navigator luôn có route
    // dược sĩ để pop về.
    expect(rootNavigatorKey.currentState!.canPop(), isTrue);
  });

  testWidgets(
      'splash dọn ngăn xếp xong mới đẩy chế độ dược sĩ, không thì nó bị xoá theo',
      (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(const DrFamilyOiApp());
    await tester.pump();

    // --- Thứ tự CŨ: đẩy chế độ dược sĩ ngay sau runApp(), lúc splash s01 còn
    // đứng đó với hẹn giờ 900ms chưa nổ.
    unawaited(enterPharmacistMode(rootNavigatorKey.currentContext!, route: 'p11'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(rootNavigatorKey.currentState!.canPop(), isTrue);

    // Hẹn giờ của s01 nổ: goRoot('s14') = pushNamedAndRemoveUntil((r) => false).
    rootNavigatorKey.currentState!
        .pushNamedAndRemoveUntil('s14', (r) => false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(rootNavigatorKey.currentState!.canPop(), isFalse,
        reason: 'đây là bug: chế độ dược sĩ bị goRoot() của splash xoá theo, '
            'người dùng chỉ thấy nó nháy một cái');

    // --- Thứ tự MỚI: main() để lại cờ, splash đẩy hộ sau khi đã dọn mình.
    pharmacistModePending = true;
    goHome(rootNavigatorKey.currentContext!);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(rootNavigatorKey.currentState!.canPop(), isTrue,
        reason: 'đẩy sau goRoot() thì chế độ dược sĩ sống sót');
    expect(pharmacistModePending, isFalse,
        reason: 'cờ dùng một lần, không được mở lại ở lần điều hướng sau');
  });

  testWidgets(
      'hết màn để lùi thì back() rời chế độ dược sĩ thay vì đứng im',
      (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(const DrFamilyOiApp());
    await tester.pump();

    // Đẩy một MaterialApp lồng lên trên, đúng hình dạng của chế độ dược sĩ.
    late BuildContext nestedContext;
    unawaited(Navigator.of(rootNavigatorKey.currentContext!).push(
      MaterialPageRoute(
        builder: (_) => MaterialApp(
          home: Builder(builder: (c) {
            nestedContext = c;
            return const SizedBox.shrink();
          }),
        ),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(rootNavigatorKey.currentState!.canPop(), isTrue);

    // Navigator lồng không còn gì để pop — back() phải rơi xuống navigator gốc.
    back(nestedContext);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(rootNavigatorKey.currentState!.canPop(), isFalse,
        reason: 'back() ở route đầu của app lồng phải thoát hẳn ra ngoài');
  });

  testWidgets(
      'nút back HỆ THỐNG lùi navigator lồng trước, hết mới thoát chế độ dược sĩ',
      (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(const DrFamilyOiApp());
    await tester.pump();

    // Đúng hình dạng enterPharmacistMode đẩy ra — wrapNestedSystemBack bọc
    // Navigator lồng — nhưng dựng MaterialApp lồng ngay tại đây với hai route
    // giả, không đụng tới PharmacistApp hay bất kỳ màn p* thật nào.
    final navKey = GlobalKey<NavigatorState>();
    unawaited(
        Navigator.of(rootNavigatorKey.currentContext!, rootNavigator: true)
            .push(MaterialPageRoute(
      builder: (_) => wrapNestedSystemBack(
        navigatorKey: navKey,
        child: MaterialApp(
          navigatorKey: navKey,
          // Không có dòng này, WidgetsApp của MaterialApp lồng tự nuốt
          // NavigationNotification của Navigator bên trong nó — xem chú thích
          // ở PharmacistApp trong lib/pharmacist/app.dart.
          onNavigationNotification: (_) => false,
          initialRoute: '/a',
          routes: {
            '/a': (_) => const Scaffold(body: Text('nested-a')),
            '/b': (_) => const Scaffold(body: Text('nested-b')),
          },
        ),
      ),
    )));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(rootNavigatorKey.currentState!.canPop(), isTrue,
        reason: 'chế độ dược sĩ (giả) đã được đẩy lên trên app người dùng');

    // Mô phỏng đi sâu như p11 → p14 → p16: đẩy thêm một route trong navigator
    // lồng.
    navKey.currentState!.pushNamed('/b');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('nested-b'), findsOneWidget);

    // Nút back HỆ THỐNG — khác back(context) — đúng cái WidgetsBinding gọi khi
    // bấm nút vật lý Android / vuốt cạnh.
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Phải lùi trong navigator lồng, còn nguyên trong chế độ dược sĩ (giả) —
    // đây chính là chỗ Defect 1 hỏng: không có wrapNestedSystemBack, nút back
    // hệ thống rơi thẳng vào observer của navigator gốc và pop nguyên route
    // toàn màn hình, xoá sạch cả navigator lồng dù nó còn route để lùi.
    expect(find.text('nested-a'), findsOneWidget,
        reason: 'system back phải lùi navigator lồng trước, không thoát thẳng');
    expect(rootNavigatorKey.currentState!.canPop(), isTrue,
        reason: 'vẫn còn trong chế độ dược sĩ (giả), chưa thoát');

    // Ở route đầu của app lồng — system back lần nữa phải thoát hẳn ra ngoài,
    // đúng ngữ nghĩa back() đã có.
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(rootNavigatorKey.currentState!.canPop(), isFalse,
        reason:
            'hết route trong navigator lồng thì system back phải thoát chế độ dược sĩ (giả)');
  });

  test('A2 · hồ sơ chờ duyệt mở app là vào p05, không cần hẹn', () {
    expect(opensPharmacistModeOnHome(PharmStage.pending, pending: false), isTrue);
    expect(opensPharmacistModeOnHome(PharmStage.rejected, pending: false), isFalse);
    expect(opensPharmacistModeOnHome(PharmStage.user, pending: false), isFalse);
    expect(opensPharmacistModeOnHome(PharmStage.user, pending: true), isTrue);
    expect(opensPharmacistModeOnHome(PharmStage.guest, pending: true), isFalse);
  });
  group('Back from the pharmacist application keeps the user signed in', () {
    const userId = 'test-applicant';
    String? applicationStatus;
    var signOutRequests = 0;

    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      await Supabase.initialize(
        url: 'https://example.supabase.co',
        publishableKey: 'test-key',
        authOptions: const FlutterAuthClientOptions(
          detectSessionInUri: false,
          localStorage: EmptyLocalStorage(),
        ),
        httpClient: MockClient((request) async {
          final path = request.url.path;
          if (path == '/auth/v1/logout') signOutRequests++;
          final Object payload = switch (path) {
            '/auth/v1/token' => {
              'access_token': 'test-token',
              'refresh_token': 'test-refresh-token',
              'expires_in': 3600,
              'token_type': 'bearer',
              'user': {
                'id': userId,
                'app_metadata': <String, Object>{},
                'user_metadata': {'terms_accepted_at': '2026-10-01T00:00:00Z'},
              },
            },
            '/rest/v1/users' => [
              {
                'role': 'USER',
                'full_name': 'Applicant',
                'pharmacist_applications': [
                  if (applicationStatus != null) {'status': applicationStatus},
                ],
              },
            ],
            '/rest/v1/pharmacist_applications' => [
              if (applicationStatus != null) {'status': applicationStatus},
            ],
            _ => [],
          };
          return http.Response(
            jsonEncode(payload),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      await Supabase.instance.client.auth.signInWithPassword(
        email: 'test@example.com',
        password: 'password',
      );
    });

    setUp(() {
      Backend.ready = true;
      signOutRequests = 0;
      pharmacistModePending = false;
    });
    tearDown(() {
      Backend.ready = false;
      pharmacistModePending = false;
      currentSession.value = PharmSession.sample;
    });

    Future<void> start(WidgetTester tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: rootNavigatorKey,
          navigatorObservers: [rootRouteObserver],
          initialRoute: 's02',
          onGenerateRoute: (settings) => MaterialPageRoute(
            settings: settings,
            builder: (_) => Scaffold(body: Text('route ${settings.name}')),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    void expectHome() {
      expect(rootRouteObserver.top?.settings.name, 's14');
      expect(find.text('route s14'), findsOneWidget);
      expect(find.text('route s02'), findsNothing);
      expect(pharmacistRoute, isNull);
      expect(Backend.uid, userId);
      expect(signOutRequests, 0);
    }

    for (final systemBack in [false, true]) {
      testWidgets(
        'pending review returns home with ${systemBack ? 'system Back' : 'the back button'}',
        (tester) async {
          applicationStatus = 'PENDING';
          await start(tester);
          await goHome(rootNavigatorKey.currentContext!);
          await tester.pumpAndSettle();
          expect(find.byType(P05PendingReview), findsOneWidget);
          expect(find.text('Hồ sơ đang được thẩm định'), findsOneWidget);

          if (systemBack) {
            await tester.binding.handlePopRoute();
          } else {
            await tester.tap(find.byTooltip('Quay lại'));
          }
          await tester.pumpAndSettle();
          expectHome();
        },
      );
    }

    // DFOI-482: Admin yêu cầu bổ sung → p05 "Cần bổ sung" vẫn phải về được app người dùng.
    for (final systemBack in [false, true]) {
      testWidgets(
        'changes requested returns home with ${systemBack ? 'system Back' : 'the back button'}',
        (tester) async {
          applicationStatus = 'CHANGES_REQUESTED';
          currentSession.value = const PharmSession(
            stage: PharmStage.changesRequested,
            userId: userId,
          );
          await start(tester);
          await goHome(rootNavigatorKey.currentContext!);
          await tester.pumpAndSettle();
          expect(rootRouteObserver.top?.settings.name, 's14');
          // Dòng "Hồ sơ dược sĩ" trong Hồ sơ mở p05.
          unawaited(openPharmacistModeFromUser(
              rootNavigatorKey.currentContext!,
              pharmacistEntryFor(currentSession.value.stage).route));
          await tester.pumpAndSettle();
          expect(find.text('Hồ sơ cần bổ sung'), findsOneWidget);

          if (systemBack) {
            await tester.binding.handlePopRoute();
          } else {
            await tester.tap(find.byTooltip('Quay lại'));
          }
          await tester.pumpAndSettle();
          expectHome();
        },
      );
    }

    // DFOI-482: không còn app người dùng bên dưới chế độ dược sĩ (route dưới đã bị gỡ) thì
    // back / "Về DrFamilyOi" trước đây gọi maybePop() trên Navigator gốc rỗng và đứng im.
    for (final (status, stage, title) in [
      ('CHANGES_REQUESTED', PharmStage.changesRequested, 'Hồ sơ cần bổ sung'),
      ('PENDING', PharmStage.pending, 'Hồ sơ đang được thẩm định'),
      ('REJECTED', PharmStage.rejected, 'Hồ sơ chưa được duyệt'),
    ]) {
      // Back hệ thống ở Navigator gốc rỗng đóng app (như mọi app Android); mở lại là S14.
      for (final exit in ['button', 'arrow']) {
        testWidgets('$status with nothing below: $exit returns home',
            (tester) async {
          applicationStatus = status;
          currentSession.value = PharmSession(stage: stage, userId: userId);
          await start(tester);
          unawaited(enterPharmacistMode(rootNavigatorKey.currentContext!,
              route: 'p05'));
          await tester.pumpAndSettle();
          rootNavigatorKey.currentState!.removeRouteBelow(pharmacistRoute!);
          await tester.pumpAndSettle();
          expect(rootNavigatorKey.currentState!.canPop(), isFalse);
          expect(find.text(title), findsOneWidget);

          switch (exit) {
            case 'button':
              await tester.tap(find.text('Về DrFamilyOi'));
            default:
              await tester.tap(find.byTooltip('Quay lại'));
          }
          await tester.pumpAndSettle();
          expectHome();
        });
      }
    }

    testWidgets('changes requested: resubmit form, back twice returns home',
        (tester) async {
      applicationStatus = 'CHANGES_REQUESTED';
      currentSession.value = const PharmSession(
        stage: PharmStage.changesRequested,
        userId: userId,
      );
      await start(tester);
      await goHome(rootNavigatorKey.currentContext!);
      await tester.pumpAndSettle();
      unawaited(openPharmacistModeFromUser(
          rootNavigatorKey.currentContext!, 'p05'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('p05-resubmit')));
      await tester.pumpAndSettle();
      expect(find.byType(P03ApplicationInfo), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Hồ sơ cần bổ sung'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expectHome();
    });

    testWidgets(
      'back from professional information leaves the login route behind',
      (tester) async {
        applicationStatus = null;
        currentSession.value = const PharmSession(
          stage: PharmStage.user,
          userId: userId,
        );
        await start(tester);
        unawaited(
          enterPharmacistMode(rootNavigatorKey.currentContext!, route: 'p03'),
        );
        await tester.pumpAndSettle();
        expect(find.byType(P03ApplicationInfo), findsOneWidget);

        await tester.tap(find.byTooltip('Quay lại'));
        await tester.pumpAndSettle();
        expectHome();
      },
    );

    testWidgets(
      'completed account signup returns directly to the user homepage',
      (tester) async {
        applicationStatus = null;
        final auth = Supabase.instance.client.auth;
        await tester.runAsync(() => auth.signOut(scope: SignOutScope.local));
        signOutRequests = 0;
        currentSession.value = PharmSession.guest;
        await start(tester);
        unawaited(
          enterPharmacistMode(rootNavigatorKey.currentContext!, route: 'p50'),
        );
        await tester.pumpAndSettle();

        await tester.runAsync(
          () => auth.signInWithPassword(
            email: 'test@example.com',
            password: 'password',
          ),
        );
        currentSession.value = const PharmSession(
          stage: PharmStage.user,
          userId: userId,
        );
        pharmacistNavigator!.currentState!.pushNamedAndRemoveUntil(
          'p03',
          (_) => false,
        );
        await tester.pumpAndSettle();
        expect(find.byType(P03ApplicationInfo), findsOneWidget);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expectHome();
      },
    );
  });

  testWidgets('DFOI-324 · tài khoản khác vào phiên thì gỡ chế độ dược sĩ bên dưới',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      navigatorKey: rootNavigatorKey,
      navigatorObservers: [rootRouteObserver],
      initialRoute: 's14',
      onGenerateRoute: (s) => MaterialPageRoute(
          settings: s, builder: (_) => Text('route ${s.name}')),
    ));
    final pharm = MaterialPageRoute<void>(builder: (_) => const Text('p07'));
    rootNavigatorKey.currentState!.push(pharm);
    await tester.pumpAndSettle();
    lockPharmacistMode();
    pharmacistRoute = pharm;
    rootNavigatorKey.currentState!.pushNamed('s05');
    await tester.pumpAndSettle();

    onAccountSwitched();
    await tester.pumpAndSettle();

    expect(rootNavigatorKey.currentState!.canPop(), isFalse,
        reason: 'back ở S05 không được rơi về chế độ dược sĩ của tài khoản cũ');
    expect(find.text('route s05'), findsOneWidget);
    expect(pharmacistRoute, isNull);
  });

  testWidgets('DFOI-324 · chế độ dược sĩ đang ở trên cùng thì không gỡ', (tester) async {
    await tester.pumpWidget(MaterialApp(
      navigatorKey: rootNavigatorKey,
      navigatorObservers: [rootRouteObserver],
      initialRoute: 's14',
      onGenerateRoute: (s) => MaterialPageRoute(
          settings: s, builder: (_) => Text('route ${s.name}')),
    ));
    final pharm = MaterialPageRoute<void>(builder: (_) => const Text('p07'));
    rootNavigatorKey.currentState!.push(pharm);
    await tester.pumpAndSettle();
    pharmacistRoute = pharm;

    onAccountSwitched();
    await tester.pumpAndSettle();

    expect(find.text('p07'), findsOneWidget);
    pharmacistRoute = null;
  });
}
