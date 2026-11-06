/// Match PostgreSQL's decimal rounding for the canonical two-decimal averages.
/// Direct double.toStringAsFixed(1) can show 4.85 as 4.8 instead of the profile's 4.9.
String consultationRatingText(num average) {
  final value = average.toDouble();
  if (!value.isFinite || value < 0 || value > 5) return '–';
  return ((value * 10).round() / 10).toStringAsFixed(1);
}
