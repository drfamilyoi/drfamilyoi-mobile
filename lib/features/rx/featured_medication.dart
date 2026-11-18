// S18 "Về …": which medicine in use to talk about first.
import '../ai/medication_check.dart' show MedicationCheck;

/// 1) most warnings in the current-medicines check (HIGH 2, CAUTION 1; food notes excluded),
/// 2) long-term, 3) more doses a day, 4) list order. [active] = medicines still in use.
/// ponytail: medication_plans has no "main medicine" column, so long-term + doses stands in for it;
/// add a real flag when saved prescriptions keep their grouping.
({Map<String, dynamic> med, bool warned})? featuredMedication(
  List<Map<String, dynamic>> active,
  MedicationCheck? check,
) {
  if (active.isEmpty) return null;
  String key(Object? name) => '$name'.trim().toLowerCase();
  int risk(Map<String, dynamic> m) {
    final name = key(m['name']);
    var score = 0;
    for (final c in check?.conflicts ?? const []) {
      if (c.drugs.any((d) => key(d) == name)) score += c.risk == 'HIGH' ? 2 : 1;
    }
    return score;
  }

  List<int> rank(Map<String, dynamic> m) =>
      [risk(m), m['long_term'] == true ? 1 : 0, (m['doses_per_day'] as num?)?.toInt() ?? 1];
  bool beats(List<int> a, List<int> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return a[i] > b[i];
    }
    return false; // a tie keeps the earlier one
  }

  final best = active.reduce((best, m) => beats(rank(m), rank(best)) ? m : best);
  return (med: best, warned: risk(best) > 0);
}
