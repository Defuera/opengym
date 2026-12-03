import 'package:flutter_test/flutter_test.dart';
import 'package:opengym/data/health_segment_channel.dart';
import 'package:opengym/data/health_tracker_source.dart';
import 'package:opengym/data/tracker_segments.dart';
import 'package:opengym/data/tracker_source.dart';
import 'package:opengym/data/tracker_write_mapping.dart';
import 'package:opengym/models.dart';

final DateTime _t0 = DateTime(2026, 12, 2, 18);
final DateTime _t1 = DateTime(2026, 12, 2, 19);
int _ms(DateTime d) => d.millisecondsSinceEpoch;

Session _session(List<Exercise> ex) => Session(
      id: 's1',
      kind: 'gym',
      type: 'Gym',
      startedAt: _ms(_t0),
      endedAt: _ms(_t1),
      exercises: ex,
    );

SetEntry _done(int reps, double kg, {int? at}) => SetEntry(reps: reps, kg: kg, done: true, at: at);

class _Channel implements SegmentChannel {
  _Channel({this.ok = true, this.error});
  final bool ok;
  final Object? error;
  final List<WorkoutWrite> got = <WorkoutWrite>[];

  @override
  Future<bool> writeSession(WorkoutWrite w) async {
    got.add(w);
    if (error != null) {
      throw error!;
    }
    return ok;
  }
}

class _Source extends HealthTrackerSource {
  _Source(SegmentChannel c, {required bool android}) : super(channel: c, android: android);
  final List<WorkoutWrite> plugin = <WorkoutWrite>[];

  @override
  Future<bool> writePluginWorkout(WorkoutWrite w) async {
    plugin.add(w);
    return true;
  }
}

void main() {
  group('segment type', () {
    test('names map to types, specific rules first', () {
      final Map<String, SegmentType> cases = <String, SegmentType>{
        'Bench press': SegmentType.benchPress,
        'Incline Bench': SegmentType.benchPress,
        'Back squat': SegmentType.squat,
        'Romanian deadlift': SegmentType.deadlift,
        'Lat pulldown': SegmentType.latPullDown,
        'Leg press': SegmentType.legPress,
        'Seated leg curl': SegmentType.legCurl,
        'Leg extension': SegmentType.legExtension,
        'Walking lunges': SegmentType.lunge,
        'Pull-ups': SegmentType.pullUp,
        'Plank': SegmentType.plank,
        'Hip thrust': SegmentType.hipThrust,
        'Overhead press': SegmentType.shoulderPress,
        'Barbell overhead press': SegmentType.barbellShoulderPress,
        'Biceps curl': SegmentType.armCurl,
        'Dumbbell row': SegmentType.dumbbellRow,
        'Lateral raise': SegmentType.lateralRaise,
        'Front raise': SegmentType.frontRaise,
        'Crunches': SegmentType.crunch,
        'Sit-ups': SegmentType.sitUp,
        'Back extension': SegmentType.backExtension,
        'Hanging leg raise': SegmentType.legRaise,
        'Kettlebell swing': SegmentType.kettlebellSwing,
        'Burpees': SegmentType.burpee,
        'Power clean': SegmentType.weightlifting,
      };
      cases.forEach((String name, SegmentType t) => expect(segmentTypeFor(name), t, reason: name));
    });

    test('an unknown name is weightlifting for sets and other workout for time; rowing is not a row', () {
      expect(segmentTypeFor('Cable fly'), SegmentType.weightlifting);
      expect(segmentTypeFor('Treadmill', isTime: true), SegmentType.otherWorkout);
      expect(segmentTypeFor('Rowing', isTime: true), SegmentType.otherWorkout);
      expect(segmentTypeFor('Plank', isTime: true), SegmentType.plank);
    });
  });

  group('segment times', () {
    test('no set time: done sets spread evenly in order, no overlap, inside the session', () {
      final Session s = _session(<Exercise>[
        Exercise(id: 'a', name: 'Squat', sets: <SetEntry>[_done(5, 100), SetEntry(reps: 5, kg: 100), _done(5, 100)]),
        Exercise(id: 'b', name: 'Bench press', sets: <SetEntry>[_done(8, 60)]),
      ]);
      final List<WorkoutSegment> g = segmentsFor(s, _t0, _t1);
      expect(g.length, 3, reason: 'the planned set is not written');
      expect(g.map((WorkoutSegment x) => x.name), <String>['Squat', 'Squat', 'Bench press']);
      expect(g.map((WorkoutSegment x) => x.setIndex), <int>[0, 1, 0]);
      expect(g.first.start, _t0);
      expect(g.last.end, _t1);
      for (int i = 0; i < g.length - 1; i++) {
        expect(g[i].end.isAfter(g[i + 1].start), isFalse);
        expect(g[i].start.isBefore(g[i].end), isTrue);
      }
      expect(g[0].end.difference(g[0].start), const Duration(minutes: 20));
    });

    test('with set times: a segment ends at the time, never before the last one ends, never outside the session', () {
      final Session s = _session(<Exercise>[
        Exercise(id: 'a', name: 'Squat', sets: <SetEntry>[
          _done(5, 100, at: _ms(_t0.add(const Duration(minutes: 10)))),
          _done(5, 100, at: _ms(_t0.add(const Duration(minutes: 10, seconds: 20)))),
          _done(5, 100, at: _ms(_t1.add(const Duration(minutes: 5)))),
        ]),
      ]);
      final List<WorkoutSegment> g = segmentsFor(s, _t0, _t1);
      expect(g.length, 3);
      expect(g[0].end, _t0.add(const Duration(minutes: 10)));
      expect(g[0].start, _t0.add(const Duration(minutes: 10) - setWindow));
      expect(g[1].start, g[0].end, reason: 'cut so it does not overlap');
      expect(g[2].end, _t1, reason: 'clamped into the session');
      for (final WorkoutSegment x in g) {
        expect(x.start.isBefore(_t0), isFalse);
        expect(x.end.isAfter(_t1), isFalse);
      }
    });

    test('weight, reps and time entries', () {
      final Session s = _session(<Exercise>[
        Exercise(id: 'a', name: 'Bench press', sets: <SetEntry>[_done(8, 62.5), _done(12, 0)]),
        Exercise(id: 'b', name: 'Treadmill', measure: measureTime, sets: <SetEntry>[SetEntry.time(20, distanceKm: 2.5, done: true)]),
      ]);
      final List<WorkoutSegment> g = segmentsFor(s, _t0, _t1);
      expect(g[0].kg, 62.5);
      expect(g[0].reps, 8);
      expect(g[1].kg, isNull, reason: 'no weight is not 0 kg');
      expect(g[2].type, SegmentType.otherWorkout);
      expect(g[2].reps, 0);
      expect(g[2].kg, isNull);
    });
  });

  group('notes', () {
    test('one line per exercise with done sets only', () {
      final Session s = _session(<Exercise>[
        Exercise(id: 'a', name: 'Bench press', sets: <SetEntry>[_done(8, 60), _done(8, 62.5), SetEntry(reps: 8, kg: 65)]),
        Exercise(id: 'b', name: 'Pull-ups', sets: <SetEntry>[_done(10, 0)]),
        Exercise(id: 'c', name: 'Skipped', sets: <SetEntry>[SetEntry(reps: 5, kg: 5)]),
        Exercise(id: 'd', name: 'Treadmill', measure: measureTime, sets: <SetEntry>[SetEntry.time(20, distanceKm: 2.5, done: true)]),
      ]);
      expect(notesFor(s), 'Bench press: 8 × 60 kg, 8 × 62.5 kg\nPull-ups: 10 reps\nTreadmill: 20 min, 2.5 km');
    });

    test('is cut at the limit', () {
      final Session s = _session(<Exercise>[
        Exercise(id: 'a', name: 'Squat', sets: <SetEntry>[for (int i = 0; i < 100; i++) _done(5, 100)]),
      ]);
      expect(notesFor(s).length, lessThanOrEqualTo(notesLongest));
      expect(notesFor(s).endsWith('…'), isTrue);
    });
  });

  group('workout write', () {
    test('a strength session carries segments, notes and the session id; a run does not', () {
      final WorkoutWrite w = workoutWriteFor(_session(<Exercise>[
        Exercise(id: 'a', name: 'Squat', sets: <SetEntry>[_done(5, 100)]),
      ]))!;
      expect(w.segments.length, 1);
      expect(w.notes, 'Squat: 5 × 100 kg');
      expect(w.sessionId, 's1');
      final Session run = Session(
        id: 'r',
        kind: 'gym',
        type: 'Run',
        startedAt: _ms(_t0),
        endedAt: _ms(_t1),
        exercises: <Exercise>[Exercise(id: 'a', name: 'Run', measure: measureTime, sets: <SetEntry>[SetEntry.time(30, done: true)])],
      );
      expect(workoutWriteFor(run)!.segments, isEmpty);
      expect(workoutWriteFor(run)!.notes, isNull);
    });

    test('the channel gets the segment as plain data', () {
      final WorkoutSegment g = WorkoutSegment(name: 'Squat', type: SegmentType.squat, start: _t0, end: _t1, reps: 5, kg: 100, setIndex: 0);
      expect(segmentJson(g), <String, Object?>{'type': 'squat', 'startMs': _ms(_t0), 'endMs': _ms(_t1), 'reps': 5, 'kg': 100.0, 'setIndex': 0});
    });
  });

  group('source chooses the path', () {
    final WorkoutWrite withSegs = workoutWriteFor(_session(<Exercise>[
      Exercise(id: 'a', name: 'Squat', sets: <SetEntry>[_done(5, 100)]),
    ]))!;
    final WorkoutWrite plain = WorkoutWrite(kind: WorkoutKind.running, title: 'Run', start: _t0, end: _t1);

    test('android with segments writes through the channel only', () async {
      final _Channel c = _Channel();
      final _Source s = _Source(c, android: true);
      expect(await s.writeWorkout(withSegs), isTrue);
      expect(c.got.length, 1);
      expect(s.plugin, isEmpty);
    });

    test('android without segments also writes through the channel only', () async {
      final _Channel c = _Channel();
      final _Source s = _Source(c, android: true);
      expect(await s.writeWorkout(plain), isTrue);
      expect(c.got.length, 1);
      expect(s.plugin, isEmpty);
    });

    test('iPhone uses the plugin even with segments', () async {
      final _Channel c = _Channel();
      final _Source s = _Source(c, android: false);
      await s.writeWorkout(withSegs);
      expect(c.got, isEmpty);
      expect(s.plugin.length, 1);
    });

    test('a failed or refused channel write is not written and never uses the plugin', () async {
      for (final _Channel c in <_Channel>[_Channel(error: StateError('x')), _Channel(ok: false)]) {
        final _Source s = _Source(c, android: true);
        expect(await s.writeWorkout(withSegs), isFalse);
        expect(c.got.length, 1);
        expect(s.plugin, isEmpty);
      }
    });
  });
}
