import '../models.dart';

/// Exercise segments for the Android write (ADR-036 addendum, 2026-12-02).
/// Pure Dart: the mapping, the segment times and the notes text.

/// The segment types Gym Days writes. Each name is the Health Connect
/// constant `EXERCISE_SEGMENT_TYPE_<NAME>` in upper case; the Kotlin side
/// reads the name. All are allowed inside a strength training session.
enum SegmentType {
  benchPress,
  squat,
  deadlift,
  latPullDown,
  legPress,
  legCurl,
  legExtension,
  lunge,
  pullUp,
  plank,
  hipThrust,
  shoulderPress,
  barbellShoulderPress,
  armCurl,
  dumbbellRow,
  lateralRaise,
  frontRaise,
  crunch,
  sitUp,
  backExtension,
  legRaise,
  kettlebellSwing,
  burpee,
  weightlifting,
  otherWorkout,
}

/// One written set (or one time entry).
class WorkoutSegment {
  const WorkoutSegment({
    required this.name,
    required this.type,
    required this.start,
    required this.end,
    this.reps = 0,
    this.kg,
    this.setIndex,
  });

  /// The exercise name. Health Connect has no field for it; it goes to the notes.
  final String name;
  final SegmentType type;
  final DateTime start;
  final DateTime end;
  final int reps;
  final double? kg;

  /// Zero-based place of the set among the done sets of its exercise
  /// (inferred: the library does not say if it counts from 0 or 1).
  final int? setIndex;
}

/// Keyword rules, first match wins, so the specific ones come first. A name is
/// lower-cased and cut into words. A keyword matches the start of a word; a
/// keyword with a trailing space must match a whole word.
const List<(List<String>, SegmentType)> _rules = <(List<String>, SegmentType)>[
  (<String>['leg press'], SegmentType.legPress),
  (<String>['leg curl', 'hamstring curl'], SegmentType.legCurl),
  (<String>['leg extension'], SegmentType.legExtension),
  (<String>['leg raise', 'knee raise'], SegmentType.legRaise),
  (<String>['hip thrust', 'glute bridge'], SegmentType.hipThrust),
  (<String>['lateral raise', 'side raise'], SegmentType.lateralRaise),
  (<String>['front raise'], SegmentType.frontRaise),
  (<String>['barbell overhead', 'barbell shoulder', 'military press'], SegmentType.barbellShoulderPress),
  (<String>['shoulder press', 'overhead press', 'ohp ', 'arnold'], SegmentType.shoulderPress),
  (<String>['bench', 'chest press', 'incline press'], SegmentType.benchPress),
  (<String>['deadlift', 'rdl '], SegmentType.deadlift),
  (<String>['squat'], SegmentType.squat),
  (<String>['lunge', 'split squat'], SegmentType.lunge),
  (<String>['pull up', 'pullup', 'chin up', 'chinup'], SegmentType.pullUp),
  (<String>['lat pull', 'pulldown', 'pull down'], SegmentType.latPullDown),
  (<String>['plank'], SegmentType.plank),
  (<String>['curl'], SegmentType.armCurl),
  (<String>['row ', 'rows '], SegmentType.dumbbellRow),
  (<String>['back extension', 'hyperextension'], SegmentType.backExtension),
  (<String>['sit up', 'situp'], SegmentType.sitUp),
  (<String>['crunch'], SegmentType.crunch),
  (<String>['kettlebell swing'], SegmentType.kettlebellSwing),
  (<String>['burpee'], SegmentType.burpee),
  (<String>['clean', 'snatch'], SegmentType.weightlifting),
];

/// The segment type for an exercise name. A name that matches no rule is
/// [SegmentType.weightlifting] for a set exercise and
/// [SegmentType.otherWorkout] for a time exercise (both are allowed inside a
/// strength training session: ExerciseSegment.kt, `EXERCISE_SEGMENTS` and
/// `UNIVERSAL_SEGMENTS`).
SegmentType segmentTypeFor(String name, {bool isTime = false}) {
  final String padded = ' ${name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim()} ';
  for (final (List<String> words, SegmentType type) in _rules) {
    for (final String w in words) {
      // `padded` ends with a space, so a keyword with a trailing space closes the word.
      if (padded.contains(' $w')) {
        return type;
      }
    }
  }
  return isTime ? SegmentType.otherWorkout : SegmentType.weightlifting;
}

/// How long one set is drawn when the app knows when it was finished.
const Duration setWindow = Duration(seconds: 45);

/// The done entries of a session, in order, as segments. Only done entries
/// are written, never planned ones. Segments lie inside [start]..[end] and do
/// not overlap (the rules in ExerciseSessionRecord.kt, `init`).
///
/// APPROXIMATION: the app records one time per set, when it was marked done
/// (`SetEntry.at`), not when it began. When every done entry has that time,
/// a segment ends at it and begins [setWindow] before it, but not before the
/// previous segment ends. An entry that would get no time is left out of the
/// segments (it stays in the notes). When any done entry has no time (old
/// data), all done entries are spread evenly, in order, over [start]..[end].
List<WorkoutSegment> segmentsFor(Session s, DateTime start, DateTime end) {
  final List<({Exercise ex, SetEntry set, int index})> items = <({Exercise ex, SetEntry set, int index})>[];
  for (final Exercise e in s.exercises) {
    int i = 0;
    for (final SetEntry x in e.sets) {
      if (x.done) {
        items.add((ex: e, set: x, index: i++));
      }
    }
  }
  if (items.isEmpty) {
    return const <WorkoutSegment>[];
  }
  WorkoutSegment make(({Exercise ex, SetEntry set, int index}) it, DateTime a, DateTime b) {
    final bool time = it.set.isTime;
    return WorkoutSegment(
      name: it.ex.name,
      type: segmentTypeFor(it.ex.name, isTime: time),
      start: a,
      end: b,
      reps: time ? 0 : it.set.reps,
      kg: time || it.set.kg <= 0 ? null : it.set.kg,
      setIndex: it.index,
    );
  }

  final int startMs = start.millisecondsSinceEpoch;
  final int endMs = end.millisecondsSinceEpoch;
  final bool allTimed = items.every((it) => it.set.at != null);
  final List<WorkoutSegment> out = <WorkoutSegment>[];
  if (allTimed) {
    final List<({Exercise ex, SetEntry set, int index})> sorted = <({Exercise ex, SetEntry set, int index})>[...items]
      ..sort((a, b) => a.set.at!.compareTo(b.set.at!));
    int prevEnd = startMs;
    for (final it in sorted) {
      final int b = it.set.at!.clamp(startMs, endMs);
      final int a = (b - setWindow.inMilliseconds).clamp(prevEnd, b);
      if (a >= b) {
        continue;
      }
      out.add(make(it, DateTime.fromMillisecondsSinceEpoch(a), DateTime.fromMillisecondsSinceEpoch(b)));
      prevEnd = b;
    }
    return out;
  }
  final int n = items.length;
  final int total = endMs - startMs;
  for (int i = 0; i < n; i++) {
    final int a = startMs + total * i ~/ n;
    final int b = startMs + total * (i + 1) ~/ n;
    if (a < b) {
      out.add(make(items[i], DateTime.fromMillisecondsSinceEpoch(a), DateTime.fromMillisecondsSinceEpoch(b)));
    }
  }
  return out;
}

/// The longest notes text written.
const int notesLongest = 400;

/// The plain log of the done entries, one line per exercise: the name, then
/// the sets, such as "Bench press: 8 × 60 kg, 8 × 62.5 kg". A set without
/// weight is "12 reps". A time entry is "20 min, 2.5 km". Cut at
/// [notesLongest] characters. Empty when nothing is done.
String notesFor(Session s) {
  final List<String> lines = <String>[];
  for (final Exercise e in s.exercises) {
    final List<String> parts = <String>[
      for (final SetEntry x in e.sets)
        if (x.done) _setText(x),
    ];
    if (parts.isNotEmpty) {
      lines.add('${e.name}: ${parts.join(', ')}');
    }
  }
  final String text = lines.join('\n');
  return text.length <= notesLongest ? text : '${text.substring(0, notesLongest - 1).trimRight()}…';
}

String _num(double v) => v == v.roundToDouble() ? v.round().toString() : v.toString();

String _setText(SetEntry x) {
  final double? min = x.minutes;
  if (min != null) {
    final double? km = x.distanceKm;
    return km != null && km > 0 ? '${_num(min)} min, ${_num(km)} km' : '${_num(min)} min';
  }
  return x.kg > 0 ? '${x.reps} × ${_num(x.kg)} kg' : '${x.reps} reps';
}
