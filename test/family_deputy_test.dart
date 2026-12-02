// DFOI-439 / migration 130: "phó nhóm" (family deputy).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/family/family_service.dart';
import 'package:drfamilyoi_mobile_pharmacist/data/models/family_relationships_model.dart';
import 'package:drfamilyoi_mobile_pharmacist/data/models/users_model.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_profile.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_extra.dart';

(FamilyRelationshipsModel, UsersModel) member(String id, String name, {bool deputy = false}) {
  final rel = FamilyRelationshipsModel(id: 'r$id', patientId: id, relationship: 'Con');
  memberDeputy[rel] = deputy;
  memberGroup[rel] = 'g';
  return (rel, UsersModel(id: id, email: '$id@test', fullName: name));
}

Map<String, dynamic> joined(List<(FamilyRelationshipsModel, UsersModel)> members, {bool deputy = false}) => {
      'caregiver': UsersModel(id: 'h', email: 'h@test', fullName: 'Host'),
      'members': members, 'capacity': 6, 'groupId': 'g', 'groupName': 'Joined family', 'isDeputy': deputy,
    };

void main() {
  setUpAll(() { GoogleFonts.config.allowRuntimeFetching = false; });

  Map<String, dynamic> ctx(String role, Object? deputy) => {
        'id': 'g', 'name': 'G', 'host_id': 'h', 'role': role, 'capacity': 6, 'member_count': 3,
        if (deputy != null) 'is_deputy': deputy,
      };

  test('context: deputy manages, plain member does not, before 130 nobody is a deputy', () {
    final deputy = FamilyContext.fromJson(ctx('MEMBER', true));
    expect(deputy.isDeputy, isTrue);
    expect(deputy.isHost, isFalse);
    expect(deputy.canManage, isTrue);
    expect(FamilyContext.fromJson(ctx('MEMBER', false)).canManage, isFalse);
    expect(FamilyContext.fromJson(ctx('MEMBER', null)).canManage, isFalse);
    final host = FamilyContext.fromJson(ctx('HOST', true));
    expect(host.isDeputy, isFalse);
    expect(host.canManage, isTrue);
  });

  testWidgets('S11: a deputy gets the invite button and sees who the deputies are', (t) async {
    final members = [member('1', 'An', deputy: true), member('2', 'Bình')];
    await t.pumpWidget(MaterialApp(home: S11(
        load: () async => [<(FamilyRelationshipsModel, UsersModel)>[], joined(members, deputy: true), null, <FamilyGroup>[]],
        loadToday: () async => const [])));
    await t.pumpAndSettle();
    expect(find.byTooltip('Mời thành viên'), findsOneWidget);
    expect(find.textContaining('Bạn là phó nhóm'), findsOneWidget);
    expect(find.text('Con'), findsNWidgets(2));
    // S11 không còn nhãn "Phó nhóm": chỉ vương miện bạc.
    expect(find.text('Phó nhóm'), findsNothing);
    expect(find.byKey(const ValueKey('family-deputy-crown')), findsOneWidget);
    expect(find.text('Con · Phó nhóm'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('S11: a plain member still has no invite button', (t) async {
    final members = [member('1', 'An', deputy: true), member('2', 'Bình')];
    await t.pumpWidget(MaterialApp(home: S11(
        load: () async => [<(FamilyRelationshipsModel, UsersModel)>[], joined(members), null, <FamilyGroup>[]])));
    await t.pumpAndSettle();
    expect(find.byTooltip('Mời thành viên'), findsNothing);
    expect(find.text('Con'), findsNWidgets(2));
    // S11 không còn nhãn "Phó nhóm": chỉ vương miện bạc.
    expect(find.text('Phó nhóm'), findsNothing);
    expect(find.byKey(const ValueKey('family-deputy-crown')), findsOneWidget);
    expect(find.text('Con · Phó nhóm'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('S52 host: one deputy switch per member, label follows the current role', (t) async {
    final members = [member('1', 'An', deputy: true), member('2', 'Bình')];
    await t.pumpWidget(MaterialApp(home: S52(load: () async => [members, null, null,
        [FamilyGroup('g', 'Current family', false, 6, 3)], 30])));
    await t.pumpAndSettle();
    // Như S11: vương miện bạc cạnh tên, dòng phụ chỉ còn quan hệ.
    expect(find.textContaining('Phó nhóm'), findsNothing);
    expect(find.byKey(const ValueKey('family-deputy-crown')), findsOneWidget);
    await t.tap(find.byTooltip('Tuỳ chọn cho An'));
    await t.pumpAndSettle();
    expect(find.text('Bỏ quyền phó nhóm'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Tuỳ chọn cho Bình'));
    await t.pumpAndSettle();
    await t.tap(find.text('Đặt làm phó nhóm'));
    await t.pumpAndSettle();
    expect(find.text('Đặt Bình làm phó nhóm?'), findsOneWidget);
    expect(find.text(deputyPowersText), findsOneWidget);
    await t.tap(find.text('Hủy'));
    await t.pumpAndSettle();
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('S52 deputy: sees what a deputy may do and can invite, never disband', (t) async {
    final members = [member('1', 'An', deputy: true)];
    await t.pumpWidget(MaterialApp(home: S52(load: () async =>
        [<(FamilyRelationshipsModel, UsersModel)>[], joined(members, deputy: true), null, <FamilyGroup>[], null])));
    await t.pumpAndSettle();
    expect(find.text('Phó nhóm'), findsOneWidget);
    expect(find.byKey(const ValueKey('deputy-powers')), findsOneWidget);
    expect(find.text('Mời thành viên'), findsOneWidget);
    expect(find.text('Giải tán nhóm'), findsNothing);
    expect(find.byTooltip('Đặt làm phó nhóm'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });
}
