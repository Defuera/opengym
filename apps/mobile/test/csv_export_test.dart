import 'package:flutter_test/flutter_test.dart';
import 'package:opengym/csv_export.dart';
import 'package:opengym/models.dart';

int _at(int y, int m, int d, [int h = 9, int min = 5]) => DateTime(y, m, d, h, min).millisecondsSinceEpoch;

Session _gym(String id, int at, List<Exercise> ex, {String source = 'app', int? ended, String? focus = 'Upper'}) =>
    Session(
      id: id,
      kind: 'gym',
      type: 'Gym',
      focus: focus,
      startedAt: at,
      endedAt: ended ?? at + 3600000,
      exercises: ex,
      source: source,
    );

Exercise _ex(String name, List<SetEntry> sets, {String? comment}) =>
    Exercise(id: name, name: name, sets: sets, comment: comment);

void main() {
  final DateTime now = DateTime(2026, 12, 7, 12);

  test('one row per set with the exact header', () {
    final CsvExport? out = buildCsvExport(
      <Session>[
        _gym('a', _at(2026, 12, 1), <Exercise>[
          _ex('Bench', <SetEntry>[
            SetEntry(reps: 8, kg: 62.5, done: true),
            SetEntry(reps: 6, kg: 60, isMax: true, failed: true, done: true),
          ], comment: 'felt good'),
        ]),
      ],
      now: now,
    );
    final List<String> lines = out!.content.trimRight().split('\r\n');
    expect(lines[0], 'date,start_time,session_type,focus,exercise,set_number,reps,kg,to_max,failed,minutes,distance_km,note');
    expect(lines[1], '2026-12-01,09:05,Gym,Upper,Bench,1,8,62.5,,,,,felt good');
    expect(lines[2], '2026-12-01,09:05,Gym,Upper,Bench,2,6,60,yes,yes,,,felt good');
    expect(out.name, 'gym-days-exercises-2026-12-01_2026-12-07.csv');
    expect(out.content.endsWith('\r\n'), isTrue);
  });

  test('bodyweight set writes 0 kg', () {
    final CsvExport out = buildCsvExport(
      <Session>[_gym('a', _at(2026, 12, 1), <Exercise>[_ex('Pull-up', <SetEntry>[SetEntry(reps: 5, kg: 0, done: true)])])],
      now: now,
    )!;
    expect(out.content.split('\r\n')[1], '2026-12-01,09:05,Gym,Upper,Pull-up,1,5,0,,,,,');
  });

  test('a time set has empty reps and kg', () {
    final CsvExport out = buildCsvExport(
      <Session>[
        _gym('a', _at(2026, 12, 1), <Exercise>[
          Exercise(id: 'r', name: 'Row', measure: measureTime, sets: <SetEntry>[SetEntry.time(12.5, distanceKm: 3, done: true)]),
        ]),
      ],
      now: now,
    )!;
    expect(out.content.split('\r\n')[1], '2026-12-01,09:05,Gym,Upper,Row,1,,,,,12.5,3,');
  });

  test('a session with no exercises is one activity row', () {
    final Session run = Session(
      id: 'r',
      kind: 'activity',
      type: 'Run',
      startedAt: _at(2026, 12, 2, 18, 30),
      endedAt: _at(2026, 12, 2, 19, 10),
      minutes: 40,
      distanceKm: 7.2,
      note: 'easy',
    );
    final CsvExport out = buildCsvExport(<Session>[run], now: now)!;
    expect(out.content.split('\r\n')[1], '2026-12-02,18:30,Run,,,,,,,,40,7.2,easy');
  });

  test('an imported session has an empty start time', () {
    final CsvExport out = buildCsvExport(
      <Session>[_gym('i', _at(2026, 11, 3, 0, 0), <Exercise>[_ex('Squat', <SetEntry>[SetEntry(reps: 5, kg: 100)])], source: 'import')],
      now: now,
    )!;
    expect(out.content.split('\r\n')[1], '2026-11-03,,Gym,Upper,Squat,1,5,100,,,,,');
  });

  test('commas, quotes and line breaks are quoted', () {
    final CsvExport out = buildCsvExport(
      <Session>[
        _gym('a', _at(2026, 12, 1), <Exercise>[
          _ex('Curl, "EZ"', <SetEntry>[SetEntry(reps: 10, kg: 20)], comment: 'line1\nline2'),
        ]),
      ],
      now: now,
    )!;
    expect(out.content, contains('"Curl, ""EZ"""'));
    expect(out.content, contains('"line1\nline2"'));
    expect(csvCell('plain'), 'plain');
  });

  test('last month keeps 30 days, everything keeps all', () {
    final List<Session> all = <Session>[
      _gym('old', _at(2026, 10, 1), <Exercise>[_ex('A', <SetEntry>[SetEntry(reps: 1, kg: 1)])]),
      _gym('new', _at(2026, 12, 1), <Exercise>[_ex('B', <SetEntry>[SetEntry(reps: 1, kg: 1)])]),
    ];
    final CsvExport month = buildCsvExport(all, now: now, days: 30)!;
    expect(month.sessions, 1);
    expect(month.content, isNot(contains(',A,')));
    expect(month.name, 'gym-days-exercises-2026-11-07_2026-12-07.csv');
    final CsvExport every = buildCsvExport(all, now: now)!;
    expect(every.sessions, 2);
    expect(every.name, 'gym-days-exercises-2026-10-01_2026-12-07.csv');
  });

  test('no session in the period gives null', () {
    expect(buildCsvExport(<Session>[], now: now), isNull);
    final Session old = _gym('old', _at(2026, 9, 1), <Exercise>[_ex('A', <SetEntry>[SetEntry(reps: 1, kg: 1)])]);
    expect(buildCsvExport(<Session>[old], now: now, days: 30), isNull);
  });

  test('an open session (no end time) is excluded', () {
    final Session open = Session(
      id: 'o',
      kind: 'gym',
      type: 'Gym',
      startedAt: _at(2026, 12, 6),
      exercises: <Exercise>[_ex('Open', <SetEntry>[SetEntry(reps: 1, kg: 1)])],
    );
    expect(buildCsvExport(<Session>[open], now: now), isNull);
  });

  test('rows are sorted by start time, oldest first', () {
    final CsvExport out = buildCsvExport(
      <Session>[
        _gym('b', _at(2026, 12, 5), <Exercise>[_ex('Second', <SetEntry>[SetEntry(reps: 1, kg: 1)])]),
        _gym('a', _at(2026, 12, 2), <Exercise>[_ex('First', <SetEntry>[SetEntry(reps: 1, kg: 1)])]),
      ],
      now: now,
    )!;
    expect(out.content.indexOf('First'), lessThan(out.content.indexOf('Second')));
  });
}
