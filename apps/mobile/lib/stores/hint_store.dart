import 'package:flutter/foundation.dart';

import '../data/hint_prefs.dart';
import 'tap_counter.dart';

/// One hint: a stable id and the words.
class Hint {
  const Hint(this.id, this.text);

  final String id;
  final String text;
}

const String holdToStep10 = 'hold_to_step_10';
const String holdToStep5Min = 'hold_to_step_5min';

/// The hints the app knows. A new hint is one entry here and one `offer` call.
const List<Hint> hintRegistry = <Hint>[
  Hint(holdToStep10, 'Tip: press and hold + or − to change by 10.'),
  Hint(holdToStep5Min, 'Tip: press and hold + or − to change by 5 minutes.'),
];

/// Most times one hint shows before it stays away.
const int hintMaxShows = 3;

/// Which hint shows now (at most one), and what the person did with each
/// hint. The state stays on the phone through [HintRepository].
class HintStore extends ChangeNotifier {
  HintStore(this._repo, {List<Hint> registry = hintRegistry, this.maxShows = hintMaxShows, DateTime Function()? now})
      : _taps = TapCounter(now: now),
        _registry = <String, Hint>{for (final Hint h in registry) h.id: h};

  final HintRepository _repo;
  final Map<String, Hint> _registry;
  final int maxShows;
  final TapCounter _taps;
  Map<String, HintState> _states = <String, HintState>{};
  Hint? _current;

  /// The hint on the screen, or null.
  Hint? get current => _current;

  HintState stateOf(String id) => _states[id] ?? const HintState();

  Future<void> load() async {
    try {
      _states = await _repo.load();
    } catch (_) {
      _states = <String, HintState>{};
    }
    notifyListeners();
  }

  /// Makes the hint the current one, unless another one shows, or this one
  /// is dismissed, learned or was shown [maxShows] times. Counts one show.
  void offer(String id) {
    final Hint? h = _registry[id];
    if (h == null || _current != null) {
      return;
    }
    final HintState s = stateOf(id);
    if (s.dismissed || s.learned || s.shown >= maxShows) {
      return;
    }
    _current = h;
    _set(id, s.copyWith(shown: s.shown + 1));
  }

  /// A tap on a stepper button [key]. Five quick ones in a row (see
  /// [TapCounter]) offer [hintId].
  void tapped(String key, String hintId) {
    if (_taps.tap(key)) {
      offer(hintId);
    }
  }

  /// Starts the tap count over (the person went to another exercise).
  void resetTaps() => _taps.reset();

  /// The person closed the current hint: it never shows again.
  void dismiss() {
    final Hint? h = _current;
    if (h == null) {
      return;
    }
    _current = null;
    _set(h.id, stateOf(h.id).copyWith(dismissed: true));
  }

  /// The person did what the hint teaches: it never shows again.
  void learned(String id) {
    if (!_registry.containsKey(id) || stateOf(id).learned) {
      return;
    }
    if (_current?.id == id) {
      _current = null;
    }
    _set(id, stateOf(id).copyWith(learned: true));
  }

  /// Takes the hint off the screen (the person left). Not a dismissal.
  void hide() {
    if (_current != null) {
      _current = null;
      notifyListeners();
    }
  }

  void _set(String id, HintState s) {
    _states = <String, HintState>{..._states, id: s};
    notifyListeners();
    _repo.save(_states).catchError((Object _) {}); // kept in memory if the save fails
  }
}
