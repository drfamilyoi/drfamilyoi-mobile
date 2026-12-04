// Kiểm tra giao diện hai vai với nội dung thật: tên dài, thiếu thông tin, cỡ chữ lớn.
// Mỗi màn: không tràn chữ, vùng chạm ≥ 48, thao tác chính thấy được ngay khi mở
// (nằm trong khung nhìn đầu tiên). Ảnh chụp ở build/role-ui-review/ để xem bằng mắt.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_routing.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_runtime.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/plan_call_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/plan_call_inbox.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/consultation/consultation_chat_view.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/consultation/consultation_hub.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'consultation_chat_test.dart' show ChatRepo;
import 'consultation_test.dart' as f;
import 'dfoi_376_plan_quick_match_test.dart' show FakePlanCalls;
import 'hub_fakes.dart';

const _longName = 'DS. Nguyễn Thị Hoàng Bảo Ngọc Phương Thảo';

class _Directory extends f.FakeConsultations {
  @override
  Future<ConsultationPage<ConsultationPharmacist>> directory({String? afterId}) async => ConsultationPage(
        const [
          ConsultationPharmacist(
            id: f.pharmacist,
            name: _longName,
            specialties: ['Dược lâm sàng', 'Nhi khoa', 'Tim mạch và huyết áp'],
            rating: 4.8,
            ratingCount: 1284,
            yearsExperience: 12,
            pharmacyName: 'Nhà thuốc Bệnh viện Đa khoa Tâm Anh chi nhánh Quận Bình Thạnh',
            onDuty: true,
            fee: ConsultationFee(feeVnd: 45000),
          ),
          // Thiếu gần hết: không chuyên môn, kinh nghiệm, nhà thuốc, đánh giá, giá.
          ConsultationPharmacist(
            id: f.event,
            name: 'DS Lan',
            specialties: [],
            rating: 0,
            ratingCount: 0,
            onDuty: true,
          ),
        ],
        null,
        f.now,
      );
}

Future<void> _loadFonts() async {
  Future<ByteData> file(String path) async => ByteData.sublistView(await File(path).readAsBytes());
  final vietnam = FontLoader('Be Vietnam Pro');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    vietnam.addFont(file('assets/fonts/be_vietnam_pro/BeVietnamPro-$w.ttf'));
  }
  await vietnam.load();
  for (final (family, asset) in [
    ('packages/phosphoricons_flutter/PhosphorRegular', 'Phosphor'),
    ('packages/phosphoricons_flutter/PhosphorFill', 'Phosphor-Fill'),
    ('packages/phosphoricons_flutter/PhosphorBold', 'Phosphor-Bold'),
    ('packages/phosphoricons_flutter/PhosphorDuotone', 'Phosphor-Duotone'),
  ]) {
    await (FontLoader(family)..addFont(rootBundle.load('packages/phosphoricons_flutter/lib/fonts/$asset.ttf'))).load();
  }
}

const _scales = [1.0, 1.3, 2.0];
const _view = Size(360, 780);

Widget _scaled(double scale, Widget child) => Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: child,
      ),
    );

Future<void> _shot(WidgetTester t, GlobalKey key, String name) async {
  await t.pump(const Duration(milliseconds: 200));
  final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await t.runAsync(() async {
    final img = await boundary.toImage(pixelRatio: 1.5);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    await Directory('build/role-ui-review').create(recursive: true);
    await File('build/role-ui-review/$name.png').writeAsBytes(data!.buffer.asUint8List());
    img.dispose();
  });
}

void _touchTarget(WidgetTester t, Finder finder) {
  final size = t.getSize(finder);
  expect(size.height, greaterThanOrEqualTo(48), reason: '$finder cao ${size.height}');
  expect(size.width, greaterThanOrEqualTo(48), reason: '$finder rộng ${size.width}');
}

void _firstScreen(WidgetTester t, Finder finder) {
  final rect = t.getRect(finder);
  expect(rect.top, greaterThanOrEqualTo(0));
  expect(rect.bottom, lessThanOrEqualTo(_view.height), reason: '$finder phải thấy ngay khi mở màn');
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await _loadFonts();
  });

  void sized(WidgetTester t) {
    t.view.physicalSize = _view;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
  }

  test('chữ trên nền gradient của hai vai đạt WCAG AA (4.5:1)', () {
    double ratio(Color a, Color b) {
      final la = a.computeLuminance(), lb = b.computeLuminance();
      return ((la > lb ? la : lb) + .05) / ((la > lb ? lb : la) + .05);
    }

    for (final role in [RolePalette.user, RolePalette.pharmacist]) {
      final backgrounds = [Colors.white, role.ground, role.washFrom, role.washTo, role.tint];
      for (final text in [T.ink, T.n800, T.n700, T.n600, T.amber, T.red, role.primaryHover]) {
        for (final bg in backgrounds) {
          expect(ratio(text, bg), greaterThanOrEqualTo(4.5), reason: '$text trên $bg');
        }
      }
      // Chữ trắng trên nút chính.
      expect(ratio(Colors.white, role.primary), greaterThanOrEqualTo(4.5));
    }
  });

  for (final scale in _scales) {
    testWidgets('người dùng S31: tên dài, thiếu thông tin, cỡ chữ $scale', (t) async {
      sized(t);
      SharedPreferences.setMockInitialValues({}); // mặc định: lưới
      final capture = GlobalKey();
      await t.pumpWidget(MaterialApp(
        theme: appTheme(),
        navigatorObservers: [consultationRouteObserver],
        builder: (context, child) => RepaintBoundary(key: capture, child: _scaled(scale, child!)),
        home: S31ConsultationDirectory(
          repository: _Directory(),
          bookings: HubBookings(),
          eligibility: HubEligibility(),
        ),
      ));
      await t.pumpAndSettle();
      // Thao tác chính của màn (tư vấn ngay với dược sĩ đang trực) thấy được ngay khi mở.
      _firstScreen(t, find.byKey(const ValueKey('hub-quick-match')));
      _touchTarget(t, find.byKey(const ValueKey('hub-quick-match')));
      await _shot(t, capture, 's31-open-$scale');
      final down = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first;
      await t.scrollUntilVisible(find.byKey(const ValueKey('profile-name-${f.pharmacist}')), 120, scrollable: down);
      expect(find.text(_longName), findsOneWidget);
      await _shot(t, capture, 's31-card-$scale');
      for (final id in [f.pharmacist, f.event]) {
        final message = find.byKey(ValueKey('message-$id'));
        final book = find.byKey(ValueKey('book-$id'));
        await t.scrollUntilVisible(book, 120, scrollable: down);
        await t.pumpAndSettle();
        expect(message, findsOneWidget);
        _touchTarget(t, message);
        _touchTarget(t, book);
        // Nút chính đứng trên nút phụ.
        expect(t.getRect(message).bottom, lessThanOrEqualTo(t.getRect(book).top));
      }
      // Chuyên môn không xác minh được: mọi thẻ cùng một dòng cố định, không lộ chuyên môn đã khai.
      expect(find.text('Dược sĩ tư vấn'), findsWidgets); // cỡ chữ lớn: thẻ đầu đã cuộn khỏi danh sách lười
      expect(find.textContaining('Nhi khoa'), findsNothing);
      expect(find.text('Chưa cập nhật kinh nghiệm'), findsOneWidget);
      expect(find.text('Chưa có giá tư vấn'), findsOneWidget);
      expect(t.takeException(), isNull);
      await _shot(t, capture, 's31-$scale');
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('người dùng S31 dạng danh sách: chọn được, nhớ lựa chọn, cỡ chữ $scale', (t) async {
      sized(t);
      SharedPreferences.setMockInitialValues({});
      final capture = GlobalKey();
      Widget app() => MaterialApp(
            theme: appTheme(),
            navigatorObservers: [consultationRouteObserver],
            builder: (context, child) => RepaintBoundary(key: capture, child: _scaled(scale, child!)),
            home: S31ConsultationDirectory(
              repository: _Directory(),
              bookings: HubBookings(),
              eligibility: HubEligibility(),
            ),
          );
      await t.pumpWidget(app());
      await t.pumpAndSettle();
      final down = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first;
      final toList = find.byKey(const ValueKey('directory-layout-list'));
      final toGrid = find.byKey(const ValueKey('directory-layout-grid'));
      await t.scrollUntilVisible(toList, 120, scrollable: down);
      await t.pumpAndSettle();
      _touchTarget(t, toList);
      _touchTarget(t, toGrid);
      // Mặc định là lưới: hai thẻ đứng cạnh nhau khi đủ chỗ.
      final cardB = find.byKey(const ValueKey('pharmacist-${f.event}'));
      await t.tap(toList);
      await t.pumpAndSettle();
      expect(t.widget<IconButton>(toList).isSelected, isTrue);
      expect((await SharedPreferences.getInstance()).getString('pharmacist_directory_layout_v1'), 'list');
      await t.scrollUntilVisible(find.byKey(const ValueKey('profile-name-${f.pharmacist}')), 120, scrollable: down);
      await t.pumpAndSettle();
      expect(find.text(_longName), findsOneWidget);
      await _shot(t, capture, 's31-list-$scale');
      for (final id in [f.pharmacist, f.event]) {
        final message = find.byKey(ValueKey('message-$id'));
        final book = find.byKey(ValueKey('book-$id'));
        await t.scrollUntilVisible(book, 120, scrollable: down);
        await t.pumpAndSettle();
        _touchTarget(t, message);
        _touchTarget(t, book);
        if (scale <= 1.3) {
          // "Gọi ngay" và "Nhắn ngay" cùng hàng (gọi bên trái), "Đặt lịch" ở hàng dưới.
          final call = find.byKey(ValueKey('call-$id'));
          if (call.evaluate().isNotEmpty) {
            expect(t.getRect(call).right, lessThanOrEqualTo(t.getRect(message).left));
          }
          expect(t.getRect(message).bottom, lessThanOrEqualTo(t.getRect(book).top));
        } else {
          expect(t.getRect(message).bottom, lessThanOrEqualTo(t.getRect(book).top));
        }
      }
      // Dạng danh sách: mỗi thẻ chiếm cả hàng (lưới ở 360px là hai cột).
      expect(t.getSize(cardB).width, greaterThan(_view.width * .8));
      expect(find.text('Chưa nhận tư vấn ngay, đặt lịch trước'), findsOneWidget);
      // Cuộn hết danh sách: tiêu đề + bộ lọc vẫn ghim dưới Masthead (cỡ chữ lớn thì không ghim).
      await t.drag(down, const Offset(0, -2400));
      await t.pumpAndSettle();
      if (scale <= 1.3) {
        expect(find.text('Danh sách dược sĩ').hitTestable(), findsOneWidget);
        expect(toGrid.hitTestable(), findsOneWidget);
        expect(t.getRect(find.byKey(const ValueKey('directory-header'))).top, lessThan(_view.height * .25));
        await _shot(t, capture, 's31-pinned-$scale');
      }
      expect(t.takeException(), isNull);
      // Mở lại màn: vẫn là danh sách.
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(app());
      await t.pumpAndSettle();
      await t.scrollUntilVisible(toList, 120, scrollable: down);
      expect(t.widget<IconButton>(toList).isSelected, isTrue);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('người dùng chat: tên + chủ đề dài, "Gọi dược sĩ" thấy ngay, cỡ chữ $scale', (t) async {
      sized(t);
      final capture = GlobalKey();
      final session = ConsultationSession.fromJson({
        ...f.sessionJson(),
        'status': 'ACTIVE',
        'pharmacistName': _longName,
        'topic': 'Tương tác giữa Warfarin, Aspirin và thực phẩm giàu vitamin K trong bữa tối',
      });
      final detail = ConsultationDetail(session, f.now);
      await t.pumpWidget(MaterialApp(
        theme: appTheme(),
        builder: (context, child) => RepaintBoundary(key: capture, child: _scaled(scale, child!)),
        home: PatientConsultationChatView(
          destination: ConsultationDestination(ConsultationRole.patient, ConsultationDestinationKind.chat, detail),
          repository: ChatRepo()..value = detail,
          callPermissions: (_) async => false,
        ),
      ));
      await t.pumpAndSettle();
      final call = find.byKey(const ValueKey('consultation-voice-call'));
      expect(find.descendant(of: call, matching: find.text('Gọi dược sĩ')), findsOneWidget);
      _touchTarget(t, call);
      _touchTarget(t, find.byKey(const ValueKey('consultation-video-call')));
      _touchTarget(t, find.byKey(const ValueKey('consultation-end')));
      _firstScreen(t, call);
      expect(t.getRect(call).top, lessThan(_view.height / 3), reason: 'nút gọi nằm ở đầu màn');
      _firstScreen(t, find.byKey(const ValueKey('consultation-message-input')));
      expect(t.takeException(), isNull);
      await _shot(t, capture, 'chat-$scale');
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('dược sĩ ca chờ + tóm tắt: thiếu chủ đề, câu hỏi, hồ sơ; cỡ chữ $scale', (t) async {
      sized(t);
      final capture = GlobalKey();
      final api = FakePlanCalls()
        ..items = const [
          PlanCallPendingItem(id: 'a', patientName: 'Trần Thị Thu Hương', waitingSeconds: 754,
              topic: 'Uống thuốc huyết áp chung với thuốc cảm cúm có sao không?',
              requestNote: 'Mẹ tôi 72 tuổi đang uống Amlodipin 5mg mỗi sáng, hôm nay bị cảm, sốt nhẹ, '
                  'muốn uống thêm Panadol Extra và thuốc ho. Có cần cách giờ không?',
              attachmentCount: 2,
              declarations: RequestDeclarations(requesterName: 'Nguyễn Văn An',
                  allergies: 'Penicillin', medications: 'Amlodipin 5mg')),
          PlanCallPendingItem(id: 'b', patientName: _longName, waitingSeconds: 5, free: true),
        ];
      await t.pumpWidget(MaterialApp(
        theme: appTheme(role: RolePalette.pharmacist),
        builder: (context, child) => RepaintBoundary(key: capture, child: _scaled(scale, child!)),
        home: Scaffold(
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: PlanCallInbox(api: api, active: true, onAccepted: (_) async {}),
            ),
          ),
        ),
      ));
      await t.pump();
      expect(find.text('Chưa nêu chủ đề'), findsOneWidget);
      expect(find.text('Chưa có câu hỏi chi tiết'), findsOneWidget);
      _touchTarget(t, find.byKey(const ValueKey('plan-detail-a')));
      if (scale <= 1.3) _firstScreen(t, find.byKey(const ValueKey('plan-detail-a')));
      expect(t.takeException(), isNull);
      await _shot(t, capture, 'p15-list-$scale');

      for (final id in ['a', 'b']) {
        await t.ensureVisible(find.byKey(ValueKey('plan-detail-$id')));
        await t.pumpAndSettle();
        await t.tap(find.byKey(ValueKey('plan-detail-$id')));
        await t.pumpAndSettle();
        final accept = find.byKey(ValueKey('plan-accept-$id'));
        _touchTarget(t, accept);
        _touchTarget(t, find.byKey(ValueKey('plan-reject-$id')));
        // "Nhận tư vấn" ghim ở chân bảng: thấy ngay, không phải cuộn.
        _firstScreen(t, accept);
        expect(t.takeException(), isNull);
        await _shot(t, capture, 'p15-summary-$id-$scale');
        if (id == 'a') {
          expect(find.text('Hỏi hộ bởi Nguyễn Văn An'), findsNWidgets(2));
          expect(find.text('Chưa khai báo'), findsOneWidget, reason: 'chỉ bệnh nền thiếu');
        } else {
          expect(find.text('Chưa khai báo'), findsNWidgets(3));
        }
        await t.tap(find.byTooltip('Đóng'));
        await t.pumpAndSettle();
      }
      expect(api.calls, isNot(contains('accept a')));
      await t.pumpWidget(const SizedBox());
    });
  }
}
