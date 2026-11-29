import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:kvantum_app/data/db.dart';
import 'package:kvantum_app/data/event_repository.dart';
import 'package:kvantum_app/data/record_repository.dart';
import 'package:kvantum_app/providers.dart';
import 'package:kvantum_app/ui/a11y.dart';
import 'package:kvantum_app/ui/home_page.dart';
import 'package:kvantum_app/ui/month_view.dart';
import 'package:kvantum_app/ui/theme.dart';
import 'package:kvantum_core/kvantum_core.dart';

import 'support/harness.dart';
import 'support/manual_timers.dart';
import 'support/real_fonts.dart';

/// The open tasks on the days they are due: in every view of the calendar.
///
/// Text is in Roboto, the font Android draws the app in: the test font (Ahem)
/// is a square per letter and says nothing about what fits (a two-digit day
/// number breaks in a narrow week column in Ahem, not in Roboto).
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  setUpAll(() async {
    ensureTimeZones();
    await initializeDateFormatting('hu');
    if (robotoAvailable) await loadRoboto();
  });

  late AppDatabase db;
  late EventRepository events;
  late RecordRepository records;
  late ProviderContainer c;
  late SemanticsHandle handle;

  Future<void> addTask(
    WidgetTester tester,
    String id,
    String title,
    DateTime? due, {
    bool done = false,
  }) async {
    await tester.runAsync(
      () => records.edit(
        kindTask,
        id,
        taskFields(title: title, due: due, done: done),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Wednesday 2026-11-11, noon in Budapest. The month on show is November:
  /// its grid runs from Monday 26 October to Sunday 6 December.
  Future<void> boot(
    WidgetTester tester, {
    Size size = const Size(1280, 900),
    CalView view = CalView.month,
    bool seed = true,
    double? textScale,
    bool dark = false,
  }) async {
    handle = tester.ensureSemantics();
    useSize(tester, size: size);
    db = await newDb();
    events = EventRepository(db);
    records = RecordRepository(db);
    await tester.pumpWidget(
      app(
        const HomePage(),
        db,
        textScale: textScale,
        theme: appTheme(Brightness.light),
        darkTheme: appTheme(Brightness.dark),
        themeMode: dark ? ThemeMode.dark : ThemeMode.light,
        extra: [
          appClockProvider.overrideWithValue(
            () => DateTime.utc(2026, 11, 11, 11),
          ),
          midnightTimerProvider.overrideWithValue(ManualTimers().make),
        ],
      ),
    );
    await tester.pumpAndSettle();
    c = ProviderScope.containerOf(tester.element(find.byType(HomePage)));
    if (seed) {
      await tester.runAsync(
        () => events.saveAll([
          evt('a', 'Fogorvos', floating(2026, 11, 11, 14)),
          evt(
            'b',
            'Szabadnap',
            floating(2026, 11, 11),
            allDay: true,
            len: const Duration(days: 1),
          ),
        ]),
      );
      await tester.pumpAndSettle();
      await addTask(tester, 't1', 'Késő feladat', floating(2026, 11, 9));
      await addTask(tester, 't2', 'Mai feladat', floating(2026, 11, 11));
      await addTask(tester, 't3', 'Holnapi feladat', floating(2026, 11, 12));
      await addTask(tester, 't4', 'Jövő heti feladat', floating(2026, 11, 18));
      await addTask(
        tester,
        't5',
        'Kész feladat',
        floating(2026, 11, 12),
        done: true,
      );
      await addTask(tester, 't6', 'Dátum nélkül', null);
      await addTask(tester, 't7', 'Törölt feladat', floating(2026, 11, 12));
      await tester.runAsync(() => records.delete(kindTask, 't7'));
      await tester.pumpAndSettle();
      // an item of a checklist is no task of a day, whatever date it has
      await tester.runAsync(
        () => records.edit(
          kindTask,
          'p1',
          taskFields(
            title: 'Részfeladat',
            due: floating(2026, 11, 12),
            parent: 't3',
            pos: 1,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }
    if (view != CalView.month) {
      c.read(viewModeProvider.notifier).set(view);
      await tester.pumpAndSettle();
    }
  }

  Future<void> done(WidgetTester tester) async {
    handle.dispose();
    await shutdown(tester, db);
  }

  SemanticsNode node(WidgetTester tester, String label) =>
      tester.getSemantics(find.bySemanticsLabel(label));

  /// The hollow rings of the tasks in the cells of a narrow month.
  Finder rings() => find.byWidgetPredicate((w) {
    final k = w.key;
    return k is ValueKey<String> && k.value.startsWith('month-task-dot-');
  });

  Finder monthTask(String id) => find.byKey(ValueKey('month-task-$id'));
  Finder taskBar(String id) => find.byKey(ValueKey('task-bar-$id'));

  /// The colour of the outline of a task bar or a task chip.
  Color edgeOf(WidgetTester tester, Finder f) {
    final shape = tester.widget<Material>(f).shape! as RoundedRectangleBorder;
    return shape.side.color;
  }

  ColorScheme schemeOf(WidgetTester tester) =>
      Theme.of(tester.element(find.byType(HomePage))).colorScheme;

  group('the month', () {
    testWidgets('an open task is in the cell of the day it is due', (
      tester,
    ) async {
      await boot(tester);
      for (final id in ['t1', 't2', 't3', 't4']) {
        expect(monthTask(id), findsOneWidget, reason: id);
      }
      // done, deleted, without a day, and the item of a checklist: not there
      for (final id in ['t5', 't6', 't7', 'p1']) {
        expect(monthTask(id), findsNothing, reason: id);
      }
      expect(find.text('Késő feladat'), findsOneWidget);
      expect(find.text('Kész feladat'), findsNothing);
      expect(find.text('Dátum nélkül'), findsNothing);
      expect(find.text('Törölt feladat'), findsNothing);
      expect(find.text('Részfeladat'), findsNothing);
      await done(tester);
    });

    testWidgets('and in no other: the words of each cell count its tasks', (
      tester,
    ) async {
      await boot(tester);
      for (final label in [
        'hétfő, 2026. november 9., nincs esemény, 1 feladat',
        'szerda, 2026. november 11., 2 esemény, 1 feladat, ma',
        // (the done, the deleted and the checklist item are not counted)
        'csütörtök, 2026. november 12., nincs esemény, 1 feladat',
        'szerda, 2026. november 18., nincs esemény, 1 feladat',
      ]) {
        expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
      }
      // a day without a task says nothing about tasks
      expect(
        find.bySemanticsLabel('péntek, 2026. november 13., nincs esemény'),
        findsOneWidget,
      );
      await done(tester);
    });

    testWidgets('a task bar is outlined and has a tick box, an event not', (
      tester,
    ) async {
      await boot(tester);
      expect(
        find.descendant(
          of: monthTask('t2'),
          matching: find.byIcon(Icons.check_box_outline_blank),
        ),
        findsOneWidget,
      );
      // (the bar of the event: the nearest Material around its title)
      final eventBar = find
          .ancestor(of: find.text('Fogorvos'), matching: find.byType(Material))
          .first;
      expect(
        find.descendant(
          of: eventBar,
          matching: find.byIcon(Icons.check_box_outline_blank),
        ),
        findsNothing,
      );
      await done(tester);
    });

    testWidgets('a late task is in the colour of an error, the others not', (
      tester,
    ) async {
      await boot(tester);
      final scheme = schemeOf(tester);
      expect(edgeOf(tester, monthTask('t1')), scheme.error);
      for (final id in ['t2', 't3', 't4']) {
        expect(edgeOf(tester, monthTask(id)), scheme.primary, reason: id);
      }
      await done(tester);
    });

    testWidgets('a tap on a task opens the task', (tester) async {
      await boot(tester);
      await tester.tap(monthTask('t3'));
      await tester.pumpAndSettle();
      expect(find.text('Feladat szerkesztése'), findsOneWidget);
      expect(
        find.widgetWithText(TextFormField, 'Holnapi feladat'),
        findsOneWidget,
      );
      await done(tester);
    });

    testWidgets('a screen reader hears "Feladat: …", "Késésben lévő …"', (
      tester,
    ) async {
      await boot(tester);
      expect(
        node(tester, 'Feladat: Mai feladat'),
        containsSemantics(isButton: true, hasTapAction: true),
      );
      expect(
        node(tester, 'Késésben lévő feladat: Késő feladat'),
        containsSemantics(isButton: true, hasTapAction: true),
      );
      await done(tester);
    });

    testWidgets('what does not fit is one link, and says what is behind it', (
      tester,
    ) async {
      await boot(tester, seed: false);
      await tester.runAsync(
        () => events.saveAll([
          evt('e0', 'Egyetlen', floating(2026, 11, 20, 8)),
          for (var i = 0; i < 5; i++)
            evt('m$i', 'Sok $i', floating(2026, 11, 21, 8 + i)),
        ]),
      );
      await tester.pumpAndSettle();
      for (var i = 0; i < 6; i++) {
        await addTask(tester, 'a$i', 'Teendő $i', floating(2026, 11, 20));
      }
      for (var i = 0; i < 5; i++) {
        await addTask(tester, 'b$i', 'Tennivaló $i', floating(2026, 11, 21));
      }
      // 20th: one event, then the tasks - only tasks are left out
      expect(
        find.bySemanticsLabel(
          RegExp(r'^\d+ további feladat, a nap megnyitása$'),
        ),
        findsOneWidget,
      );
      // 21st: events first, so the events are left out, and the tasks with them
      expect(
        find.bySemanticsLabel(
          RegExp(
            r'^\d+ további esemény, \d+ további feladat, a nap '
            r'megnyitása$',
          ),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await done(tester);
    });

    testWidgets('a done task leaves the day, a moved one goes to its new day', (
      tester,
    ) async {
      await boot(tester);
      await tester.runAsync(() => records.edit(kindTask, 't2', {'done': true}));
      await tester.pumpAndSettle();
      expect(monthTask('t2'), findsNothing);
      expect(
        find.bySemanticsLabel('szerda, 2026. november 11., 2 esemény, ma'),
        findsOneWidget,
      );
      await tester.runAsync(
        () => records.edit(kindTask, 't3', {'due': '2026-11-13'}),
      );
      await tester.pumpAndSettle();
      expect(
        find.bySemanticsLabel(
          'péntek, 2026. november 13., nincs esemény, 1 feladat',
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('csütörtök, 2026. november 12., nincs esemény'),
        findsOneWidget,
      );
      // ... and a task that is ticked off again comes back
      await tester.runAsync(
        () => records.edit(kindTask, 't2', {'done': false}),
      );
      await tester.pumpAndSettle();
      expect(monthTask('t2'), findsOneWidget);
      await done(tester);
    });
  });

  group('the month on a narrow screen (dots)', () {
    testWidgets('a task is a hollow ring; the cell tells how many', (
      tester,
    ) async {
      await boot(tester, size: const Size(360, 800));
      expect(rings(), findsNWidgets(4));
      // no bars, no titles in the grid: dots only (the day under it has the
      // bar of today's task)
      expect(monthTask('t2'), findsNothing);
      expect(
        find.descendant(
          of: find.byType(MonthView),
          matching: find.text('Mai feladat'),
        ),
        findsNothing,
      );
      expect(
        find.bySemanticsLabel(
          'szerda, 2026. november 11., 2 esemény, 1 feladat, ma',
        ),
        findsOneWidget,
      );
      await done(tester);
    });

    testWidgets('a ring is not a filled dot: it has an outline and no fill', (
      tester,
    ) async {
      await boot(tester, size: const Size(360, 800));
      final ring = tester.widget<Container>(rings().first);
      final deco = ring.decoration! as BoxDecoration;
      expect(deco.shape, BoxShape.circle);
      expect(deco.color, isNull);
      expect(deco.border, isNotNull);
      await done(tester);
    });

    testWidgets('a late task is a red ring', (tester) async {
      await boot(tester, size: const Size(360, 800));
      final scheme = schemeOf(tester);
      final colours = {
        for (final w in tester.widgetList<Container>(rings()))
          ((w.decoration! as BoxDecoration).border! as Border).top.color,
      };
      // one for the day gone by, the others in the colour of the app
      expect(colours, {scheme.error, scheme.primary});
      await done(tester);
    });

    testWidgets('it is the ring of the late task that is red, no other', (
      tester,
    ) async {
      await boot(tester, size: const Size(360, 800));
      final scheme = schemeOf(tester);
      Color ringOf(String id) {
        final w = tester.widget<Container>(
          find.byKey(ValueKey('month-task-dot-$id')),
        );
        return ((w.decoration! as BoxDecoration).border! as Border).top.color;
      }

      expect(ringOf('t1'), scheme.error);
      for (final id in ['t2', 't3', 't4']) {
        expect(ringOf(id), scheme.primary, reason: id);
      }
      await done(tester);
    });

    testWidgets('events first, then the rings; four marks, then "+N"', (
      tester,
    ) async {
      await boot(tester, size: const Size(360, 800), seed: false);
      await tester.runAsync(
        () => events.saveAll([
          for (var i = 0; i < 2; i++)
            evt('e$i', 'Esemény $i', floating(2026, 11, 20, 8 + i)),
        ]),
      );
      await tester.pumpAndSettle();
      for (var i = 0; i < 3; i++) {
        await addTask(tester, 'k$i', 'Teendő $i', floating(2026, 11, 20));
      }
      // 2 events + 3 tasks = 5 marks: 3 are drawn (two dots and a ring) and "+2"
      expect(rings(), findsOneWidget);
      expect(find.text('+2'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('month-dots')),
          matching: find.byType(Container),
        ),
        findsNWidgets(3),
      );
      await done(tester);
    });

    testWidgets('a cell with tasks only has rings and no dots', (tester) async {
      await boot(tester, size: const Size(360, 800), seed: false);
      await addTask(tester, 'k', 'Egyedül', floating(2026, 11, 20));
      expect(rings(), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          'péntek, 2026. november 20., nincs esemény, 1 feladat',
        ),
        findsOneWidget,
      );
      await done(tester);
    });
  });

  group('the day under (or beside) the month', () {
    testWidgets('the panel shows the tasks of the chosen day in a row', (
      tester,
    ) async {
      await boot(tester);
      // today: two events and one task
      expect(
        tester.widget<Text>(find.byKey(const Key('day-count'))).data,
        '2 esemény · 1 feladat',
      );
      expect(taskBar('t2'), findsOneWidget);
      expect(taskBar('t3'), findsNothing);
      expect(find.text('feladat'), findsOneWidget); // the label of the row
      c.read(selectedDayProvider.notifier).set(DateTime.utc(2026, 11, 12));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.byKey(const Key('day-count'))).data,
        '1 feladat',
      );
      expect(taskBar('t3'), findsOneWidget);
      expect(taskBar('t2'), findsNothing);
      await done(tester);
    });

    testWidgets('a day with nothing on it says so, and has no task row', (
      tester,
    ) async {
      await boot(tester);
      c.read(selectedDayProvider.notifier).set(DateTime.utc(2026, 11, 13));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.byKey(const Key('day-count'))).data,
        'Nincs esemény erre a napra.',
      );
      expect(find.text('feladat'), findsNothing);
      await done(tester);
    });

    testWidgets('a day with events only is counted as it was', (tester) async {
      await boot(tester, seed: false);
      await tester.runAsync(
        () => events.saveLocal(evt('e', 'Egy', floating(2026, 11, 11, 9))),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.byKey(const Key('day-count'))).data,
        '1 esemény',
      );
      await done(tester);
    });

    testWidgets('a tap on a task of the panel opens the task', (tester) async {
      await boot(tester);
      await tester.tap(taskBar('t2'));
      await tester.pumpAndSettle();
      expect(find.text('Feladat szerkesztése'), findsOneWidget);
      await done(tester);
    });

    testWidgets('under the grid too, on a phone', (tester) async {
      await boot(tester, size: const Size(420, 900));
      expect(taskBar('t2'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await done(tester);
    });
  });

  group('the week', () {
    testWidgets('each task is in the column of its day', (tester) async {
      await boot(tester, view: CalView.week);
      const colW = (1280 - 52) / 7;
      double centre(String id) => tester.getCenter(taskBar(id)).dx;
      bool inColumn(String id, int i) =>
          centre(id) > 52 + i * colW && centre(id) < 52 + (i + 1) * colW;
      expect(inColumn('t1', 0), isTrue, reason: 'Monday the 9th');
      expect(inColumn('t2', 2), isTrue, reason: 'Wednesday the 11th');
      expect(inColumn('t3', 3), isTrue, reason: 'Thursday the 12th');
      // (the 18th is next week; the others are not tasks of a day)
      for (final id in ['t4', 't5', 't6', 't7', 'p1']) {
        expect(taskBar(id), findsNothing, reason: id);
      }
      await done(tester);
    });

    testWidgets('the row has its label, under the all-day events', (
      tester,
    ) async {
      await boot(tester, view: CalView.week);
      expect(find.text('feladat'), findsOneWidget);
      expect(find.text('egész nap'), findsOneWidget);
      final allDay = tester.getTopLeft(find.text('egész nap')).dy;
      final tasks = tester.getTopLeft(find.text('feladat')).dy;
      expect(tasks, greaterThan(allDay));
      await done(tester);
    });

    testWidgets('a week without tasks has no row', (tester) async {
      await boot(tester, view: CalView.week);
      await tester.tap(find.byTooltip('Következő'));
      await tester.pumpAndSettle();
      // the week of the 16th: only 'Jövő heti feladat' (the 18th)
      expect(taskBar('t4'), findsOneWidget);
      await tester.tap(find.byTooltip('Következő'));
      await tester.pumpAndSettle();
      expect(find.text('feladat'), findsNothing);
      expect(find.text('egész nap'), findsNothing);
      await done(tester);
    });

    testWidgets('three in a column, then a link that opens the day', (
      tester,
    ) async {
      await boot(tester, view: CalView.week, seed: false);
      for (var i = 0; i < 5; i++) {
        await addTask(tester, 'w$i', 'Heti $i', floating(2026, 11, 10));
      }
      expect(find.byKey(const ValueKey('task-bar-w0')), findsOneWidget);
      expect(find.byKey(const ValueKey('task-bar-w2')), findsOneWidget);
      expect(find.byKey(const ValueKey('task-bar-w3')), findsNothing);
      expect(find.text('+2 további'), findsOneWidget);
      await tester.tap(
        find.bySemanticsLabel('2 további feladat, a nap megnyitása'),
      );
      await tester.pumpAndSettle();
      // the day view, on that day, with all five
      expect(c.read(viewModeProvider), CalView.day);
      expect(c.read(selectedDayProvider), DateTime.utc(2026, 11, 10));
      for (var i = 0; i < 5; i++) {
        expect(find.byKey(ValueKey('task-bar-w$i')), findsOneWidget);
      }
      expect(find.textContaining('további'), findsNothing);
      await done(tester);
    });

    testWidgets('a task is read with its day, as events are', (tester) async {
      await boot(tester, view: CalView.week);
      expect(
        node(tester, 'Feladat: Mai feladat, szerda, 2026. november 11.'),
        containsSemantics(isButton: true, hasTapAction: true),
      );
      expect(
        node(
          tester,
          'Késésben lévő feladat: Késő feladat, hétfő, 2026. november 9.',
        ),
        containsSemantics(isButton: true, hasTapAction: true),
      );
      await done(tester);
    });

    testWidgets('a late task is in the colour of an error', (tester) async {
      await boot(tester, view: CalView.week);
      final scheme = schemeOf(tester);
      expect(edgeOf(tester, taskBar('t1')), scheme.error);
      expect(edgeOf(tester, taskBar('t2')), scheme.primary);
      await done(tester);
    });
  });

  group('the day', () {
    testWidgets(
      'shows the tasks of the day, and of the next one after a step',
      (tester) async {
        await boot(tester, view: CalView.day);
        expect(taskBar('t2'), findsOneWidget);
        expect(taskBar('t3'), findsNothing);
        await tester.tap(find.byTooltip('Következő'));
        await tester.pumpAndSettle();
        expect(taskBar('t3'), findsOneWidget);
        expect(taskBar('t2'), findsNothing);
        // the done one and the deleted one of the day are not there
        expect(taskBar('t5'), findsNothing);
        expect(taskBar('t7'), findsNothing);
        await done(tester);
      },
    );

    testWidgets('every task of the day is there, with no link', (tester) async {
      await boot(tester, view: CalView.day, seed: false);
      for (var i = 0; i < 6; i++) {
        await addTask(tester, 'd$i', 'Napi $i', floating(2026, 11, 11));
      }
      for (var i = 0; i < 6; i++) {
        expect(find.byKey(ValueKey('task-bar-d$i')), findsOneWidget);
      }
      expect(find.textContaining('további'), findsNothing);
      await done(tester);
    });

    testWidgets('a task of a day gone by is late', (tester) async {
      await boot(tester, view: CalView.day);
      c.read(selectedDayProvider.notifier).set(DateTime.utc(2026, 11, 9));
      await tester.pumpAndSettle();
      expect(edgeOf(tester, taskBar('t1')), schemeOf(tester).error);
      await done(tester);
    });

    testWidgets('a tap opens the task', (tester) async {
      await boot(tester, view: CalView.day);
      await tester.tap(taskBar('t2'));
      await tester.pumpAndSettle();
      expect(find.text('Feladat szerkesztése'), findsOneWidget);
      await done(tester);
    });

    testWidgets('a task with no title still has a bar, and a name', (
      tester,
    ) async {
      await boot(tester, view: CalView.day, seed: false);
      await tester.runAsync(
        () => records.edit(kindTask, 'n', {
          'title': '',
          'due': '2026-11-11',
          'done': false,
        }),
      );
      await tester.pumpAndSettle();
      expect(taskBar('n'), findsOneWidget);
      expect(find.text('(nincs cím)'), findsOneWidget);
      await done(tester);
    });
  });

  group('the list (Napirend)', () {
    testWidgets('has the same tasks on the same days', (tester) async {
      await boot(tester, view: CalView.agenda);
      expect(find.textContaining('Késő feladat'), findsOneWidget);
      expect(find.textContaining('Mai feladat'), findsOneWidget);
      expect(find.textContaining('Holnapi feladat'), findsOneWidget);
      expect(find.textContaining('Jövő heti feladat'), findsOneWidget);
      for (final title in [
        'Kész feladat',
        'Dátum nélkül',
        'Törölt feladat',
        'Részfeladat',
      ]) {
        expect(find.textContaining(title), findsNothing, reason: title);
      }
      final today = tester.getTopLeft(find.text('Ma · szerda, nov. 11.')).dy;
      final task = tester.getTopLeft(find.textContaining('Mai feladat')).dy;
      final tomorrow = tester
          .getTopLeft(find.text('Holnap · csütörtök, nov. 12.'))
          .dy;
      expect(task, greaterThan(today));
      expect(task, lessThan(tomorrow));
      await done(tester);
    });
  });

  group('in a large text and in the dark', () {
    for (final (name, size, view) in [
      ('the month, wide', const Size(1280, 900), CalView.month),
      ('the month, narrow', const Size(360, 800), CalView.month),
      ('the month, on a phone', const Size(420, 900), CalView.month),
      ('the week', const Size(1280, 900), CalView.week),
      ('the week, narrow', const Size(360, 800), CalView.week),
      ('the day', const Size(1280, 900), CalView.day),
      ('the day, narrow', const Size(360, 800), CalView.day),
      ('the list', const Size(360, 800), CalView.agenda),
    ]) {
      for (final (label, scale, dark) in [
        ('at 200 %', 2.0, false),
        ('in the dark', 1.0, true),
        ('at 200 % in the dark', 2.0, true),
      ]) {
        testWidgets('$name $label: nothing overflows', skip: !robotoAvailable, (
          tester,
        ) async {
          await boot(
            tester,
            size: size,
            view: view,
            textScale: scale,
            dark: dark,
          );
          // (seeded days are crowded: three tasks on one day too)
          for (var i = 0; i < 3; i++) {
            await addTask(tester, 'x$i', 'Zsúfolt $i', floating(2026, 11, 11));
          }
          expect(tester.takeException(), isNull);
          await done(tester);
        });
      }
    }
  });

  group('the words', () {
    test('a cell counts the tasks only when there are some', () {
      final d = DateTime.utc(2026, 11, 12);
      expect(
        spokenCell(day: d, events: 2, today: false, inMonth: true),
        'csütörtök, 2026. november 12., 2 esemény',
      );
      expect(
        spokenCell(day: d, events: 0, tasks: 3, today: true, inMonth: false),
        'csütörtök, 2026. november 12., nincs esemény, 3 feladat, ma, '
        'másik hónap',
      );
      expect(spokenTaskCount(1), '1 feladat');
    });
  });
}
