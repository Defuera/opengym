import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/convex_client.dart';
import '../models.dart';

/// The person's own exercises (ADR-048): the list for "My exercises", one
/// exercise for the exercise sheet, and every change the person makes there.
/// Nothing here is in the tap path: [ensure] is fire and forget.
class ExerciseStore extends ChangeNotifier {
  ExerciseStore({
    required ConvexClient client,
    required bool Function() isConnected,
    Future<bool> Function()? waitConnected,
  })  : _client = client,
        _isConnected = isConnected,
        _waitConnected = waitConnected;

  final ConvexClient _client;
  final bool Function() _isConnected;
  final Future<bool> Function()? _waitConnected;

  List<MyExercise> items = <MyExercise>[];
  bool loading = true;

  /// A short text when the list could not be read; null otherwise.
  String? error;

  StreamSubscription<List<MyExercise>>? _sub;
  int _users = 0;

  /// Names typed in a session whose exercise the server did not confirm yet (by key).
  final Map<String, String> _pending = <String, String>{};
  final Set<String> _inFlight = <String>{};

  /// A screen starts following the list. Pair each call with [stop].
  void start() {
    _users++;
    if (_sub != null) {
      return;
    }
    _sub = _client.watchMyExercises().listen(
      (List<MyExercise> list) {
        items = list;
        loading = false;
        error = null;
        notifyListeners();
      },
      onError: (Object e) {
        loading = false;
        error = e is ConvexCallException ? e.message : 'Could not read your exercises.';
        notifyListeners();
      },
    );
  }

  void stop() {
    if (_users > 0 && --_users == 0) {
      _sub?.cancel();
      _sub = null;
      loading = true;
    }
  }

  /// One exercise by id or by a logged name, live. Null: the server has none yet.
  Stream<MyExercise?> watchOne({String? id, String? name}) =>
      _client.watchMyExercise(userExerciseId: id, name: name);

  /// Tells the server about a new exercise name. Never waits and never throws.
  /// Offline or failed: the name is kept and sent by [retryPending].
  void ensure(String name) {
    final String n = name.trim();
    final String key = n.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    if (key.isEmpty || n.length > 80 || _inFlight.contains(key)) {
      return;
    }
    _pending[key] = n;
    if (_isConnected()) {
      _send(key);
    }
  }

  void _send(String key) {
    final String? n = _pending[key];
    if (n == null || !_inFlight.add(key)) {
      return;
    }
    unawaited(_client.ensureExercise(n).then((_) {
      _pending.remove(key);
    }).catchError((Object _) {
      // Stays pending for the next retry.
    }).whenComplete(() => _inFlight.remove(key)));
  }

  /// Sends the names that did not go out. Called when the link comes back.
  void retryPending() {
    for (final String k in _pending.keys.toList()) {
      _send(k);
    }
  }

  int get pendingCount => _pending.length;

  Future<void> confirm(MyExercise e) => _client.confirmExercise(e.userExerciseId);
  Future<void> rename(MyExercise e, String name) => _client.renameExercise(e.userExerciseId, name);
  Future<void> setNote(MyExercise e, String note) => _client.setExerciseNote(e.userExerciseId, note);
  Future<void> merge(MyExercise from, MyExercise into) => _client.mergeExercise(from.userExerciseId, into.userExerciseId);
  Future<void> unmerge(ExerciseRef r) => _client.unmergeExercise(r.userExerciseId);
  Future<void> archive(MyExercise e, {bool archived = true}) =>
      _client.archiveExercise(e.userExerciseId, archived: archived);

  Future<void> correctWith(MyExercise e, ExerciseCandidate c) =>
      _client.correctExercise(e.userExerciseId, pickId: c.exerciseId);

  Future<void> correctMake(MyExercise e, ExerciseMake make) => _client.correctExercise(e.userExerciseId, make: make);

  /// Asks the coach. Waits for the link first, as the Start flow does; throws
  /// [ConvexCallException] when the link does not come or the coach fails.
  Future<ExerciseProposal> define(MyExercise e, String words, {List<String> fileIds = const <String>[]}) async {
    if (!_isConnected()) {
      final Future<bool> Function()? w = _waitConnected;
      final bool up = w != null && await w();
      if (!up) {
        throw const ConvexCallException.unreachable();
      }
    }
    return _client.defineExercise(userExerciseId: e.userExerciseId, words: words, fileIds: fileIds);
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
