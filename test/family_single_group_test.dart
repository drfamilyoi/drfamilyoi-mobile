import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/auth/auth_service.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/family/family_service.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/rx/medication_tasks.dart' show TodayDose;
import 'package:drfamilyoi_mobile_pharmacist/data/models/family_relationships_model.dart';
import 'package:drfamilyoi_mobile_pharmacist/data/models/users_model.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart' show SecondaryButton;
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_profile.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_extra.dart';

final emptyMembers = <(FamilyRelationshipsModel, UsersModel)>[];
List<dynamic> hosted(int count) => [emptyMembers, null, null,
  [FamilyGroup('g', 'Current family', false, 6, count)]];
Map<String, dynamic> joined() => {'caregiver': UsersModel(id:'h',email:'h@test',fullName:'Host'),
  'members':emptyMembers,'capacity':6,'groupId':'g','groupName':'Joined family'};

void main() {
  setUpAll(() { GoogleFonts.config.allowRuntimeFetching = false; });

  test('stable machine errors have the approved copy', () {
    expect(authErrorText(const PostgrestException(message:'ALREADY_IN_GROUP')),alreadyInGroupText);
    expect(authErrorText(const PostgrestException(message:'GROUP_FULL')),groupFullText);
    expect(authErrorText(const PostgrestException(message:'INVITE_INVALID')),contains('thu hồi'));
    expect(() => ensureFamilyAccount('previous-account'),throwsStateError);
  });

  testWidgets('host sees six total and full invite is disabled; no second create', (t) async {
    await t.pumpWidget(MaterialApp(home:S11(load:() async=>hosted(6))));
    await t.pumpAndSettle();
    expect(find.textContaining('6/6 thành viên'),findsOneWidget);
    expect(find.text(groupFullText),findsOneWidget);
    expect(find.text('+ Nhóm mới'),findsNothing);
    expect(find.text('Tạo nhóm mới'),findsNothing);
    expect(find.byTooltip('Quản lý nhóm'),findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('member has no create action and uses server capacity', (t) async {
    await t.pumpWidget(MaterialApp(home:S11(load:() async=>[emptyMembers,joined(),null,<FamilyGroup>[]])));
    await t.pumpAndSettle();
    expect(find.textContaining('1/6 thành viên'),findsOneWidget);
    expect(find.text('Tạo nhóm mới'),findsNothing);
    expect(find.text('Mời thành viên'),findsNothing);
    expect(find.byTooltip('Mời thành viên'),findsNothing);
    expect(find.byTooltip('Quản lý nhóm'),findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('loading and failed reads never expose create', (t) async {
    final held=Completer<List<dynamic>>();
    await t.pumpWidget(MaterialApp(home:S11(load:()=>held.future)));
    await t.pump();
    expect(find.text('Tạo nhóm mới'),findsNothing);
    held.completeError(Exception('offline'));
    await t.pumpAndSettle();
    expect(find.text('Tạo nhóm mới'),findsNothing);
    expect(find.text('Thử lại'),findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a late previous response cannot replace refreshed membership', (t) async {
    final old=Completer<List<dynamic>>(); var calls=0;
    await t.pumpWidget(MaterialApp(home:S11(load:()=>calls++==0 ? old.future : Future.value(hosted(2)))));
    await t.pump();
    final refresh=t.widget<RefreshIndicator>(find.byType(RefreshIndicator)).onRefresh();
    await t.pumpAndSettle(); await refresh;
    old.complete([emptyMembers,null,null,<FamilyGroup>[]]);
    await t.pumpAndSettle();
    expect(find.text('Current family'),findsWidgets);
    expect(find.text('Tạo nhóm mới'),findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('host management offers disband with preservation copy and no leave', (t) async {
    await t.pumpWidget(MaterialApp(home:S52(load:() async=>[...hosted(1),30])));
    await t.pumpAndSettle();
    expect(find.text('Giải tán nhóm'),findsOneWidget);
    expect(find.text('Rời nhóm'),findsNothing);
    expect(find.textContaining('Tài khoản và dữ liệu sức khỏe'),findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('member management offers immediate confirmed leave', (t) async {
    await t.pumpWidget(MaterialApp(home:S52(load:() async=>[emptyMembers,joined(),null,<FamilyGroup>[],null])));
    await t.pumpAndSettle();
    expect(find.widgetWithText(SecondaryButton,'Rời nhóm'),findsOneWidget);
    expect(find.textContaining('hiệu lực ngay'),findsOneWidget);
    expect(find.text('Giải tán nhóm'),findsNothing);
    expect(find.text('Gửi yêu cầu rời nhóm'),findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('only the host gets the invite button', (t) async {
    await t.pumpWidget(MaterialApp(home:S11(load:() async=>hosted(2), loadToday:() async=>const [])));
    await t.pumpAndSettle();
    expect(find.byTooltip('Mời thành viên'),findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  test('members group by section: presets first, custom next, unsectioned last', () {
    final grouped = groupBySection(['a','b','c','d','e'],
        (m) => const {'a':'Trẻ em','b':null,'c':'Nhà nội','d':'Nhà chú Tư','e':'Nhà nội'}[m]);
    expect(grouped.map((g) => g.$1).toList(), ['Nhà nội','Trẻ em','Nhà chú Tư',memberSectionDefault]);
    expect(grouped.first.$2, ['c','e']);
    expect(groupBySection(['a','b'], (_) => null).single.$1, memberSectionDefault);
  });

  (FamilyRelationshipsModel, UsersModel) member(String id, String name, String? section) {
    final rel = FamilyRelationshipsModel(id:'r$id', patientId:id, relationship:'Con');
    memberSection[rel] = section;
    return (rel, UsersModel(id:id, email:'$id@test', fullName:name));
  }

  testWidgets('host sees one member row per person and a partial daily summary', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(350, 740);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final members = [
      member('1', 'An', 'Trẻ em'),
      member('2', 'Bình', 'Trẻ em'),
      member('3', 'Chi', null),
    ];
    for (final (relationship, _) in members) {
      memberGroup[relationship] = 'g';
    }
    memberLocked[members[1].$1] = true;
    const taken = TodayDose(
      scheduleId: 'schedule', date: '2026-11-18', time: '08:00', name: 'Thuốc mẫu', status: 'TAKEN',
    );
    await tester.pumpWidget(MaterialApp(
      home: S11(
        load: () async => [members, null, null, [FamilyGroup('g', 'Nhà của tôi', false, 6, 4)]],
        loadToday: () async => const [
          (id: 'owner', name: 'Bạn', relationship: 'Bạn', locked: false, doses: <TodayDose>[], avatarUrl: null),
          (id: '1', name: 'An', relationship: 'Con', locked: false, doses: [taken], avatarUrl: null),
          (id: '2', name: 'Bình', relationship: 'Con', locked: true, doses: null, avatarUrl: null),
          (id: '3', name: 'Chi', relationship: 'Con', locked: false, doses: null, avatarUrl: null),
        ],
      ),
      routes: {'s13': (context) => Scaffold(
        body: Text('Hồ sơ ${(ModalRoute.of(context)!.settings.arguments as Map)['name']}'),
      )},
    ));
    await tester.pumpAndSettle();
    expect(find.text('1/1 liều đã uống'), findsOneWidget);
    expect(find.text('Một số lịch chưa tải được.'), findsOneWidget);
    expect(find.text('An'), findsOneWidget);
    expect(find.text('Đã uống 1/1 liều'), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(find.text('Đang tạm khóa'), findsOneWidget);
    expect(find.text('Con · Đang tạm khoá'), findsNothing);
    await tester.ensureVisible(find.text('Bình'));
    await tester.tap(find.text('Bình'));
    await tester.pumpAndSettle();
    expect(find.text('Hồ sơ Bình'), findsNothing);
    await tester.ensureVisible(find.text('An'));
    await tester.tap(find.text('An'));
    await tester.pumpAndSettle();
    expect(find.text('Hồ sơ An'), findsOneWidget);
  });

  testWidgets('member sees one family list grouped by the host sections', (t) async {
    final members = [member('1','An','Nhà nội'), member('2','Bình',null)];
    await t.pumpWidget(MaterialApp(home:S11(load:() async=>[emptyMembers,
        {...joined(),'members':members},null,<FamilyGroup>[]])));
    await t.pumpAndSettle();
    expect(find.text('Nhà nội'),findsOneWidget);
    expect(find.text('Chung'),findsOneWidget);
    expect(find.text('An'),findsOneWidget);
    expect(find.byTooltip('Mời thành viên'),findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('host management shows one family group with sectioned members', (t) async {
    final members = [member('1','An','Trẻ em'), member('2','Bình',null)];
    for (final m in members) { memberGroup[m.$1] = 'g'; }
    await t.pumpWidget(MaterialApp(home:S52(load:() async=>[members,null,null,
        [FamilyGroup('g','Current family',false,6,3)],30])));
    await t.pumpAndSettle();
    expect(find.text('Nhóm tôi làm chủ'),findsNothing);
    expect(find.text('Nhóm gia đình'),findsOneWidget);
    expect(find.text('Trẻ em'),findsOneWidget);
    expect(find.text('Con'),findsNWidgets(2));
    final memberMenu = find.byTooltip('Tuỳ chọn cho An');
    await t.ensureVisible(memberMenu);
    await t.tap(memberMenu);
    await t.pumpAndSettle();
    expect(find.text('Xếp vào nhóm nhỏ'), findsOneWidget);
    expect(find.text('Xóa thành viên'), findsOneWidget);

    await t.pumpWidget(const SizedBox());
  });
}
