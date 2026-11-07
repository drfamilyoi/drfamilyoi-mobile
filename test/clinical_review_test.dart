import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/clinical_review.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
    final c = ReviewCase.fromJson({
      'id': 'r1', 'reference': 'KN000012', 'topic': 'Chất lượng', 'reason': 'Tư vấn sai liều', 'status': 'IN_PROGRESS',
      'priority': 'NORMAL', 'created_at': '2026-11-06T03:00:00Z',
      'attachments': [{'content': 'Uống 4 viên một lần', 'sender_role': 'PHARMACIST', 'created_at': '2026-11-05T03:00:00Z'}],
      'session_summary': {'session_id': 's1', 'topic': 'Đau đầu', 'rating': 2, 'duration_seconds': 900},
      'assessment': {'finding': null, 'rationale': null, 'status': 'CLAIMED', 'locked_at': null},
      'is_claimed_by_me': true, 'can_claim': false, 'can_assess': true,
    });
    expect(c.canAssess, isTrue);
    expect(c.excerpts.single.text, 'Uống 4 viên một lần');
    expect(c.sessionSummary!['rating'], 2);
    expect(c.assessmentStatus, 'CLAIMED');
  });

  test('finding labels', () {
    expect(findingLabels.keys, ['APPROPRIATE', 'MINOR_ISSUE', 'INAPPROPRIATE', 'UNSAFE', 'INSUFFICIENT_EVIDENCE']);
    expect(findingLabels['UNSAFE'], 'Không an toàn');
  });
}
