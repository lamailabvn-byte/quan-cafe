String two(int v) => v.toString().padLeft(2, '0');
String fmtDate(DateTime d) => '${two(d.day)}/${two(d.month)}/${d.year}';
String fmtTime(DateTime d) => '${two(d.hour)}:${two(d.minute)}';
String fmtQty(double v) =>
    v % 1 == 0 ? v.toInt().toString() : v.toStringAsFixed(1);
String fmtHours(double h) {
  final m = (h * 60).round();
  return '${m ~/ 60}g${two(m % 60)}';
}

/// Thời lượng dễ đọc: '5 giờ 48 phút', '45 phút'.
String fmtDuration(double h) {
  final m = (h * 60).round();
  if (m < 60) return '$m phút';
  return m % 60 == 0 ? '${m ~/ 60} giờ' : '${m ~/ 60} giờ ${m % 60} phút';
}

String fmtShifts(double u) => u % 1 == 0
    ? u.toInt().toString()
    : u.toStringAsFixed(1).replaceAll('.', ',');

const weekdayNames = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];

/// Thứ Hai đầu tuần chứa ngày d.
DateTime startOfWeek(DateTime d) =>
    DateTime(d.year, d.month, d.day).subtract(Duration(days: d.weekday - 1));
