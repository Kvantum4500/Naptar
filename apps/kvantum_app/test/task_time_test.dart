import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:kvantum_app/data/db.dart';
import 'package:kvantum_app/data/event_repository.dart';
import 'package:kvantum_app/data/record_repository.dart';
import 'package:kvantum_app/data/task_ops.dart';
import 'package:kvantum_app/notify/summary_plan.dart';
import 'package:kvantum_app/providers.dart';
import 'package:kvantum_app/ui/a11y.dart';
import 'package:kvantum_app/ui/day_utils.dart';
import 'package:kvantum_app/ui/format.dart';
import 'package:kvantum_app/ui/home_page.dart';
import 'package:kvantum_app/ui/month_view.dart';
import 'package:kvantum_app/ui/search_page.dart';
import 'package:kvantum_app/ui/tasks_page.dart';
import 'package:kvantum_app/ui/theme.dart';
import 'package:kvantum_app/ui/time_grid.dart';
import 'package:kvantum_app/widget/widget_data.dart';
import 'package:kvantum_core/kvantum_core.dart';

import 'support/harness.dart';
import 'support/manual_timers.dart';
import 'support/pickers.dart';
import 'support/real_fonts.dart';

/// A task with a time of day: in the editor, in the lists, on the hour grid
/// and in every other view of the calendar, and what it is made of.
///
/// Text is in Roboto, the font Android draws the app in (see
/// tasks_on_calendar_test.dart).
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  setUpAll(() async {
    ensureTimeZones();
    await initializeDateFormatting('hu');
    if (robotoAvailable) await loadRoboto();
  });

  Occurrence occ(
    String title,
    DateTime startWall,
    DateTime endWall, {
    bool allDay = false,
    String tz = bp,
  }) => Occurrence(
    eventId: title,
    title: title,
    startUtc: allDay ? startWall : resolveWallClock(tz, startWall),
    endUtc: allDay ? endWall : resolveWallClock(tz, endWall),
    originalStart: startWall,
    allDay: allDay,
    tzid: allDay ? null : tz,
  );

  TaskView task(
    String title, {
    DateTime? due,
    int? minute,
    int? estimate,
    int priority = 2,
    bool done = false,
  }) => TaskView(
    SyncRecord(id: title, kind: kindTask).edit(
      taskFields(
        title: title,
        due: due ?? floating(2026, 11, 11),
        dueMinute: minute,
        estimateMin: estimate,
        priority: priority,
        done: done,
      ),
      ts: 1,
      dev: 'd',
    ),
  );

  group('where a task is on the day (the order of its rows)', () {
    final day = floating(2026, 11, 11);
    List<String> order(List<Occurrence> events, List<TaskView> tasks) => [
      for (final e in dayEntries(day, events, tasks))
        e.event?.title ?? e.task!.title,
    ];

    test(
      'without tasks it is the order the events had: all-day, then time',
      () {
        final events = [
          occ('késő', floating(2026, 11, 11, 18), floating(2026, 11, 11, 19)),
          occ('egész', day, day.add(const Duration(days: 1)), allDay: true),
          occ('korai', floating(2026, 11, 11, 7), floating(2026, 11, 11, 8)),
        ];
        expect(order(events, const []), ['egész', 'korai', 'késő']);
      },
    );

    test('tasks with a time stand among the events, by that time', () {
      final events = [
        occ('E9', floating(2026, 11, 11, 9), floating(2026, 11, 11, 10)),
        occ('E14', floating(2026, 11, 11, 14), floating(2026, 11, 11, 15)),
      ];
      final tasks = [
        task('T1530', minute: 15 * 60 + 30),
        task('T8', minute: 8 * 60),
        task('Tidő nélkül'),
        task('T14', minute: 14 * 60),
      ];
      // (at 14:00 the event comes first)
      expect(order(events, tasks), [
        'T8',
        'E9',
        'E14',
        'T14',
        'T1530',
        'Tidő nélkül',
      ]);
    });

    test('the all-day events are first, whatever time a task has', () {
      final events = [
        occ('egész', day, day.add(const Duration(days: 1)), allDay: true),
      ];
      expect(order(events, [task('éjfél', minute: 0)]), ['egész', 'éjfél']);
    });

    test('the all-day events are in the order they began', () {
      final events = [
        occ('mai', day, day.add(const Duration(days: 1)), allDay: true),
        occ(
          'többnapos',
          floating(2026, 11, 9),
          floating(2026, 11, 13),
          allDay: true,
        ),
      ];
      expect(order(events, const []), ['többnapos', 'mai']);
    });

    test('the tasks with no time come last, in the order they came in', () {
      final events = [
        occ('E', floating(2026, 11, 11, 23), floating(2026, 11, 12, 0, 30)),
      ];
      final tasks = [task('c'), task('a'), task('b')];
      expect(order(events, tasks), ['E', 'c', 'a', 'b']);
    });

    test('tasks at the same minute keep the order they came in', () {
      final tasks = [
        task('z', minute: 600),
        task('a', minute: 600),
        task('m', minute: 600),
      ];
      expect(order(const [], tasks), ['z', 'a', 'm']);
    });

    test('an event that began the day before is first among the timed', () {
      final events = [
        occ('éjjel', floating(2026, 11, 10, 22), floating(2026, 11, 11, 2)),
        occ('reggel', floating(2026, 11, 11, 6), floating(2026, 11, 11, 7)),
      ];
      expect(order(events, [task('T0', minute: 0)]), ['éjjel', 'T0', 'reggel']);
    });

    test('events at the same minute are in the order they began', () {
      // (both are at 0:00 of the day: one began there, the other the evening
      // before; the list has them the other way round)
      final events = [
        occ('éjfél', floating(2026, 11, 11, 0), floating(2026, 11, 11, 1)),
        occ('éjjel', floating(2026, 11, 10, 22), floating(2026, 11, 11, 0, 30)),
      ];
      expect(order(events, const []), ['éjjel', 'éjfél']);
    });

    test('a task with nothing else on the day is the only row', () {
      expect(order(const [], [task('egyedül', minute: 700)]), ['egyedül']);
      expect(order(const [], const []), isEmpty);
    });

    test('a row knows its minute, or that it has none', () {
      final all = occ(
        'egész',
        day,
        day.add(const Duration(days: 1)),
        allDay: true,
      );
      final timed = occ(
        'E',
        floating(2026, 11, 11, 9, 30),
        floating(2026, 11, 11, 10),
      );
      expect(DayEntry.event(all).minuteOn(day), isNull);
      expect(DayEntry.event(timed).minuteOn(day), 9 * 60 + 30);
      expect(DayEntry.task(task('a', minute: 725)).minuteOn(day), 725);
      expect(DayEntry.task(task('b')).minuteOn(day), isNull);
    });
  });

  group('the minute an event starts at', () {
    final day = floating(2026, 11, 11);

    test('is the minute of its wall clock on the day', () {
      final o = occ(
        'E',
        floating(2026, 11, 11, 9, 30),
        floating(2026, 11, 11, 10),
      );
      expect(startMinuteOn(o, day), 570);
    });

    test('is the first minute for one that began on an earlier day', () {
      final o = occ('E', floating(2026, 11, 10, 22), floating(2026, 11, 11, 2));
      expect(startMinuteOn(o, day), 0);
    });

    test('is by the wall clock of its own zone', () {
      final o = occ(
        'E',
        floating(2026, 11, 11, 9),
        floating(2026, 11, 11, 10),
        tz: 'America/New_York',
      );
      expect(startMinuteOn(o, day), 9 * 60);
    });

    test('is the last minute of the day for one that starts at 23:59', () {
      final o = occ(
        'E',
        floating(2026, 11, 11, 23, 59),
        floating(2026, 11, 12, 0, 30),
      );
      expect(startMinuteOn(o, day), 24 * 60 - 1);
    });

    test('is never past the last minute of the day', () {
      // (an event of the day after, asked about this day)
      final o = occ(
        'E',
        floating(2026, 11, 12, 0, 30),
        floating(2026, 11, 12, 1),
      );
      expect(startMinuteOn(o, day), 24 * 60 - 1);
    });
  });

  group('the place of a task on the hour grid', () {
    test('is from its time for its estimated length', () {
      final i = taskItemFor(task('a', minute: 14 * 60, estimate: 90));
      expect(i.startMin, 14 * 60);
      expect(i.endMin, 14 * 60 + 90);
    });

    test('is half an hour when it has no estimate', () {
      final i = taskItemFor(task('a', minute: 8 * 60 + 15));
      expect(i.startMin, 8 * 60 + 15);
      expect(i.endMin, 8 * 60 + 45);
    });

    test('is cut off at midnight', () {
      final i = taskItemFor(task('a', minute: 23 * 60 + 45, estimate: 60));
      expect(i.startMin, 23 * 60 + 45);
      expect(i.endMin, 24 * 60);
    });

    test('is what the task is', () {
      final t = task('a', minute: 600);
      expect(identical(taskItemFor(t).data, t), isTrue);
    });
  });

  group('the words', () {
    test('a task due at a time: the day and the time', () {
      expect(
        fmtTaskDue(task('a', due: floating(2026, 11, 13), minute: 14 * 60)),
        '2026. november 13. 14:00',
      );
      expect(
        fmtTaskDue(task('a', due: floating(2026, 11, 13), minute: 9 * 60 + 5)),
        '2026. november 13. 09:05',
      );
    });

    test('a task with a day only: the day only; with none: nothing', () {
      expect(
        fmtTaskDue(task('a', due: floating(2026, 11, 13))),
        '2026. november 13.',
      );
      final undated = TaskView(
        SyncRecord(
          id: 'u',
          kind: kindTask,
        ).edit(taskFields(title: 'u'), ts: 1, dev: 'd'),
      );
      expect(fmtTaskDue(undated), '');
    });

    test('a screen reader hears the time after the title', () {
      final d = floating(2026, 11, 11);
      expect(
        spokenTask(task('Gyógyszer', minute: 14 * 60), d),
        'Feladat: Gyógyszer, 14:00',
      );
      expect(
        spokenTask(task('Gyógyszer', minute: 14 * 60), d, overdue: true),
        'Késésben lévő feladat: Gyógyszer, 14:00',
      );
      expect(
        spokenTask(task('Gyógyszer', minute: 14 * 60), d, withDay: true),
        'Feladat: Gyógyszer, szerda, 2026. november 11., 14:00',
      );
      expect(spokenTask(task('Gyógyszer'), d), 'Feladat: Gyógyszer');
      expect(
        spokenTask(task('Gyógyszer'), d, withDay: true),
        'Feladat: Gyógyszer, szerda, 2026. november 11.',
      );
    });
  });

  group('the morning summary and the widget', () {
    final now = DateTime.utc(2026, 11, 11, 6); // 07:00 in Budapest

    List<SummaryTask> tasksOf(List<TaskView> tasks, {int day = 0}) =>
        dayContents(
          nowUtc: now,
          occurrences: const [],
          tasks: tasks,
        )[day].tasks;

    test('the tasks of a day: those with a time first, by time', () {
      final tasks = [
        task('idő nélkül'),
        task('délután', minute: 14 * 60),
        task('reggel', minute: 8 * 60 + 30),
      ];
      final out = tasksOf(tasks);
      expect(
        [for (final t in out) t.title],
        ['reggel', 'délután', 'idő nélkül'],
      );
      expect([for (final t in out) t.minute], [8 * 60 + 30, 14 * 60, null]);
    });

    test('tasks that tie keep the order they came in', () {
      final out = tasksOf([
        task('b', minute: 600),
        task('a', minute: 600),
        task('x'),
        task('c'),
      ]);
      expect([for (final t in out) t.title], ['b', 'a', 'x', 'c']);
    });

    test('an overdue task comes first, and has no time to tell', () {
      final late = task('régi', due: floating(2026, 11, 9), minute: 9 * 60);
      final out = tasksOf([task('ma', minute: 600), late]);
      expect(out.first.title, 'régi');
      expect(out.first.overdue, isTrue);
      expect(out.first.minute, isNull);
      expect(out.last.minute, 600);
    });

    test('a task is on the day it is due, with its time', () {
      final out = tasksOf([
        task('holnap', due: floating(2026, 11, 12), minute: 7 * 60),
      ], day: 1);
      expect(out.single.title, 'holnap');
      expect(out.single.minute, 7 * 60);
      expect(tasksOf([task('holnap', due: floating(2026, 11, 12))]), isEmpty);
    });

    test('the summary tells the time, in front of the word', () {
      final s = summariesFor(
        nowUtc: now,
        occurrences: const [],
        tasks: [
          task('Gyógyszer', minute: 14 * 60),
          task('Számla'),
        ],
      )[floating(2026, 11, 11)]!;
      expect(s.body.split('\n'), [
        '14:00 Feladat: Gyógyszer',
        'Feladat: Számla',
      ]);
    });

    test('the widget has the same lines', () {
      final json = jsonDecode(
        widgetSnapshot(
          nowUtc: now,
          occurrences: const [],
          tasks: [
            task('Számla'),
            task('Gyógyszer', minute: 14 * 60),
          ],
        ),
      ) as Map<String, dynamic>;
      final lines = ((json['days'] as List).first as Map)['lines'] as List;
      expect(lines, ['14:00 Feladat: Gyógyszer', 'Feladat: Számla']);
    });
  });

  group('on screen', () {
    late AppDatabase db;
    late EventRepository events;
    late RecordRepository records;
    late ProviderContainer c;
    late SemanticsHandle handle;

    /// Wednesday 2026-11-11, noon in Budapest.
    Future<void> boot(
      WidgetTester tester, {
      Widget home = const TasksPage(),
      Size size = const Size(900, 1600),
      CalView? view,
      double? textScale,
    }) async {
      handle = tester.ensureSemantics();
      useSize(tester, size: size);
      db = await newDb();
      events = EventRepository(db);
      records = RecordRepository(db);
      await tester.pumpWidget(
        app(
          home,
          db,
          textScale: textScale,
          theme: appTheme(Brightness.light),
          extra: [
            appClockProvider.overrideWithValue(
              () => DateTime.utc(2026, 11, 11, 11),
            ),
            midnightTimerProvider.overrideWithValue(ManualTimers().make),
          ],
        ),
      );
      await tester.pumpAndSettle();
      c = ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
      if (view != null) {
        c.read(viewModeProvider.notifier).set(view);
        await tester.pumpAndSettle();
      }
    }

    Future<void> seed(
      WidgetTester tester,
      String id,
      String title, {
      DateTime? due,
      int? minute,
      int? estimate,
      String? repeat,
      bool done = false,
    }) async {
      await tester.runAsync(
        () => records.edit(
          kindTask,
          id,
          taskFields(
            title: title,
            due: due,
            dueMinute: minute,
            estimateMin: estimate,
            repeat: repeat,
            done: done,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<TaskView> reload(WidgetTester tester, String id) async => TaskView(
      (await tester.runAsync<SyncRecord?>(() => records.get(kindTask, id)))!,
    );

    Future<void> done(WidgetTester tester) async {
      handle.dispose();
      await shutdown(tester, db);
    }

    final nov13 = floating(2026, 11, 13);
    final nov11 = floating(2026, 11, 11);
    final timeButton = find.byKey(const Key('task-time'));

    Finder labelIn(Finder of, String text) =>
        find.descendant(of: of, matching: find.text(text));

    group('the editor', () {
      testWidgets('a task with no day has no time to give', (tester) async {
        await boot(tester);
        await tester.tap(find.text('Új feladat'));
        await tester.pumpAndSettle();
        expect(timeButton, findsNothing);
        expect(find.text('Ismétlődéshez adj meg határidőt.'), findsOneWidget);
        await done(tester);
      });

      testWidgets('with a day the button is there, and says "Időpont"', (
        tester,
      ) async {
        await boot(tester);
        await seed(tester, 'a', 'Gyógyszer', due: nov13);
        await tester.tap(find.text('Gyógyszer'));
        await tester.pumpAndSettle();
        expect(labelIn(timeButton, 'Időpont'), findsOneWidget);
        expect(find.byTooltip('Időpont törlése'), findsNothing);
        await done(tester);
      });

      testWidgets('a time is picked, shown and saved', (tester) async {
        await boot(tester);
        await seed(tester, 'a', 'Gyógyszer', due: nov13);
        await tester.tap(find.text('Gyógyszer'));
        await tester.pumpAndSettle();
        await tester.tap(timeButton);
        await tester.pumpAndSettle();
        await typeTimeInPicker(tester, 14, 30);
        expect(labelIn(timeButton, '14:30'), findsOneWidget);
        await tester.tap(find.text('Mentés'));
        await tester.pumpAndSettle();
        final t = await reload(tester, 'a');
        expect(t.dueMinute, 14 * 60 + 30);
        expect(t.record['dueTime'], '14:30');
        expect(t.due, nov13);
        await done(tester);
      });

      testWidgets('the picker starts at nine, and keeps what it is given', (
        tester,
      ) async {
        await boot(tester);
        await seed(tester, 'a', 'Gyógyszer', due: nov13);
        await tester.tap(find.text('Gyógyszer'));
        await tester.pumpAndSettle();
        await tester.tap(timeButton);
        await tester.pumpAndSettle();
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(labelIn(timeButton, '09:00'), findsOneWidget);
        await done(tester);
      });

      testWidgets('a time that is set is the one the picker starts at', (
        tester,
      ) async {
        await boot(tester);
        await seed(tester, 'a', 'Gyógyszer', due: nov13, minute: 10 * 60 + 35);
        await tester.tap(find.text('Gyógyszer'));
        await tester.pumpAndSettle();
        expect(labelIn(timeButton, '10:35'), findsOneWidget);
        await tester.tap(timeButton);
        await tester.pumpAndSettle();
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(labelIn(timeButton, '10:35'), findsOneWidget);
        await done(tester);
      });

      testWidgets('a picker that is dismissed changes nothing', (tester) async {
        await boot(tester);
        await seed(tester, 'a', 'Gyógyszer', due: nov13, minute: 600);
        await tester.tap(find.text('Gyógyszer'));
        await tester.pumpAndSettle();
        await tester.tap(timeButton);
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(5, 5)); // the barrier
        await tester.pumpAndSettle();
        expect(labelIn(timeButton, '10:00'), findsOneWidget);
        await done(tester);
      });

      testWidgets('a time is changed, and taken away', (tester) async {
        await boot(tester);
        await seed(tester, 'a', 'Gyógyszer', due: nov13, minute: 600);
        await tester.tap(find.text('Gyógyszer'));
        await tester.pumpAndSettle();
        await tester.tap(timeButton);
        await tester.pumpAndSettle();
        await typeTimeInPicker(tester, 16, 5);
        await tester.tap(find.text('Mentés'));
        await tester.pumpAndSettle();
        expect((await reload(tester, 'a')).dueMinute, 16 * 60 + 5);

        await tester.tap(find.text('Gyógyszer'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Időpont törlése'));
        await tester.pumpAndSettle();
        expect(labelIn(timeButton, 'Időpont'), findsOneWidget);
        expect(find.byTooltip('Időpont törlése'), findsNothing);
        await tester.tap(find.text('Mentés'));
        await tester.pumpAndSettle();
        final t = await reload(tester, 'a');
        expect(t.dueMinute, isNull);
        // (written as "none", so that taking it away syncs)
        expect(t.record.fields.containsKey('dueTime'), isTrue);
        expect(t.record['dueTime'], isNull);
        expect(t.due, nov13);
        await done(tester);
      });

      testWidgets('taking the day away takes the time with it', (tester) async {
        await boot(tester);
        await seed(tester, 'a', 'Gyógyszer', due: nov13, minute: 600);
        await tester.tap(find.text('Gyógyszer'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Határidő törlése'));
        await tester.pumpAndSettle();
        expect(timeButton, findsNothing);
        await tester.tap(find.text('Mentés'));
        await tester.pumpAndSettle();
        final t = await reload(tester, 'a');
        expect(t.due, isNull);
        expect(t.record['dueTime'], isNull);
        await done(tester);
      });

      testWidgets('a day set again starts with no time', (tester) async {
        await boot(tester);
        await seed(tester, 'a', 'Gyógyszer', due: nov13, minute: 600);
        await tester.tap(find.text('Gyógyszer'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Határidő törlése'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Határidő'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(labelIn(timeButton, 'Időpont'), findsOneWidget);
        await done(tester);
      });

      testWidgets('a new task is saved with its day and its time', (
        tester,
      ) async {
        await boot(tester);
        await tester.tap(find.text('Új feladat'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField).first, 'Orvos');
        await tester.tap(find.text('Határidő'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        await tester.tap(timeButton);
        await tester.pumpAndSettle();
        await typeTimeInPicker(tester, 7, 45);
        await tester.tap(find.text('Mentés'));
        await tester.pumpAndSettle();
        final all = await tester.runAsync(() => records.all(kindTask));
        final t = TaskView(all!.single);
        expect(t.title, 'Orvos');
        expect(t.due, isNotNull);
        expect(t.dueMinute, 7 * 60 + 45);
        await done(tester);
      });

      testWidgets('a task that repeats keeps its time when it is saved', (
        tester,
      ) async {
        await boot(tester);
        await seed(
          tester,
          'a',
          'Gyógyszer',
          due: nov13,
          minute: 8 * 60,
          repeat: 'FREQ=DAILY',
        );
        await tester.tap(find.text('Gyógyszer'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Mentés'));
        await tester.pumpAndSettle();
        final t = await reload(tester, 'a');
        expect(t.dueMinute, 8 * 60);
        expect(t.repeatRule, 'FREQ=DAILY');
        await done(tester);
      });

      testWidgets('saving does not re-stamp a time that did not change', (
        tester,
      ) async {
        await boot(tester);
        await seed(tester, 'a', 'Gyógyszer', due: nov13, minute: 600);
        final before = (await reload(tester, 'a')).record.fields['dueTime']!.ts;
        await tester.tap(find.text('Gyógyszer'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Mentés'));
        await tester.pumpAndSettle();
        final after = (await reload(tester, 'a')).record.fields['dueTime']!.ts;
        expect(after, before);
        await done(tester);
      });

      testWidgets(
        'both buttons and both crosses fit at 200 % text, in a narrow window',
        skip: !robotoAvailable,
        (tester) async {
          await boot(tester, size: const Size(360, 800), textScale: 2.0);
          await seed(tester, 'a', 'Gyógyszer', due: nov13, minute: 600);
          await tester.tap(find.text('Gyógyszer'));
          await tester.pumpAndSettle();
          expect(timeButton, findsOneWidget);
          expect(find.byTooltip('Időpont törlése'), findsOneWidget);
          expect(find.byTooltip('Határidő törlése'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await done(tester);
        },
      );
    });

    group('the lists', () {
      testWidgets('a task says its time under its title', (tester) async {
        await boot(tester);
        await seed(tester, 'a', 'Gyógyszer', due: nov13, minute: 14 * 60);
        await seed(tester, 'b', 'Számla', due: nov13);
        expect(
          find.textContaining('Határidő: 2026. november 13. 14:00'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Határidő: 2026. november 13. ·'),
          findsOneWidget,
          reason: 'the one with no time says the day only',
        );
        await done(tester);
      });

      testWidgets('on a day those with a time come first, by time', (
        tester,
      ) async {
        await boot(tester);
        await seed(tester, 'a', 'Aaa idő nélkül', due: nov13);
        await seed(tester, 'b', 'Bbb este', due: nov13, minute: 20 * 60);
        await seed(tester, 'c', 'Ccc reggel', due: nov13, minute: 7 * 60);
        double y(String t) => tester.getTopLeft(find.text(t)).dy;
        expect(y('Ccc reggel'), lessThan(y('Bbb este')));
        expect(y('Bbb este'), lessThan(y('Aaa idő nélkül')));
        await done(tester);
      });

      testWidgets('a repeating task ticked off comes back with its time', (
        tester,
      ) async {
        await boot(tester);
        await seed(
          tester,
          'a',
          'Gyógyszer',
          due: nov11,
          minute: 8 * 60,
          repeat: 'FREQ=DAILY',
        );
        final t = await reload(tester, 'a');
        final result = await tester.runAsync(
          () => TaskOps(records).complete(t, today: nov11),
        );
        expect(result!.comesBack, floating(2026, 11, 12));
        final back = await reload(tester, 'a');
        expect(back.due, floating(2026, 11, 12));
        expect(back.dueMinute, 8 * 60);
        expect(back.done, isFalse);
        await tester.runAsync(() => result.undo());
        final undone = await reload(tester, 'a');
        expect(undone.due, nov11);
        expect(undone.dueMinute, 8 * 60);
        await done(tester);
      });

      testWidgets('a partial edit of an older app keeps the time', (
        tester,
      ) async {
        await boot(tester);
        await seed(tester, 'a', 'Gyógyszer', due: nov13, minute: 600);
        // (an older version writes the fields it knows, and no others)
        await tester.runAsync(
          () => records.edit(kindTask, 'a', {'title': 'Más', 'done': true}),
        );
        final t = await reload(tester, 'a');
        expect(t.title, 'Más');
        expect(t.dueMinute, 600);
        await done(tester);
      });

      testWidgets('the search says the time of a task', (tester) async {
        await boot(tester, home: const SearchPage());
        await seed(tester, 'a', 'Gyógyszer', due: nov13, minute: 14 * 60);
        await tester.enterText(find.byType(TextField), 'gyógyszer');
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('hit-task-a')), findsOneWidget);
        expect(find.text('Határidő: 2026. november 13. 14:00'), findsOneWidget);
        await done(tester);
      });

      testWidgets('the tasks of a day for the calendar are in time order', (
        tester,
      ) async {
        await boot(tester);
        await seed(tester, 'a', 'idő nélkül', due: nov13);
        await seed(tester, 'b', 'délután', due: nov13, minute: 15 * 60);
        await seed(tester, 'c', 'reggel', due: nov13, minute: 6 * 60);
        final day = c.read(tasksByDayProvider)[nov13]!;
        expect(
          [for (final t in day) t.title],
          ['reggel', 'délután', 'idő nélkül'],
        );
        await done(tester);
      });
    });

    group('the hour grid', () {
      Finder block(String id) => find.byKey(ValueKey('task-block-$id'));
      Finder bar(String id) => find.byKey(ValueKey('task-bar-$id'));

      testWidgets('a task with a time is a block, at its time', (tester) async {
        await boot(tester, home: const HomePage(), view: CalView.day);
        await seed(tester, 'a', 'Reggel', due: nov11, minute: 8 * 60);
        await seed(tester, 'b', 'Délután', due: nov11, minute: 14 * 60);
        expect(block('a'), findsOneWidget);
        expect(block('b'), findsOneWidget);
        // six hours apart
        final gap =
            tester.getTopLeft(block('b')).dy - tester.getTopLeft(block('a')).dy;
        expect(gap, closeTo(6 * kHourHeight, 0.01));
        await done(tester);
      });

      testWidgets('it is as long as the task is estimated, or half an hour', (
        tester,
      ) async {
        await boot(tester, home: const HomePage(), view: CalView.day);
        await seed(
          tester,
          'a',
          'Hosszú',
          due: nov11,
          minute: 13 * 60,
          estimate: 90,
        );
        await seed(tester, 'b', 'Rövid', due: nov11, minute: 16 * 60);
        // (a block is a pixel shorter than its time: the gap between two)
        expect(
          tester.getSize(block('a')).height,
          closeTo(1.5 * kHourHeight - 1, 0.01),
        );
        expect(
          tester.getSize(block('b')).height,
          closeTo(0.5 * kHourHeight - 1, 0.01),
        );
        await done(tester);
      });

      testWidgets('the grid grows with the text, so does the place', (
        tester,
      ) async {
        await boot(
          tester,
          home: const HomePage(),
          view: CalView.day,
          textScale: 2.0,
        );
        await seed(tester, 'a', 'Reggel', due: nov11, minute: 8 * 60);
        await seed(tester, 'b', 'Délután', due: nov11, minute: 14 * 60);
        // (an hour is 1.6 times as tall at the largest text size)
        final gap =
            tester.getTopLeft(block('b')).dy - tester.getTopLeft(block('a')).dy;
        expect(gap, closeTo(6 * kHourHeight * 1.6, 0.01));
        await done(tester);
      }, skip: !robotoAvailable);

      testWidgets('a block that would pass midnight stops there', (
        tester,
      ) async {
        await boot(tester, home: const HomePage(), view: CalView.day);
        await seed(
          tester,
          'a',
          'Késő',
          due: nov11,
          minute: 23 * 60 + 30,
          estimate: 120,
        );
        expect(block('a'), findsOneWidget);
        expect(
          tester.getSize(block('a')).height,
          closeTo(0.5 * kHourHeight - 1, 0.01),
        );
        expect(tester.takeException(), isNull);
        await done(tester);
      });

      testWidgets('it is outlined, with a tick box and the title', (
        tester,
      ) async {
        await boot(tester, home: const HomePage(), view: CalView.day);
        await seed(tester, 'a', 'Gyógyszer', due: nov11, minute: 14 * 60);
        expect(
          find.descendant(
            of: block('a'),
            matching: find.byIcon(Icons.check_box_outline_blank),
          ),
          findsOneWidget,
        );
        expect(labelIn(block('a'), 'Gyógyszer'), findsOneWidget);
        final shape =
            tester.widget<Material>(block('a')).shape!
                as RoundedRectangleBorder;
        final scheme = Theme.of(tester.element(find.byType(HomePage)))
            .colorScheme;
        expect(shape.side.color, scheme.primary);
        await done(tester);
      });

      testWidgets('the time is written in it, when there is room', (
        tester,
      ) async {
        await boot(tester, home: const HomePage(), view: CalView.day);
        await seed(
          tester,
          'a',
          'Gyógyszer',
          due: nov11,
          minute: 14 * 60,
          estimate: 60,
        );
        expect(labelIn(block('a'), '14:00'), findsOneWidget);
        await done(tester);
      });

      testWidgets('it is not in the row of the tasks with no time', (
        tester,
      ) async {
        await boot(tester, home: const HomePage(), view: CalView.day);
        await seed(tester, 'a', 'Gyógyszer', due: nov11, minute: 14 * 60);
        expect(bar('a'), findsNothing);
        expect(find.text('feladat'), findsNothing);
        await seed(tester, 'b', 'Számla', due: nov11);
        expect(bar('b'), findsOneWidget);
        expect(block('b'), findsNothing);
        expect(find.text('feladat'), findsOneWidget);
        await done(tester);
      });

      testWidgets('an event and a task at the same time are side by side', (
        tester,
      ) async {
        await boot(tester, home: const HomePage(), view: CalView.day);
        await tester.runAsync(
          () => events.saveLocal(
            evt('e', 'Fogorvos', floating(2026, 11, 11, 14)),
          ),
        );
        await tester.pumpAndSettle();
        await seed(
          tester,
          'a',
          'Gyógyszer',
          due: nov11,
          minute: 14 * 60,
          estimate: 60,
        );
        final ev = tester.getRect(
          find
              .ancestor(
                of: find.text('Fogorvos'),
                matching: find.byType(Material),
              )
              .first,
        );
        final tk = tester.getRect(block('a'));
        // two columns: neither covers the other, together they fill the day
        expect(ev.overlaps(tk), isFalse);
        expect(ev.width, closeTo(tk.width, 1.5));
        expect(tk.top, closeTo(ev.top, 0.5));
        await done(tester);
      });

      testWidgets('a task alone has the whole width', (tester) async {
        await boot(tester, home: const HomePage(), view: CalView.day);
        await seed(tester, 'a', 'Gyógyszer', due: nov11, minute: 14 * 60);
        await seed(tester, 'b', 'Később', due: nov11, minute: 18 * 60);
        // (nothing at the same time: the same width, both of them wide)
        expect(
          tester.getSize(block('a')).width,
          closeTo(tester.getSize(block('b')).width, 0.01),
        );
        expect(tester.getSize(block('a')).width, greaterThan(400));
        await done(tester);
      });

      testWidgets('a screen reader hears its title, its day and its time', (
        tester,
      ) async {
        await boot(tester, home: const HomePage(), view: CalView.day);
        await seed(tester, 'a', 'Gyógyszer', due: nov11, minute: 14 * 60);
        expect(
          tester.getSemantics(
            find.bySemanticsLabel(
              'Feladat: Gyógyszer, szerda, 2026. november 11., 14:00',
            ),
          ),
          containsSemantics(isButton: true, hasTapAction: true),
        );
        await done(tester);
      });

      testWidgets('a tap opens the task, with its time', (tester) async {
        await boot(tester, home: const HomePage(), view: CalView.day);
        await seed(tester, 'a', 'Gyógyszer', due: nov11, minute: 14 * 60);
        await tester.tap(block('a'));
        await tester.pumpAndSettle();
        expect(find.text('Feladat szerkesztése'), findsOneWidget);
        expect(labelIn(timeButton, '14:00'), findsOneWidget);
        await done(tester);
      });

      testWidgets('a block of a day gone by is in the colour of an error', (
        tester,
      ) async {
        await boot(tester, home: const HomePage(), view: CalView.day);
        await seed(
          tester,
          'a',
          'Régi',
          due: floating(2026, 11, 9),
          minute: 9 * 60,
        );
        c.read(selectedDayProvider.notifier).set(DateTime.utc(2026, 11, 9));
        await tester.pumpAndSettle();
        final shape =
            tester.widget<Material>(block('a')).shape!
                as RoundedRectangleBorder;
        expect(
          shape.side.color,
          Theme.of(tester.element(find.byType(HomePage))).colorScheme.error,
        );
        await done(tester);
      });

      testWidgets('the week has the blocks in the columns of their days', (
        tester,
      ) async {
        await boot(tester, home: const HomePage(), view: CalView.week);
        await seed(tester, 'a', 'Szerdai', due: nov11, minute: 14 * 60);
        await seed(
          tester,
          'b',
          'Csütörtöki',
          due: floating(2026, 11, 12),
          minute: 14 * 60,
        );
        const colW = (900 - 52) / 7;
        double x(String id) => tester.getCenter(block(id)).dx;
        expect(x('a'), inInclusiveRange(52 + 2 * colW, 52 + 3 * colW));
        expect(x('b'), inInclusiveRange(52 + 3 * colW, 52 + 4 * colW));
        await done(tester);
      });

      testWidgets('the panel under the month has the blocks, too', (
        tester,
      ) async {
        await boot(tester, home: const HomePage(), size: const Size(420, 900));
        await seed(tester, 'a', 'Gyógyszer', due: nov11, minute: 14 * 60);
        expect(block('a'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await done(tester);
      });

      testWidgets('taking the time away moves the task to the row', (
        tester,
      ) async {
        await boot(tester, home: const HomePage(), view: CalView.day);
        await seed(tester, 'a', 'Gyógyszer', due: nov11, minute: 14 * 60);
        expect(block('a'), findsOneWidget);
        await tester.runAsync(
          () => records.edit(kindTask, 'a', {'dueTime': null}),
        );
        await tester.pumpAndSettle();
        expect(block('a'), findsNothing);
        expect(bar('a'), findsOneWidget);
        // ... and back
        await tester.runAsync(
          () => records.edit(kindTask, 'a', {'dueTime': '09:15'}),
        );
        await tester.pumpAndSettle();
        expect(block('a'), findsOneWidget);
        expect(bar('a'), findsNothing);
        await done(tester);
      });

      testWidgets('a time with no day is nothing to put on a grid', (
        tester,
      ) async {
        await boot(tester, home: const HomePage(), view: CalView.day);
        await tester.runAsync(
          () => records.edit(kindTask, 'a', {
            'title': 'Egyedül',
            'dueTime': '14:00',
            'done': false,
          }),
        );
        await tester.pumpAndSettle();
        expect(block('a'), findsNothing);
        expect(find.text('Egyedül'), findsNothing);
        await done(tester);
      });
    });

    group('the month', () {
      Finder chip(String id) => find.byKey(ValueKey('month-task-$id'));

      testWidgets('the cell has what has a time in the order of the day', (
        tester,
      ) async {
        await boot(
          tester,
          home: const HomePage(),
          size: const Size(1280, 1700),
        );
        await tester.runAsync(
          () => events.saveAll([
            evt('e', 'Fogorvos', floating(2026, 11, 11, 14)),
            evt(
              'f',
              'Szabadnap',
              floating(2026, 11, 11),
              allDay: true,
              len: const Duration(days: 1),
            ),
          ]),
        );
        await tester.pumpAndSettle();
        await seed(tester, 'a', 'Napközben', due: nov11);
        await seed(tester, 'b', 'Késői', due: nov11, minute: 15 * 60 + 30);
        await seed(tester, 'c', 'Korai', due: nov11, minute: 9 * 60);
        // (the cells of the grid: the day under it names the same things)
        Finder inGrid(Finder f) =>
            find.descendant(of: find.byType(MonthView), matching: f);
        double y(Finder f) => tester.getTopLeft(f).dy;
        final order = [
          inGrid(find.text('Szabadnap')),
          inGrid(find.text('09:00 Korai')),
          inGrid(find.text('14:00 Fogorvos')),
          inGrid(find.text('15:30 Késői')),
          inGrid(find.text('Napközben')),
        ];
        for (final f in order) {
          expect(f, findsOneWidget);
        }
        for (var i = 1; i < order.length; i++) {
          expect(y(order[i - 1]), lessThan(y(order[i])), reason: 'row $i');
        }
        await done(tester);
      });

      testWidgets('a bar says the time, as the bar of an event does', (
        tester,
      ) async {
        await boot(
          tester,
          home: const HomePage(),
          size: const Size(1280, 1700),
        );
        await seed(tester, 'a', 'Gyógyszer', due: nov11, minute: 8 * 60 + 5);
        expect(labelIn(chip('a'), '08:05 Gyógyszer'), findsOneWidget);
        await seed(tester, 'b', 'Számla', due: nov11);
        expect(labelIn(chip('b'), 'Számla'), findsOneWidget);
        await done(tester);
      });

      testWidgets('a bar in a cell with no room for the time has the title', (
        tester,
      ) async {
        // (a cell of about 80 px: wide enough for a bar, not for "08:00 " in
        // front of the title)
        await boot(tester, home: const HomePage(), size: const Size(560, 1700));
        await seed(tester, 'a', 'Gyógyszer', due: nov11, minute: 8 * 60);
        expect(labelIn(chip('a'), 'Gyógyszer'), findsOneWidget);
        expect(find.text('08:00 Gyógyszer'), findsNothing);
        // ... and the time is still heard
        expect(
          find.bySemanticsLabel('Feladat: Gyógyszer, 08:00'),
          findsOneWidget,
        );
        await done(tester);
      });

      testWidgets('in a narrow cell there is no room for the time', (
        tester,
      ) async {
        await boot(tester, home: const HomePage(), size: const Size(360, 800));
        await seed(tester, 'a', 'Gyógyszer', due: nov11, minute: 8 * 60);
        // (dots only: a ring for the task, and the day tells what is on it)
        expect(find.text('08:00 Gyógyszer'), findsNothing);
        expect(
          find.bySemanticsLabel(
            'szerda, 2026. november 11., nincs esemény, 1 feladat, ma',
          ),
          findsOneWidget,
        );
        await done(tester);
      });

      testWidgets('a screen reader hears the time of a bar', (tester) async {
        await boot(
          tester,
          home: const HomePage(),
          size: const Size(1280, 1700),
        );
        await seed(tester, 'a', 'Gyógyszer', due: nov11, minute: 14 * 60);
        expect(
          tester.getSemantics(
            find.bySemanticsLabel('Feladat: Gyógyszer, 14:00'),
          ),
          containsSemantics(isButton: true, hasTapAction: true),
        );
        await done(tester);
      });
    });

    group('the list (Napirend)', () {
      testWidgets('has the time of a task where an event has its own', (
        tester,
      ) async {
        await boot(tester, home: const HomePage(), view: CalView.agenda);
        await seed(tester, 'a', 'Gyógyszer', due: nov11, minute: 14 * 60);
        await seed(tester, 'b', 'Számla', due: nov11);
        final row = find.byKey(const ValueKey('agenda-task-a'));
        expect(labelIn(row, '14:00'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('agenda-task-b')),
            matching: find.byIcon(Icons.check_box_outline_blank),
          ),
          findsOneWidget,
        );
        await done(tester);
      });

      testWidgets('puts the tasks among the events, in the order of the day', (
        tester,
      ) async {
        await boot(tester, home: const HomePage(), view: CalView.agenda);
        await tester.runAsync(
          () => events.saveAll([
            evt('e', 'Fogorvos', floating(2026, 11, 11, 14)),
            evt('f', 'Reggeli edzés', floating(2026, 11, 11, 7)),
            evt(
              'g',
              'Szabadnap',
              floating(2026, 11, 11),
              allDay: true,
              len: const Duration(days: 1),
            ),
          ]),
        );
        await tester.pumpAndSettle();
        await seed(tester, 'a', 'Napközben', due: nov11);
        await seed(tester, 'b', 'Gyógyszer', due: nov11, minute: 9 * 60);
        await seed(tester, 'c', 'Számla', due: nov11, minute: 16 * 60);
        // (the list: the banner above it names the workout, too)
        double y(String t) => tester
            .getTopLeft(
              find.descendant(
                of: find.byKey(const Key('agenda-list')),
                matching: find.textContaining(t),
              ),
            )
            .dy;
        final order = [
          'Szabadnap',
          'Reggeli edzés',
          'Gyógyszer',
          'Fogorvos',
          'Számla',
          'Napközben',
        ];
        for (var i = 1; i < order.length; i++) {
          expect(
            y(order[i - 1]),
            lessThan(y(order[i])),
            reason: '${order[i - 1]} before ${order[i]}',
          );
        }
        await done(tester);
      });

      testWidgets('a screen reader hears the time of the deadline', (
        tester,
      ) async {
        await boot(tester, home: const HomePage(), view: CalView.agenda);
        await seed(tester, 'a', 'Gyógyszer', due: nov11, minute: 14 * 60);
        expect(
          find.bySemanticsLabel(
            'Feladat: Gyógyszer, határidő: 2026. november 11. 14:00',
          ),
          findsOneWidget,
        );
        await done(tester);
      });

      testWidgets('a late task says its day and time in the "Késésben" list', (
        tester,
      ) async {
        await boot(tester, home: const HomePage(), view: CalView.agenda);
        await seed(
          tester,
          'a',
          'Régi',
          due: floating(2026, 11, 9),
          minute: 14 * 60,
        );
        expect(find.text('Késésben'), findsOneWidget);
        expect(
          find.textContaining('határidő: 2026. november 9. 14:00'),
          findsOneWidget,
        );
        await done(tester);
      });

      testWidgets('a tap opens the task', (tester) async {
        await boot(tester, home: const HomePage(), view: CalView.agenda);
        await seed(tester, 'a', 'Gyógyszer', due: nov11, minute: 14 * 60);
        await tester.tap(find.byKey(const ValueKey('agenda-task-a')));
        await tester.pumpAndSettle();
        expect(find.text('Feladat szerkesztése'), findsOneWidget);
        expect(labelIn(timeButton, '14:00'), findsOneWidget);
        await done(tester);
      });
    });

    group('in a large text and in the dark', () {
      for (final (name, size, view) in [
        ('the month, wide', const Size(1280, 900), CalView.month),
        ('the month, on a phone', const Size(360, 800), CalView.month),
        ('the week', const Size(1280, 900), CalView.week),
        ('the week, narrow', const Size(360, 800), CalView.week),
        ('the day', const Size(1280, 900), CalView.day),
        ('the day, narrow', const Size(360, 800), CalView.day),
        ('the list', const Size(360, 800), CalView.agenda),
      ]) {
        testWidgets(
          '$name at 200 %: nothing overflows',
          skip: !robotoAvailable,
          (tester) async {
            await boot(
              tester,
              home: const HomePage(),
              size: size,
              view: view,
              textScale: 2.0,
            );
            // a crowded day: events, and tasks with and without a time, which
            // overlap one another
            await tester.runAsync(
              () => events.saveAll([
                evt('e', 'Fogorvos', floating(2026, 11, 11, 14)),
                evt(
                  'f',
                  'Hosszú esemény',
                  floating(2026, 11, 11, 13),
                  len: const Duration(hours: 3),
                ),
              ]),
            );
            await tester.pumpAndSettle();
            await seed(tester, 'a', 'Gyógyszer', due: nov11, minute: 14 * 60);
            await seed(
              tester,
              'b',
              'Hosszú nevű feladat sok szóval',
              due: nov11,
              minute: 14 * 60,
              estimate: 120,
            );
            await seed(tester, 'c', 'Idő nélküli', due: nov11);
            await seed(tester, 'd', 'Késő', due: nov11, minute: 23 * 60 + 50);
            expect(tester.takeException(), isNull);
            await done(tester);
          },
        );
      }
    });
  });
}
