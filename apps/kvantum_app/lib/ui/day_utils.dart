import 'package:kvantum_core/kvantum_core.dart';

const defaultTz = 'Europe/Budapest';

DateTime dateOnly(DateTime d) => DateTime.utc(d.year, d.month, d.day);

/// Today's date (a floating y/m/d) in the display zone [tz]: the day the
/// calendar draws, wherever the device thinks it is (a phone abroad, a PC set
/// to another zone).
DateTime todayIn(DateTime now, {String tz = defaultTz}) =>
    dateOnly(toWallClock(tz, now.toUtc()));

/// Calendar days (floating dates, in [tz]) that an occurrence touches.
/// All-day events are zone-independent; their end date is exclusive.
List<DateTime> daysOf(Occurrence o, {String tz = defaultTz}) {
  final DateTime first;
  final DateTime last;
  if (o.allDay) {
    first = dateOnly(o.startUtc);
    last = dateOnly(o.endUtc.subtract(const Duration(days: 1)));
  } else {
    first = dateOnly(toWallClock(tz, o.startUtc));
    final endWall = toWallClock(tz, o.endUtc);
    // An event ending exactly at midnight does not touch the next day.
    final lastWall = endWall.isAfter(toWallClock(tz, o.startUtc))
        ? endWall.subtract(const Duration(seconds: 1))
        : endWall;
    last = dateOnly(lastWall);
  }
  final out = <DateTime>[];
  for (var d = first; !d.isAfter(last); d = d.add(const Duration(days: 1))) {
    out.add(d);
  }
  return out.isEmpty ? [first] : out;
}

/// The minute of [day] an occurrence starts at (0 for one that began on an
/// earlier day: it is on the day from the first minute), by the wall clock of
/// its own zone, as the hour grid places it.
int startMinuteOn(Occurrence o, DateTime day, {String tz = defaultTz}) {
  final s = toWallClock(o.tzid ?? tz, o.startUtc);
  return s.isBefore(day)
      ? 0
      : s.difference(day).inMinutes.clamp(0, 24 * 60 - 1);
}

/// One row of a day: an event, or a task that is due on it.
class DayEntry {
  const DayEntry.event(Occurrence o) : event = o, task = null;
  const DayEntry.task(TaskView t) : event = null, task = t;
  final Occurrence? event;
  final TaskView? task;

  /// The minute of the day the row is at, or null for one with no time (an
  /// all-day event, a task with no time).
  int? minuteOn(DateTime day) {
    final e = event;
    if (e != null) return e.allDay ? null : startMinuteOn(e, day);
    return task!.dueMinute;
  }
}

/// What a day lists, in the order of the day: the all-day events first, then
/// everything that has a time - events and tasks together, by that time (an
/// event before a task at the same minute) - then the tasks with no time.
/// [tasks] come in the order of the task list and keep it where they tie.
List<DayEntry> dayEntries(
  DateTime day,
  List<Occurrence> events,
  List<TaskView> tasks,
) {
  final allDay = <Occurrence>[
    for (final o in events)
      if (o.allDay) o,
  ]..sort((a, b) => a.startUtc.compareTo(b.startUtc));
  // (a list is not sorted stably: the place in the list is the last word)
  final timed = <({DayEntry entry, int minute, int index})>[
    for (final (i, o) in events.indexed)
      if (!o.allDay)
        (entry: DayEntry.event(o), minute: startMinuteOn(o, day), index: i),
    for (final (i, t) in tasks.indexed)
      if (t.dueMinute != null)
        (
          entry: DayEntry.task(t),
          minute: t.dueMinute!,
          index: events.length + i,
        ),
  ];
  timed.sort((a, b) {
    if (a.minute != b.minute) return a.minute.compareTo(b.minute);
    final ea = a.entry.event, eb = b.entry.event;
    if ((ea == null) != (eb == null)) return ea == null ? 1 : -1;
    if (ea != null && eb != null) {
      final byStart = ea.startUtc.compareTo(eb.startUtc);
      if (byStart != 0) return byStart;
    }
    return a.index.compareTo(b.index);
  });
  return [
    for (final o in allDay) DayEntry.event(o),
    for (final e in timed) e.entry,
    for (final t in tasks)
      if (t.dueMinute == null) DayEntry.task(t),
  ];
}

/// UTC instants covering the calendar days [from]..[toExclusive] in [tz].
(DateTime, DateTime) windowOf(
  DateTime from,
  DateTime toExclusive, {
  String tz = defaultTz,
}) => (resolveWallClock(tz, from), resolveWallClock(tz, toExclusive));

/// The same day of the month in [month], or its last day when that month is
/// shorter (the 31st becomes the 30th, or the 28th / 29th of February).
DateTime sameDayIn(DateTime day, DateTime month) {
  final last = DateTime.utc(month.year, month.month + 1, 0).day;
  return DateTime.utc(month.year, month.month, day.day < last ? day.day : last);
}

/// 42-cell month grid (6 weeks), Monday-based.
List<DateTime> monthGrid(DateTime month, {int weekStart = DateTime.monday}) {
  final first = DateTime.utc(month.year, month.month, 1);
  final start = startOfWeek(first, weekStart: weekStart);
  return List.generate(42, (i) => start.add(Duration(days: i)));
}
