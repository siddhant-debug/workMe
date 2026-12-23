import 'suggestion.dart';

String fmtKg(double v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toString();

/// Two decimals at most, so steps on a typed weight do not add rounding noise.
double roundKg(double v) => (v * 100).round() / 100;

/// A typed weight, with a dot or a comma. Null when it is not a number from
/// 0 to 1000.
double? parseKg(String text) {
  final v = double.tryParse(text.trim().replaceAll(',', '.'));
  if (v == null || v.isNaN || v < 0 || v > 1000) return null;
  return roundKg(v);
}

/// A bodyweight exercise logs the extra weight: 0 is "BW", 10 is "+10 kg".
String fmtLoad(double kg, {bool bodyweight = false}) {
  if (!bodyweight) return '${fmtKg(kg)} kg';
  return kg == 0 ? 'BW' : '+${fmtKg(kg)} kg';
}

String _weightToken(double kg, bool bodyweight) {
  if (!bodyweight) return fmtKg(kg);
  return kg == 0 ? 'BW' : '+${fmtKg(kg)}';
}

/// "60 × 8, 8, 7": the weight is written once for sets at the same weight.
String fmtSets(List<SetLog> sets, {bool bodyweight = false}) {
  final parts = <String>[];
  double? weight;
  for (final s in sets) {
    parts.add(
      s.weightKg == weight
          ? '${s.reps}'
          : '${_weightToken(s.weightKg, bodyweight)} × ${s.reps}',
    );
    weight = s.weightKg;
  }
  return parts.join(', ');
}

const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// "Wed 16 Dec".
String fmtDayDate(DateTime d) =>
    '${_days[d.weekday - 1]} ${d.day} ${months[d.month - 1]}';

String fmtThousands(double v) {
  final digits = v.round().toString();
  final out = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
    out.write(digits[i]);
  }
  return out.toString();
}
