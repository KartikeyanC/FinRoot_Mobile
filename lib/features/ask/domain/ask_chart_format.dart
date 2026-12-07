/// Short labels for chart columns: "2026-11" → "Nov", long names cut to 6.
library;

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String shortLabel(String label) {
  final ym = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(label);
  if (ym != null) {
    final m = int.parse(ym.group(2)!);
    if (m >= 1 && m <= 12) return _months[m - 1];
  }
  return label.length > 6 ? label.substring(0, 6) : label;
}
