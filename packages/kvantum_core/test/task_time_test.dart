import 'package:kvantum_core/kvantum_core.dart';
import 'package:test/test.dart';

/// A task record with the given raw fields.
TaskView task(Map<String, Object?> fields, {int ts = 1, String dev = 'd'}) =>
    TaskView(
      SyncRecord(
        id: 't',
        kind: kindTask,
      ).edit({'title': 'T', ...fields}, ts: ts, dev: dev),
    );

DateTime d(int y, int m, int day) => floating(y, m, day);

void main() {
  group('a time of day as text', () {
    test('is two digits, a colon, two digits', () {
      expect(clockText(0), '00:00');
      expect(clockText(5), '00:05');
      expect(clockText(59), '00:59');
      expect(clockText(60), '01:00');
      expect(clockText(14 * 60 + 30), '14:30');
      expect(clockText(23 * 60 + 59), '23:59');
    });

    test('is read back, to the minute, for every minute of the day', () {
      for (var m = 0; m < 24 * 60; m++) {
        expect(parseClockText(clockText(m)), m, reason: clockText(m));
      }
    });

    test('reads what is written exactly in that form', () {
      expect(parseClockText('00:00'), 0);
      expect(parseClockText('09:05'), 9 * 60 + 5);
      expect(parseClockText('14:30'), 870);
      expect(parseClockText('19:59'), 19 * 60 + 59);
      expect(parseClockText('20:00'), 20 * 60);
      expect(parseClockText('23:59'), 1439);
    });

    test('reads nothing else', () {
      for (final v in <Object?>[
        null,
        5,
        870,
        true,
        '',
        ' ',
        '7:5',
        '07:5',
        '7:05',
        '24:00',
        '25:00',
        '14:60',
        '14:99',
        '14:30:00',
        '14.30',
        ' 14:30',
        '14:30 ',
        '14:30\n',
        '1430',
        'ab:cd',
        '-1:30',
        '+1:30',
        '2026-11-16',
        '１４:30', // (full-width digits)
      ]) {
        expect(parseClockText(v), isNull, reason: '$v');
      }
    });
  });

  group('the time of a task', () {
    test('is the time its record says, on the day it is due', () {
      final t = task({'due': '2026-11-16', 'dueTime': '14:30'});
      expect(t.dueMinute, 870);
      expect(t.due, d(2026, 11, 16));
    });

    test('is none when the record says none', () {
      expect(task({'due': '2026-11-16'}).dueMinute, isNull);
      expect(task({'due': '2026-11-16', 'dueTime': null}).dueMinute, isNull);
    });

    test('is none when what is written is no time', () {
      for (final v in <Object?>['7:5', '24:00', 870, true, '', 'délután 2']) {
        expect(
          task({'due': '2026-11-16', 'dueTime': v}).dueMinute,
          isNull,
          reason: '$v',
        );
      }
    });

    test('is none without a day, whatever the record still carries', () {
      // (a device that does not know the time can take the day away)
      expect(task({'dueTime': '14:30'}).dueMinute, isNull);
      expect(task({'due': null, 'dueTime': '14:30'}).dueMinute, isNull);
      expect(task({'due': 'holnap', 'dueTime': '14:30'}).dueMinute, isNull);
    });

    test('midnight is a time like any other', () {
      expect(task({'due': '2026-11-16', 'dueTime': '00:00'}).dueMinute, 0);
    });

    test('does not make the task overdue before its day is over', () {
      final t = task({'due': '2026-11-16', 'dueTime': '08:00'});
      expect(t.isOverdue(d(2026, 11, 16)), isFalse);
      expect(t.isOverdue(d(2026, 11, 17)), isTrue);
    });
  });

  group('taskFields with a time', () {
    test('writes it as text, next to the day', () {
      final f = taskFields(
        title: 'Gyógyszer',
        due: d(2026, 11, 17),
        dueMinute: 14 * 60,
      );
      expect(f['due'], '2026-11-17');
      expect(f['dueTime'], '14:00');
    });

    test('writes "no time" as null, so that taking a time away syncs', () {
      final f = taskFields(title: 'T', due: d(2026, 11, 17));
      expect(f.containsKey('dueTime'), isTrue);
      expect(f['dueTime'], isNull);
      final plain = taskFields(title: 'T');
      expect(plain.containsKey('dueTime'), isTrue);
      expect(plain['dueTime'], isNull);
    });

    test('takes the first and the last minute of the day', () {
      expect(
        taskFields(title: 'T', due: d(2026, 11, 17), dueMinute: 0)['dueTime'],
        '00:00',
      );
      expect(
        taskFields(
          title: 'T',
          due: d(2026, 11, 17),
          dueMinute: 1439,
        )['dueTime'],
        '23:59',
      );
    });

    test('refuses a minute outside the day', () {
      for (final m in [-1, 1440, 2000, -600]) {
        expect(
          () => taskFields(title: 'T', due: d(2026, 11, 17), dueMinute: m),
          throwsA(
            isA<ArgumentError>().having(
              (e) => e.message,
              'message',
              'Az időpont 00:00 és 23:59 között lehet.',
            ),
          ),
          reason: '$m',
        );
      }
    });

    test('refuses a time without a day', () {
      expect(
        () => taskFields(title: 'T', dueMinute: 600),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            'Az időponthoz határidő kell.',
          ),
        ),
      );
    });

    test('goes with a rule: the time stays on every round', () {
      final f = taskFields(
        title: 'Gyógyszer',
        due: d(2026, 11, 17),
        dueMinute: 8 * 60,
        repeat: 'FREQ=DAILY',
      );
      expect(f['dueTime'], '08:00');
      expect(f['repeat'], 'FREQ=DAILY');
    });

    test('leaves the other fields as they were', () {
      final f = taskFields(
        title: ' Gyógyszer ',
        notes: ' n ',
        due: d(2026, 11, 17),
        dueMinute: 600,
        estimateMin: 20,
        priority: 3,
        energyNeed: 4,
      );
      expect(f['title'], 'Gyógyszer');
      expect(f['notes'], 'n');
      expect(f['estimateMin'], 20);
      expect(f['priority'], 3);
      expect(f['energyNeed'], 4);
      expect(f['done'], false);
      expect(f['deleted'], false);
    });

    test('is read back by the view', () {
      final t = task(
        taskFields(title: 'T', due: d(2026, 11, 17), dueMinute: 14 * 60 + 5),
      );
      expect(t.dueMinute, 14 * 60 + 5);
    });
  });

  group('a time and the devices that sync it', () {
    test('an edit of another field keeps the time (an older app)', () {
      var r = SyncRecord(id: 't', kind: kindTask).edit(
        taskFields(title: 'T', due: d(2026, 11, 17), dueMinute: 600),
        ts: 1,
        dev: 'new',
      );
      // an older version writes only the fields it knows
      r = r.edit({'title': 'Új cím', 'done': true}, ts: 2, dev: 'old');
      final t = TaskView(r);
      expect(t.title, 'Új cím');
      expect(t.dueMinute, 600);
    });

    test('a record from an older app has no time', () {
      final r = SyncRecord(id: 't', kind: kindTask).edit(
        {'title': 'T', 'due': '2026-11-17', 'priority': 2},
        ts: 1,
        dev: 'old',
      );
      expect(TaskView(r).dueMinute, isNull);
    });

    test('a time that was taken away stays away when the devices meet', () {
      final base = SyncRecord(id: 't', kind: kindTask).edit(
        taskFields(title: 'T', due: d(2026, 11, 17), dueMinute: 600),
        ts: 1,
        dev: 'a',
      );
      final removedOnB = base.edit(
        taskFields(title: 'T', due: d(2026, 11, 17)),
        ts: 5,
        dev: 'b',
      );
      final editedOnA = base.edit({'notes': 'x'}, ts: 3, dev: 'a');
      final merged = TaskView(editedOnA.merge(removedOnB));
      expect(merged.dueMinute, isNull);
      expect(merged.notes, 'x');
      // (and the other way round: the same record)
      expect(TaskView(removedOnB.merge(editedOnA)).dueMinute, isNull);
    });

    test('the newer time wins, whichever device wrote it', () {
      final base = SyncRecord(id: 't', kind: kindTask).edit(
        taskFields(title: 'T', due: d(2026, 11, 17), dueMinute: 600),
        ts: 1,
        dev: 'a',
      );
      final moved = base.edit({'dueTime': '15:30'}, ts: 9, dev: 'b');
      expect(TaskView(base.merge(moved)).dueMinute, 15 * 60 + 30);
      expect(TaskView(moved.merge(base)).dueMinute, 15 * 60 + 30);
    });

    test('saving a form with the same time does not re-stamp it', () {
      final first = SyncRecord(id: 't', kind: kindTask).edit(
        taskFields(title: 'T', due: d(2026, 11, 17), dueMinute: 600),
        ts: 1,
        dev: 'a',
      );
      final again = first.edit(
        taskFields(title: 'T', due: d(2026, 11, 17), dueMinute: 600),
        ts: 9,
        dev: 'b',
      );
      expect(again.fields['dueTime']!.ts, 1);
      expect(again.fields['dueTime']!.dev, 'a');
    });
  });

  group('the order of the task lists', () {
    TaskView named(String title, Map<String, Object?> fields) => TaskView(
      SyncRecord(
        id: title,
        kind: kindTask,
      ).edit({'title': title, ...fields}, ts: 1, dev: 'd'),
    );

    List<String> sorted(List<TaskView> list) => [
      for (final t in ([...list]..sort(compareTasks))) t.title,
    ];

    test('open tasks come before done ones', () {
      final list = [
        named('kész', {'due': '2026-11-01', 'done': true}),
        named('nyitott', {'due': '2026-12-01'}),
      ];
      expect(sorted(list), ['nyitott', 'kész']);
    });

    test('the earlier day comes first, a task with no day last', () {
      final list = [
        named('nincs', {}),
        named('később', {'due': '2026-11-18'}),
        named('előbb', {'due': '2026-11-16'}),
      ];
      expect(sorted(list), ['előbb', 'később', 'nincs']);
    });

    test('on a day those with a time come first, the earlier time first', () {
      final list = [
        named('idő nélkül', {'due': '2026-11-16'}),
        named('délután', {'due': '2026-11-16', 'dueTime': '14:00'}),
        named('reggel', {'due': '2026-11-16', 'dueTime': '08:30'}),
        named('éjfél', {'due': '2026-11-16', 'dueTime': '00:00'}),
      ];
      expect(sorted(list), ['éjfél', 'reggel', 'délután', 'idő nélkül']);
    });

    test('the day decides before the time', () {
      final list = [
        named('holnap reggel', {'due': '2026-11-17', 'dueTime': '07:00'}),
        named('ma este', {'due': '2026-11-16', 'dueTime': '21:00'}),
        named('ma idő nélkül', {'due': '2026-11-16'}),
      ];
      expect(sorted(list), ['ma este', 'ma idő nélkül', 'holnap reggel']);
    });

    test('at the same time the higher priority, then the title', () {
      final list = [
        named('b', {'due': '2026-11-16', 'dueTime': '10:00', 'priority': 2}),
        named('a', {'due': '2026-11-16', 'dueTime': '10:00', 'priority': 2}),
        named('c', {'due': '2026-11-16', 'dueTime': '10:00', 'priority': 3}),
        // (the title is compared without regard to the case: "a2" after "a")
        named('A2', {'due': '2026-11-16', 'dueTime': '10:00', 'priority': 2}),
      ];
      expect(sorted(list), ['c', 'a', 'A2', 'b']);
    });

    test('a time with no day is no time (it is the order of the day)', () {
      final list = [
        named('B', {'dueTime': '08:00'}),
        named('A', {}),
      ];
      expect(sorted(list), ['A', 'B']);
    });

    test('the order does not depend on the order they come in', () {
      final base = [
        named('1', {'due': '2026-11-16', 'dueTime': '14:00'}),
        named('2', {'due': '2026-11-16', 'dueTime': '08:00'}),
        named('3', {'due': '2026-11-16'}),
        named('4', {'due': '2026-11-17', 'dueTime': '06:00'}),
        named('5', {}),
        named('6', {'due': '2026-11-15', 'done': true}),
      ];
      final expected = sorted(base);
      expect(expected, ['2', '1', '3', '4', '5', '6']);
      for (var shift = 1; shift < base.length; shift++) {
        final rotated = [...base.skip(shift), ...base.take(shift)];
        expect(sorted(rotated), expected, reason: 'rotated by $shift');
      }
      expect(sorted(base.reversed.toList()), expected);
    });
  });

  group('the assistant is not told the time of a task', () {
    test('the data for the model is the same with and without it', () {
      final today = d(2026, 11, 16);
      final timed = task({
        'due': '2026-11-17',
        'dueTime': '14:00',
        'estimateMin': 30,
      });
      final plain = task({'due': '2026-11-17', 'estimateMin': 30});
      final a = tasksForTool([timed], today: today);
      final b = tasksForTool([plain], today: today);
      expect(a, b);
      final text = a.toString();
      expect(text, isNot(contains('14:00')));
      expect(text, isNot(contains('dueTime')));
    });
  });
}
