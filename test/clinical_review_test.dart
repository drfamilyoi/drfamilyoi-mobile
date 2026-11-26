import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/clinical_review.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/clinical_review.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

const _sampleCaseJson = <String, dynamic>{
  'id': 'r1', 'reference': 'KN000012', 'topic': 'Chất lượng', 'reason': 'Tư vấn sai liều', 'status': 'IN_PROGRESS',
  'priority': 'NORMAL', 'created_at': '2026-11-06T03:00:00Z',
  'attachments': [{'content': 'Uống 4 viên một lần', 'sender_role': 'PHARMACIST', 'created_at': '2026-11-05T03:00:00Z'}],
  'session_summary': {'session_id': 's1', 'topic': 'Đau đầu', 'rating': 2, 'duration_seconds': 900},
  'assessment': {'finding': null, 'rationale': null, 'status': 'CLAIMED', 'locked_at': null},
  'is_claimed_by_me': true, 'can_claim': false, 'can_assess': true,
};

class _FakeApi extends ConsultationApi {
  (String, String, String)? assessed;

  @override
  Future<Map<String, dynamic>> clinicalQueue(String tab, {int page = 1, int size = 20}) async =>
      {'page': page, 'total_pages': 1, 'data': <Map<String, dynamic>>[]};

  @override
  Future<Map<String, dynamic>> clinicalCase(String id) async => _sampleCaseJson;

  @override
  Future<void> clinicalAssess(String id, String finding, String rationale) async {
    assessed = (id, finding, rationale);
  }
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  test('queue page', () {
    final p = ReviewQueuePage.fromJson({
      'tab': 'unclaimed', 'page': 1, 'size': 10, 'total_items': 1, 'total_pages': 1,
      'data': [
        {'id': 'r1', 'reference': 'KN000012', 'topic': 'Chất lượng tư vấn', 'reason': 'Tư vấn sai liều', 'status': 'OPEN',
         'priority': 'HIGH', 'created_at': '2026-11-06T03:00:00Z'},
      ],
    });
    expect(p.items.single.reference, 'KN000012');
    expect(p.items.single.priority, 'HIGH');
    expect(p.hasMore, isFalse);
  });

  test('case detail and what the reviewer may do', () {
    final c = ReviewCase.fromJson(_sampleCaseJson);
    expect(c.canAssess, isTrue);
    expect(c.excerpts.single.text, 'Uống 4 viên một lần');
    expect(c.sessionSummary!['rating'], 2);
    expect(c.assessmentStatus, 'CLAIMED');
  });

  test('finding labels', () {
    expect(findingLabels.keys, ['APPROPRIATE', 'MINOR_ISSUE', 'INAPPROPRIATE', 'UNSAFE', 'INSUFFICIENT_EVIDENCE']);
    expect(findingLabels['UNSAFE'], 'Không an toàn');
  });

  testWidgets('P57 shows the clinical review title without an internal code', (tester) async {
    await tester.pumpWidget(MaterialApp(home: P57ReviewQueue(api: _FakeApi())));
    await tester.pumpAndSettle();
    expect(find.text('Kiểm duyệt chuyên môn'), findsOneWidget);
    expect(find.textContaining('DFOI-355'), findsNothing);
  });

  testWidgets('P58ReviewCase submits finding and rationale', (tester) async {
    final api = _FakeApi();
    await tester.pumpWidget(MaterialApp(home: P58ReviewCase(caseId: 'r1', api: api)));
    await tester.pump();

    for (final k in findingLabels.keys) {
      expect(find.byKey(ValueKey('finding-$k')), findsOneWidget);
    }

    final sendBtn = find.text('Gửi đánh giá cho Admin');
    await tester.ensureVisible(sendBtn);
    await tester.tap(sendBtn, warnIfMissed: false);
    await tester.pump();
    expect(api.assessed, isNull);

    final unsafeTile = find.byKey(const ValueKey('finding-UNSAFE'));
    await tester.ensureVisible(unsafeTile);
    await tester.tap(unsafeTile);
    await tester.pump();

    await tester.ensureVisible(sendBtn);
    await tester.tap(sendBtn, warnIfMissed: false);
    await tester.pump();
    expect(api.assessed, isNull);

    await tester.enterText(find.byType(TextField).first, 'Liều quá cao');
    await tester.pump();

    await tester.ensureVisible(sendBtn);
    await tester.tap(sendBtn);
    await tester.pump();
    expect(api.assessed, ('r1', 'UNSAFE', 'Liều quá cao'));
  });
}
