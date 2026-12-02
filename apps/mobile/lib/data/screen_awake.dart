/// Keeps the phone screen on. The real one is the wakelock_plus package (see
/// wakelock_screen_awake.dart); it needs no permission on iOS or Android.
abstract class ScreenAwake {
  const ScreenAwake();

  /// Keeps the screen on until [disable]. Never throws.
  Future<void> enable();

  /// Lets the screen sleep again. Never throws.
  Future<void> disable();
}

/// Does nothing. The default, so tests and plain stores never touch a plugin.
class NoScreenAwake extends ScreenAwake {
  const NoScreenAwake();

  @override
  Future<void> enable() async {}

  @override
  Future<void> disable() async {}
}

/// Shares one [ScreenAwake] between several users. Each user takes a
/// [lease]; the screen stays on while any lease is on. A lease that turns
/// off cannot turn off the hold of another one.
class ScreenAwakeHub {
  ScreenAwakeHub(this._inner);

  final ScreenAwake _inner;
  final Set<Object> _holders = <Object>{};

  ScreenAwake lease() => _Lease(this);

  Future<void> _set(Object holder, bool on) async {
    final bool was = _holders.isNotEmpty;
    if (on) {
      _holders.add(holder);
    } else {
      _holders.remove(holder);
    }
    final bool now = _holders.isNotEmpty;
    if (now == was) {
      return;
    }
    await (now ? _inner.enable() : _inner.disable());
  }
}

class _Lease extends ScreenAwake {
  _Lease(this._hub);

  final ScreenAwakeHub _hub;

  @override
  Future<void> enable() => _hub._set(this, true);

  @override
  Future<void> disable() => _hub._set(this, false);
}
