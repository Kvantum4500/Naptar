import 'package:intl/intl.dart';
import 'package:kvantum_core/kvantum_core.dart';

String _p2(int n) => n.toString().padLeft(2, '0');

/// 24-hour time of a floating wall-clock value: 09:05.
String fmtTime(DateTime wall) => '${_p2(wall.hour)}:${_p2(wall.minute)}';

/// 2026. nov. 4., szerda
String fmtDateLong(DateTime d) => DateFormat(
  'y. MMM d., EEEE',
  'hu',
).format(DateTime(d.year, d.month, d.day));

/// 2026. november 4.
String fmtDate(DateTime d) =>
    DateFormat('y. MMMM d.', 'hu').format(DateTime(d.year, d.month, d.day));

/// The day a task is due, and its time when it has one: "2026. november 4." /
/// "2026. november 4. 14:00". (A task with no day: an empty text.)
String fmtTaskDue(TaskView t) {
  final due = t.due;
  if (due == null) return '';
  final minute = t.dueMinute;
  return minute == null ? fmtDate(due) : '${fmtDate(due)} ${clockText(minute)}';
}

String fmtDuration(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60;
  if (h == 0) return '$m perc';
  return m == 0 ? '$h óra' : '$h óra $m perc';
}
