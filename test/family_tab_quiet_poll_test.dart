// Tab Gia đình (S11) và màn mời (S12) đọc lại mỗi 5 giây. Trước đây nhịp 5 giây của
// FamilyRefresh gọi familyChanged(): xoá cache, đổi Future, hiện vòng chờ → màn nháy mỗi 5 giây.
// Giờ nhịp đó đọc êm: nội dung cũ đứng yên tới khi bản mới về.
import 'dart:async';
import 'package:drfamilyoi_mobile_pharmacist/data/models/family_relationships_model.dart';
import 'package:drfamilyoi_mobile_pharmacist/data/models/users_model.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/family/family_service.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('S11: nhịp 5 giây không hiện vòng chờ, giữ nội dung rồi cập nhật', (t) async {
    final members = <(FamilyRelationshipsModel, UsersModel)>[];
    Completer<List<dynamic>>? held;
    var reads = 0;
    await t.pumpWidget(MaterialApp(
      home: S11(load: () {
        reads++;
        return held == null
            ? Future.value([members, null, null, [const FamilyGroup('g', 'Nhóm cũ', false, 6, 1)]])
            : held.future;
      }),
    ));
    await t.pumpAndSettle();
    expect(find.text('Nhóm cũ'), findsWidgets);

    held = Completer<List<dynamic>>();
    await t.pump(const Duration(seconds: 5));
    await t.pump();
    expect(reads, greaterThan(1), reason: 'nhịp 5 giây phải đọc lại');
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Nhóm cũ'), findsWidgets);

    held.complete([members, null, null, [const FamilyGroup('g', 'Nhóm mới', false, 6, 1)]]);
    await t.pump();
    await t.pump();
    expect(find.text('Nhóm mới'), findsWidgets);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await t.pumpWidget(const SizedBox());
  });
}
