import 'dart:convert';
import 'package:http/http.dart' as http;
import 'consultation_repository.dart';

enum CoverageState { covered, uncovered, unavailable }

/// endsAt is the exclusive end of continuous combined coverage, not payer expiry.
class ConsultationCoverage {
  final CoverageState state;
  final String? source, package;
  final DateTime? endsAt;
  const ConsultationCoverage.unavailable()
    : state = CoverageState.unavailable,
      source = null,
      package = null,
      endsAt = null;
  const ConsultationCoverage.uncovered()
    : state = CoverageState.uncovered,
      source = null,
      package = null,
      endsAt = null;
  const ConsultationCoverage.covered(this.source, this.package, this.endsAt)
    : state = CoverageState.covered;

  bool outsideCoverage(DateTime start) =>
      state == CoverageState.covered && !start.isBefore(endsAt!);
}

abstract interface class ConsultationEligibilityReader {
  Future<ConsultationCoverage> read();
}

class HttpConsultationEligibilityReader
    implements ConsultationEligibilityReader {
  final http.Client client;
  final Uri baseUrl;
  final ConsultationIdentity? Function() identity;
  final Duration timeout;
  HttpConsultationEligibilityReader({
    required this.client,
    required this.baseUrl,
    required this.identity,
    this.timeout = const Duration(seconds: 12),
  });

  @override
  Future<ConsultationCoverage> read() async {
    final actor = identity();
    if (actor == null) return const ConsultationCoverage.unavailable();
    try {
      final response = await client
          .get(
            baseUrl.resolve('/api/v1/consultations/eligibility'),
            headers: {'Authorization': 'Bearer ${actor.accessToken}'},
          )
          .timeout(timeout);
      if (identity()?.userId != actor.userId || response.statusCode != 200) {
        return const ConsultationCoverage.unavailable();
      }
      final envelope = jsonDecode(utf8.decode(response.bodyBytes));
      if (envelope is! Map || envelope['code'] != 0) {
        return const ConsultationCoverage.unavailable();
      }
      final data = envelope['data'];
      if (data is! Map ||
          !['covered', 'source', 'package', 'endsAt'].every(data.containsKey)) {
        return const ConsultationCoverage.unavailable();
      }
      if (data['covered'] == false &&
          data['source'] == null &&
          data['package'] == null &&
          data['endsAt'] == null) {
        return const ConsultationCoverage.uncovered();
      }
      final end = data['endsAt'];
      final parsed = end is String && end.endsWith('Z')
          ? DateTime.tryParse(end)
          : null;
      if (data['covered'] == true &&
          const ['OWN', 'FAMILY'].contains(data['source']) &&
          data['package'] is String &&
          (data['package'] as String).trim().isNotEmpty &&
          parsed != null &&
          end is String &&
          RegExp(
            r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{1,9})?Z$',
          ).hasMatch(end) &&
          parsed.toIso8601String().substring(0, 19) == end.substring(0, 19)) {
        return ConsultationCoverage.covered(
          data['source'] as String,
          data['package'] as String,
          parsed,
        );
      }
    } catch (_) {
      // Older deployment, timeout, invalid JSON and failed lookup all mean unknown.
    }
    return const ConsultationCoverage.unavailable();
  }
}

/// DFOI-308 (082): mọi người trả phí từng phiên, không ai bị chặn vì gói nữa. S31, S55 và luồng khôi phục
/// vẫn gọi reader này — nên đây là chỗ duy nhất phải đổi.
/// ponytail: gỡ hẳn ống reader khi viết lại các màn đó.
class PaidPerSessionEligibility implements ConsultationEligibilityReader {
  const PaidPerSessionEligibility();
  @override
  Future<ConsultationCoverage> read() async => ConsultationCoverage.covered(null, null, DateTime.utc(9999));
}
