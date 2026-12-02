import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opengym/data/tracker_prefs.dart';
import 'package:opengym/data/tracker_source.dart';
import 'package:opengym/data/tracker_sync.dart';
import 'package:opengym/data/tracker_writer.dart';
import 'package:opengym/models.dart';
import 'package:opengym/screens/home_recent.dart';
import 'package:opengym/screens/tracker_switches.dart';

import 'support/fake_convex_client.dart';

int _ms(int day, [int h = 18]) => DateTime(2026, 11, day, h).millisecondsSinceEpoch;

Session _s(String id, int day, {int? end, bool text = false}) => Session(
      id: id,
      kind: 'gym',
      type: 'Gym',
      startedAt: _ms(day),
      endedAt: text ? _ms(day) : (end ?? _ms(day, 19)),
      exercises: <Exercise>[
        Exercise(id: 'e$id', name: 'Bench press', sets: <SetEntry>[SetEntry(reps: 8, kg: 60, done: true)]),
      ],
    );

({TrackerWriter writer, FakeTrackerSource source, InMemoryTrackerPrefs prefs}) _make(
  List<Session> sessions, {
  bool on = true,
  Set<String> written = const <String>{},
}) {
  final FakeTrackerSource source = FakeTrackerSource();
  final InMemoryTrackerPrefs prefs = InMemoryTrackerPrefs(TrackerPrefsState(writeOn: on, writtenIds: written));
  final TrackerSettings settings = TrackerSettings(prefs);
  return (writer: TrackerWriter(source: source, settings: settings, sessions: () => sessions), source: source, prefs: prefs);
}

List<String> _ids(FakeTrackerSource s) => s.written.map((WorkoutWrite w) => w.sessionId ?? '').toList();

void main() {
  group('backfill', () {
    test('writes only unwritten sessions, oldest first, and skips what the mapping rejects', () async {
      final m = _make(
        <Session>[_s('c', 20), _s('a', 10), _s('done', 12), _s('text', 14, text: true), _s('b', 15)],
        written: <String>{'done'},
      );
      await m.writer.settings.load();
      await m.writer.backfill();
      expect(_ids(m.source), <String>['a', 'b', 'c']);
      expect(m.prefs.state.writtenIds, <String>{'done', 'a', 'b', 'c'});
      // A later run writes nothing again.
      await m.writer.backfill();
      expect(m.source.written, hasLength(3));
    });

    test('a failure does not stop the rest and is tried again at the next run', () async {
      final m = _make(<Session>[_s('a', 10), _s('b', 11), _s('c', 12)]);
      await m.writer.settings.load();
      final FailOnce store = FailOnce(m.source, 'b');
      final TrackerWriter w = TrackerWriter(source: store, settings: m.writer.settings, sessions: () => <Session>[_s('a', 10), _s('b', 11), _s('c', 12)]);
      await w.backfill();
      expect(_ids(m.source), <String>['a', 'c']);
      expect(m.prefs.state.writtenIds, <String>{'a', 'c'});
      await w.backfill();
      expect(_ids(m.source), <String>['a', 'c', 'b']);
    });

    test('does not run twice at once: each session is written one time', () async {
      final m = _make(<Session>[_s('a', 10), _s('b', 11)]);
      await m.writer.settings.load();
      await Future.wait(<Future<void>>[m.writer.backfill(), m.writer.backfill()]);
      expect(_ids(m.source), <String>['a', 'b']);
    });

    test('a finish during a backfill does not write the same session twice', () async {
      final Session a = _s('a', 10);
      final m = _make(<Session>[a]);
      await m.writer.settings.load();
      await Future.wait(<Future<Object?>>[m.writer.backfill(), m.writer.onSessionFinished(a)]);
      expect(_ids(m.source), <String>['a']);
    });

    test('does nothing when the switch is off', () async {
      final m = _make(<Session>[_s('a', 10)], on: false);
      await m.writer.settings.load();
      await m.writer.backfill();
      expect(m.source.written, isEmpty);
    });

    test('turning the switch on starts it after the permission is given', () async {
      final m = _make(<Session>[_s('a', 10), _s('b', 11)], on: false);
      await m.writer.settings.load();
      m.source.connectWriteResult = false;
      await m.writer.setOn(true);
      await Future<void>.delayed(Duration.zero);
      expect(m.source.written, isEmpty);
      m.source.connectWriteResult = true;
      await m.writer.setOn(true);
      await m.writer.backfill();
      expect(_ids(m.source), <String>['a', 'b']);
    });

    test('counts: written of the sessions that can be written', () async {
      final m = _make(<Session>[_s('a', 10), _s('b', 11), _s('text', 14, text: true)], written: <String>{'a'});
      await m.writer.settings.load();
      expect(m.writer.counts, (written: 1, total: 2));
      await m.writer.backfill();
      expect(m.writer.counts, (written: 2, total: 2));
    });

    test('the writer tells listeners when a write finishes', () async {
      final m = _make(<Session>[_s('a', 10)]);
      await m.writer.settings.load();
      int n = 0;
      m.writer.addListener(() => n++);
      expect(m.writer.isWritten('a'), isFalse);
      await m.writer.backfill();
      expect(n, greaterThan(0));
      expect(m.writer.isWritten('a'), isTrue);
    });
  });

  group('icon and count line', () {
    testWidgets('the row icon shows only for written ids', (WidgetTester t) async {
      final List<Session> ss = <Session>[_s('a', 10), _s('b', 11)];
      await t.pumpWidget(MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: HomeRecent(sessions: ss, entries: const <LogEntry>[], writtenIds: const <String>{'a'}))),
      ));
      expect(find.byKey(const ValueKey<String>('written-icon')), findsOneWidget);
      expect(find.byTooltip('Written to Health'), findsOneWidget);
    });

    testWidgets('the count line shows with the switch on, and the icon after a write without a restart', (WidgetTester t) async {
      final List<Session> ss = <Session>[_s('a', 10), _s('b', 11), _s('text', 14, text: true)];
      final m = _make(ss, written: <String>{'a'});
      await m.writer.settings.load();
      final TrackerSync sync = TrackerSync(
        source: m.source,
        client: FakeConvexClient(),
        settings: m.writer.settings,
        isConnected: () => true,
      );
      t.view.physicalSize = const Size(800, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: m.writer,
            builder: (BuildContext c, Widget? _) => SingleChildScrollView(
              child: Column(children: <Widget>[
                TrackerSwitches(sync: sync, writer: m.writer, store: 'Health Connect'),
                HomeRecent(sessions: ss, entries: const <LogEntry>[], writtenIds: m.writer.writtenIds),
              ]),
            ),
          ),
        ),
      ));
      expect(find.text('1 of 2 sessions written to Health Connect'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('written-icon')), findsOneWidget);
      await t.runAsync(() => m.writer.backfill());
      await t.pump();
      expect(find.text('2 of 2 sessions written to Health Connect'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('written-icon')), findsNWidgets(2));
    });

    testWidgets('no count line while the switch is off', (WidgetTester t) async {
      final m = _make(<Session>[_s('a', 10)], on: false);
      await m.writer.settings.load();
      final TrackerSync sync = TrackerSync(source: m.source, client: FakeConvexClient(), settings: m.writer.settings, isConnected: () => true);
      await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: TrackerSwitches(sync: sync, writer: m.writer, store: 'Apple Health')))));
      expect(find.byKey(const ValueKey<String>('tracker-written-count')), findsNothing);
    });
  });
}

/// A store whose write of one session fails the first time.
class FailOnce implements TrackerSource {
  FailOnce(this.inner, this.failId);

  final FakeTrackerSource inner;
  final String failId;
  bool _failed = false;

  @override
  Future<bool> writeWorkout(WorkoutWrite workout) async {
    if (workout.sessionId == failId && !_failed) {
      _failed = true;
      throw StateError('store');
    }
    return inner.writeWorkout(workout);
  }

  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError();
}
