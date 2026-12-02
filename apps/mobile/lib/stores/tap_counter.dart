/// Counts taps on one stepper button. [tap] returns true when the [needed]th
/// tap in a row on the same [key] came within [window]. Then it starts over.
/// A tap on another key starts a new count.
class TapCounter {
  TapCounter({DateTime Function()? now, this.needed = 5, this.window = const Duration(seconds: 6)})
      : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  final int needed;
  final Duration window;
  String? _key;
  final List<DateTime> _times = <DateTime>[];

  bool tap(String key) {
    final DateTime t = _now();
    if (key != _key) {
      _key = key;
      _times.clear();
    }
    _times.add(t);
    _times.removeWhere((DateTime x) => t.difference(x) > window);
    if (_times.length >= needed) {
      _times.clear();
      return true;
    }
    return false;
  }

  void reset() {
    _key = null;
    _times.clear();
  }
}
