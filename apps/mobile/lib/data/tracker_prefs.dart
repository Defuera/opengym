import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What was last written to the store for one session: the record version
/// and the start and end it carried (ADR-053). A rewrite after a time change
/// uses [version] + 1, so Health Connect replaces the old record.
class WrittenWorkout {
  const WrittenWorkout({required this.version, required this.startMs, required this.endMs});

  final int version;
  final int startMs;
  final int endMs;

  String get encoded => '$version|$startMs|$endMs';

  static WrittenWorkout? decode(String s) {
    final List<String> p = s.split('|');
    if (p.length != 3) {
      return null;
    }
    final int? v = int.tryParse(p[0]);
    final int? a = int.tryParse(p[1]);
    final int? b = int.tryParse(p[2]);
    return v == null || a == null || b == null ? null : WrittenWorkout(version: v, startMs: a, endMs: b);
  }
}

/// What the person chose about the health store, and what was done, kept on
/// the phone. Both switches start off.
class TrackerPrefsState {
  const TrackerPrefsState({
    this.readOn = false,
    this.writeOn = false,
    this.lastSyncAt,
    this.lastDays = 0,
    this.lastWorkouts = 0,
    this.writtenIds = const <String>{},
    this.writtenWorkouts = const <String, WrittenWorkout>{},
  });

  /// Read the health store and send it to the coach.
  final bool readOn;

  /// Write each finished session to the health store.
  final bool writeOn;

  /// When the last send went through, and what it held.
  final DateTime? lastSyncAt;
  final int lastDays;
  final int lastWorkouts;

  /// Ids of the sessions already written to the store (write once per session).
  final Set<String> writtenIds;

  /// Version and times of the last write, by session id (ADR-053). A written id
  /// with no entry here was written before versions existed: version 1, times unknown.
  final Map<String, WrittenWorkout> writtenWorkouts;

  TrackerPrefsState copyWith({
    bool? readOn,
    bool? writeOn,
    DateTime? lastSyncAt,
    int? lastDays,
    int? lastWorkouts,
    Set<String>? writtenIds,
    Map<String, WrittenWorkout>? writtenWorkouts,
  }) =>
      TrackerPrefsState(
        readOn: readOn ?? this.readOn,
        writeOn: writeOn ?? this.writeOn,
        lastSyncAt: lastSyncAt ?? this.lastSyncAt,
        lastDays: lastDays ?? this.lastDays,
        lastWorkouts: lastWorkouts ?? this.lastWorkouts,
        writtenIds: writtenIds ?? this.writtenIds,
        writtenWorkouts: writtenWorkouts ?? this.writtenWorkouts,
      );
}

abstract class TrackerPrefs {
  Future<TrackerPrefsState> load();
  Future<void> save(TrackerPrefsState state);
}

class SharedPrefsTrackerPrefs implements TrackerPrefs {
  static const String _read = 'opengym-tracker-read';
  static const String _write = 'opengym-tracker-write';
  static const String _at = 'opengym-tracker-last-sync';
  static const String _days = 'opengym-tracker-last-days';
  static const String _workouts = 'opengym-tracker-last-workouts';
  static const String _written = 'opengym-tracker-written';
  static const String _versions = 'opengym-tracker-versions';

  /// The most ids kept. Past this the oldest are forgotten, and a forgotten
  /// session would be written again by the backfill.
  static const int writtenMax = 5000;

  @override
  Future<TrackerPrefsState> load() async {
    final SharedPreferences p = await SharedPreferences.getInstance();
    final int? at = p.getInt(_at);
    return TrackerPrefsState(
      readOn: p.getBool(_read) ?? false,
      writeOn: p.getBool(_write) ?? false,
      lastSyncAt: at == null ? null : DateTime.fromMillisecondsSinceEpoch(at),
      lastDays: p.getInt(_days) ?? 0,
      lastWorkouts: p.getInt(_workouts) ?? 0,
      writtenIds: (p.getStringList(_written) ?? const <String>[]).toSet(),
      writtenWorkouts: <String, WrittenWorkout>{
        for (final String line in p.getStringList(_versions) ?? const <String>[])
          if (line.indexOf('|') > 0)
            if (WrittenWorkout.decode(line.substring(line.indexOf('|') + 1)) case final WrittenWorkout w) line.substring(0, line.indexOf('|')): w,
      },
    );
  }

  @override
  Future<void> save(TrackerPrefsState s) async {
    final SharedPreferences p = await SharedPreferences.getInstance();
    await p.setBool(_read, s.readOn);
    await p.setBool(_write, s.writeOn);
    final DateTime? at = s.lastSyncAt;
    if (at != null) {
      await p.setInt(_at, at.millisecondsSinceEpoch);
    }
    await p.setInt(_days, s.lastDays);
    await p.setInt(_workouts, s.lastWorkouts);
    final List<String> ids = s.writtenIds.toList();
    await p.setStringList(_written, ids.length > writtenMax ? ids.sublist(ids.length - writtenMax) : ids);
    final List<String> versions = <String>[for (final MapEntry<String, WrittenWorkout> e in s.writtenWorkouts.entries) '${e.key}|${e.value.encoded}'];
    await p.setStringList(_versions, versions.length > writtenMax ? versions.sublist(versions.length - writtenMax) : versions);
  }
}

class InMemoryTrackerPrefs implements TrackerPrefs {
  InMemoryTrackerPrefs([this.state = const TrackerPrefsState()]);

  TrackerPrefsState state;
  int saves = 0;

  @override
  Future<TrackerPrefsState> load() async => state;

  @override
  Future<void> save(TrackerPrefsState s) async {
    saves++;
    state = s;
  }
}

/// The one copy of the tracker choices in memory. The sync and the writer both
/// change it, so neither overwrites the other's fields.
class TrackerSettings extends ChangeNotifier {
  TrackerSettings(this._prefs);

  final TrackerPrefs _prefs;
  TrackerPrefsState state = const TrackerPrefsState();

  Future<void> load() async {
    try {
      state = await _prefs.load();
    } catch (_) {
      state = const TrackerPrefsState();
    }
    notifyListeners();
  }

  /// Applies [change] to the state, tells listeners, then saves. A failed save
  /// keeps the choice in memory; the next change saves it.
  Future<void> update(TrackerPrefsState Function(TrackerPrefsState s) change) async {
    state = change(state);
    notifyListeners();
    try {
      await _prefs.save(state);
    } catch (_) {
      // Kept in memory only.
    }
  }
}
