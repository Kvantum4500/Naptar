import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:kvantum_core/kvantum_core.dart';

import '../providers.dart';
import 'a11y.dart';
import 'breakpoints.dart';
import 'day_utils.dart';
import 'format.dart';
import 'palette.dart';
import 'text_scale.dart';

typedef OpenOccurrence = void Function(Occurrence o);

/// Opens a task (its editor) from the calendar.
typedef OpenTask = void Function(TaskView t);

/// Month grid. A wide cell shows colour bars with the title (and the time, if
/// it fits) and a "+N további" link; a narrow one (a phone held upright) only
/// coloured dots, one per event, because a few letters of a title say nothing.
/// The open tasks due on a day are in its cell too: outlined bars with a tick
/// box, hollow dots when narrow.
/// The day list under or beside the grid names the events of the chosen day.
/// Adapts to any window size: what does not fit is clipped, nothing overflows.
class MonthView extends ConsumerWidget {
  const MonthView({
    super.key,
    required this.onOpen,
    required this.onOpenTask,
    required this.onMore,
  });
  final OpenOccurrence onOpen;
  final OpenTask onOpenTask;
  final void Function(DateTime day) onMore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final month = ref.watch(visibleMonthProvider);
    final selected = ref.watch(selectedDayProvider);
    final occ = ref.watch(monthOccurrencesProvider).value ?? const {};
    final tasks = ref.watch(tasksByDayProvider);
    final cells = monthGrid(month);
    final today = ref.watch(todayProvider);
    final scheme = Theme.of(context).colorScheme;
    final names = [
      for (var i = 0; i < 7; i++)
        DateFormat.E('hu').format(DateTime(2024, 1, 1 + i)),
    ];
    return Column(
      children: [
        Row(
          children: [
            for (final n in names)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Center(
                    child: Text(
                      n,
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                  ),
                ),
              ),
          ],
        ),
        Expanded(
          child: Column(
            children: [
              for (var w = 0; w < 6; w++)
                Expanded(
                  child: Row(
                    children: [
                      for (var i = 0; i < 7; i++)
                        Expanded(
                          child: _DayCell(
                            day: cells[w * 7 + i],
                            inMonth: cells[w * 7 + i].month == month.month,
                            selected: cells[w * 7 + i] == selected,
                            today: _isToday(cells[w * 7 + i], today),
                            items: occ[cells[w * 7 + i]] ?? const [],
                            tasks: tasks[cells[w * 7 + i]] ?? const [],
                            // (what is due on a day gone by is overdue)
                            past: cells[w * 7 + i].isBefore(today),
                            scheme: scheme,
                            onTapDay: () => ref
                                .read(selectedDayProvider.notifier)
                                .set(cells[w * 7 + i]),
                            onOpen: onOpen,
                            onOpenTask: onOpenTask,
                            onMore: onMore,
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  static bool _isToday(DateTime d, DateTime now) =>
      d.year == now.year && d.month == now.month && d.day == now.day;
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.inMonth,
    required this.selected,
    required this.today,
    required this.items,
    required this.tasks,
    required this.past,
    required this.scheme,
    required this.onTapDay,
    required this.onOpen,
    required this.onOpenTask,
    required this.onMore,
  });

  final DateTime day;
  final bool inMonth, selected, today;
  final List<Occurrence> items;

  /// The open tasks due on the day.
  final List<TaskView> tasks;

  /// Whether the day is gone by: the tasks due on it are overdue.
  final bool past;
  final ColorScheme scheme;
  final VoidCallback onTapDay;
  final OpenOccurrence onOpen;
  final OpenTask onOpenTask;
  final void Function(DateTime) onMore;

  // (at the normal text size; they grow with the text, see build)
  static const double _head = 26;

  /// The colour of the day number: red on a day off, dimmed outside the month.
  Color _numberColor(HuDay? special) {
    if (special != null && special.isDayOff) {
      return inMonth ? scheme.error : scheme.error.withValues(alpha: .6);
    }
    return inMonth ? scheme.onSurface : scheme.onSurfaceVariant;
  }

  /// A cell at least this wide has room for "18:00 " before the title.
  static const double _timeFromWidth = 92;

  @override
  Widget build(BuildContext context) {
    // The rows are made for 11-point text: at a larger text size they are
    // as tall as that text needs (the day number: its own line; a colour bar:
    // its title), so that the title still fits and no space is wasted.
    final head = math.max(_head - 4, context.scaled(12) * 1.2 + 6);
    final line = _chipHeight(context) + 1;
    // All-day first, then by start time; the tasks of the day after them.
    final events = [...items]
      ..sort((a, b) {
        if (a.allDay != b.allDay) return a.allDay ? -1 : 1;
        return a.startUtc.compareTo(b.startUtc);
      });
    final sorted = <_Entry>[
      for (final o in events) _Entry.event(o),
      for (final t in tasks) _Entry.task(t),
    ];
    final special = huDayInfo(day);
    return Semantics(
      // one stop for the screen reader: the day, what is on it, whether it is
      // today or a holiday; the events in it are stops of their own
      container: true,
      button: true,
      selected: selected,
      label: spokenCell(
        day: day,
        events: items.length,
        tasks: tasks.length,
        today: today,
        inMonth: inMonth,
        special: special,
      ),
      child: InkWell(
        onTap: onTapDay,
        child: Container(
          margin: const EdgeInsets.all(1.5),
          decoration: BoxDecoration(
            color: selected
                ? scheme.primaryContainer.withValues(alpha: .55)
                : null,
            border: Border.all(
              color: today
                  ? scheme.primary
                  : scheme.outlineVariant.withValues(alpha: .5),
              width: today ? 1.6 : 0.6,
            ),
            borderRadius: BorderRadius.circular(8),
          ),
          child: LayoutBuilder(
            builder: (context, c) {
              // a narrow cell: dots instead of text bars
              final dots = c.maxWidth < Breakpoints.dotCell;
              // padding (4) + header (22) are fixed; the rest holds 18 px rows
              final fit = dots
                  ? 0
                  : ((c.maxHeight - 4 - head) / line).floor().clamp(0, 12);
              // dots need a row under the number (7 + 2 pixels); in a cell too
              // short for it (a large text size) a "•" after the number says
              // that there is something on the day
              final dotsFit = c.maxHeight - 4 - head >= 9;
              final overflow = sorted.length > fit;
              // keep one row for the "+N további" link when needed
              final shown = fit == 0 ? 0 : (overflow ? fit - 1 : sorted.length);
              final hidden = fit == 0 ? 0 : sorted.length - shown;
              // the time before the title only where it leaves room for it
              final showTime = c.maxWidth >= _timeFromWidth;
              // (a cell wide enough for the time is never a cell of dots)
              final showName = special != null && showTime;
              final numberBox = Container(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                decoration: today
                    ? BoxDecoration(
                        color: scheme.primary,
                        borderRadius: BorderRadius.circular(10),
                      )
                    : null,
                child: Text(
                  sorted.isNotEmpty && (dots ? !dotsFit : fit == 0)
                      ? '${day.day} •'
                      : '${day.day}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: today ? FontWeight.bold : FontWeight.normal,
                    color: today ? scheme.onPrimary : _numberColor(special),
                  ),
                ),
              );
              // A cell too short for its content clips it instead of
              // overflowing (a small window, a large text size).
              return ClipRect(
                child: OverflowBox(
                  alignment: Alignment.topLeft,
                  minHeight: 0,
                  maxHeight: double.infinity,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(3, 2, 3, 2),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          height: head,
                          child: ExcludeSemantics(
                            child: showName
                                ? Row(
                                    children: [
                                      numberBox,
                                      // a holiday names itself where the cell
                                      // is wide enough (the words are in the
                                      // label above)
                                      Expanded(
                                        child: Padding(
                                          padding: const EdgeInsets.only(
                                            left: 3,
                                          ),
                                          child: Text(
                                            special.shortLabel,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 10,
                                              color: special.isDayOff
                                                  ? scheme.error
                                                  : scheme.onSurfaceVariant,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  )
                                : Align(
                                    alignment: Alignment.centerLeft,
                                    child: numberBox,
                                  ),
                          ),
                        ),
                        if (dots)
                          (dotsFit
                              ? _Dots(
                                  items: sorted,
                                  scheme: scheme,
                                  overdue: past,
                                )
                              : const SizedBox.shrink())
                        else
                          for (final e in sorted.take(shown))
                            if (e.task case final t?)
                              _TaskChip(
                                task: t,
                                day: day,
                                overdue: past,
                                onOpen: onOpenTask,
                              )
                            else
                              _Chip(
                                o: e.event!,
                                day: day,
                                onOpen: onOpen,
                                showTime: showTime,
                              ),
                        if (hidden > 0)
                          Semantics(
                            container: true,
                            button: true,
                            label: _hiddenLabel(sorted.skip(shown)),
                            child: SizedBox(
                              height: line,
                              child: InkWell(
                                onTap: () => onMore(day),
                                child: Padding(
                                  padding: const EdgeInsets.only(left: 3),
                                  child: Align(
                                    alignment: Alignment.centerLeft,
                                    // (the words are in the label above)
                                    child: ExcludeSemantics(
                                      child: Text(
                                        '+$hidden további',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: scheme.primary,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// One row of a day cell: an event, or a task that is due on the day.
class _Entry {
  const _Entry.event(Occurrence o) : event = o, task = null;
  const _Entry.task(TaskView t) : event = null, task = t;
  final Occurrence? event;
  final TaskView? task;
}

/// What the "+N további" link says to a screen reader: what is behind it.
String _hiddenLabel(Iterable<_Entry> hidden) {
  final tasks = hidden.where((e) => e.task != null).length;
  final events = hidden.length - tasks;
  return [
    if (events > 0) '$events további esemény',
    if (tasks > 0) '$tasks további feladat',
    'a nap megnyitása',
  ].join(', ');
}

/// One coloured dot per event, one hollow one per task (the first few, then
/// "+N"), for a narrow cell. [overdue]: the tasks are late.
class _Dots extends StatelessWidget {
  const _Dots({
    required this.items,
    required this.scheme,
    required this.overdue,
  });
  final List<_Entry> items;
  final ColorScheme scheme;
  final bool overdue;

  static const _max = 4;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final more = items.length > _max ? items.length - (_max - 1) : 0;
    final shown = more > 0 ? _max - 1 : items.length;
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.only(left: 2, top: 1),
        child: Wrap(
          key: const Key('month-dots'),
          spacing: 2,
          runSpacing: 2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final e in items.take(shown))
              if (e.event case final o?)
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: eventColor(o.colorId),
                    shape: BoxShape.circle,
                  ),
                )
              else
                // (a task: a ring, so that it differs by its shape, not only
                // by its colour)
                Container(
                  key: ValueKey('month-task-dot-${e.task!.id}'),
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: overdue ? scheme.error : scheme.primary,
                      width: 1.5,
                    ),
                  ),
                ),
            if (more > 0)
              Text(
                '+$more',
                style: TextStyle(
                  fontSize: 10,
                  height: 1,
                  fontWeight: FontWeight.w700,
                  color: scheme.primary,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The height of a colour bar in a month cell: 17 pixels at the normal text
/// size, the height of its (11-point) line of text and a margin at a larger one.
double _chipHeight(BuildContext context) => context.scaled(11) * 1.1 + 4.9;

class _Chip extends StatelessWidget {
  const _Chip({
    required this.o,
    required this.day,
    required this.onOpen,
    required this.showTime,
  });
  final Occurrence o;
  final DateTime day;
  final OpenOccurrence onOpen;

  /// Whether the start time goes before the title (it does not in a cell too
  /// narrow to show more than a few letters).
  final bool showTime;

  @override
  Widget build(BuildContext context) {
    final bg = eventColor(o.colorId);
    final fg = onEventColor(bg);
    final startsToday =
        o.allDay ||
        dateOnly(toWallClock(o.tzid ?? defaultTz, o.startUtc)) == day;
    final time = (showTime && !o.allDay && startsToday)
        ? '${fmtTime(toWallClock(o.tzid ?? defaultTz, o.startUtc))} '
        : '';
    return Padding(
      padding: const EdgeInsets.only(bottom: 1),
      child: Semantics(
        container: true,
        button: true,
        label: spokenEvent(o, day),
        child: SizedBox(
          height: _chipHeight(context),
          child: Material(
            color: o.allDay ? bg : bg.withValues(alpha: .18),
            borderRadius: BorderRadius.circular(4),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => onOpen(o),
              child: Row(
                children: [
                  if (!o.allDay) Container(width: 3, color: bg),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: ExcludeSemantics(
                        child: Text(
                          '$time${o.title.isEmpty ? '(nincs cím)' : o.title}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            height: 1.1,
                            color: o.allDay
                                ? fg
                                : Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A task due on the day, as a bar of the cell: an outline and a tick box in
/// front of the title, so that it differs from an event by its shape and not
/// only by its colour. [overdue]: the day is gone by, the bar is in the colour
/// of an error.
class _TaskChip extends StatelessWidget {
  const _TaskChip({
    required this.task,
    required this.day,
    required this.overdue,
    required this.onOpen,
  });
  final TaskView task;
  final DateTime day;
  final bool overdue;
  final OpenTask onOpen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final edge = overdue ? scheme.error : scheme.primary;
    return Padding(
      padding: const EdgeInsets.only(bottom: 1),
      child: Semantics(
        container: true,
        button: true,
        label: spokenTask(task, day, overdue: overdue),
        child: SizedBox(
          height: _chipHeight(context),
          child: Material(
            key: ValueKey('month-task-${task.id}'),
            color: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
              side: BorderSide(color: edge),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => onOpen(task),
              child: ExcludeSemantics(
                child: Row(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(left: 3, right: 2),
                      child: Icon(
                        Icons.check_box_outline_blank,
                        size: context.scaled(11),
                        color: edge,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        task.title.isEmpty ? '(nincs cím)' : task.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          height: 1.1,
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
