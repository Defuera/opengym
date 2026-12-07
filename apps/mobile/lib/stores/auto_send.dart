import 'dart:async';

import 'package:flutter/widgets.dart';

/// How long the person has to press Edit after a voice transcript lands in the
/// field, before the message sends by itself (ADR-050).
const Duration autoSendDelay = Duration(seconds: 2);

/// The countdown after a voice transcript (ADR-050). [start] begins it; when
/// it ends, [onFire] runs: the same send path the Send button uses. [progress]
/// runs 0..1 while it counts and is null otherwise.
///
/// It stops without sending ([cancel]) when any of [cancelOn] notifies (the
/// text field, its focus node), when the app leaves the foreground, and when
/// the owner calls [cancel] (Edit, Send, a new recording, an attachment
/// change) or [dispose]. A stopped countdown never starts again by itself.
class AutoSend extends ChangeNotifier with WidgetsBindingObserver {
  AutoSend({required VoidCallback onFire, this.cancelOn = const <Listenable>[], this.delay = autoSendDelay}) : _onFire = onFire;

  final VoidCallback _onFire;
  final List<Listenable> cancelOn;
  final Duration delay;

  static const Duration _tick = Duration(milliseconds: 50);

  /// 0..1 while the countdown runs, else null.
  double? progress;

  Timer? _timer;
  int _ticks = 0;

  bool get active => _timer != null;

  void start() {
    cancel();
    _ticks = 0;
    progress = 0;
    WidgetsBinding.instance.addObserver(this);
    for (final Listenable l in cancelOn) {
      l.addListener(cancel);
    }
    _timer = Timer.periodic(_tick, (Timer t) {
      _ticks++;
      if (_ticks * _tick.inMilliseconds >= delay.inMilliseconds) {
        _stop();
        notifyListeners();
        _onFire();
      } else {
        progress = _ticks * _tick.inMilliseconds / delay.inMilliseconds;
        notifyListeners();
      }
    });
    notifyListeners();
  }

  /// Stops the countdown. Nothing is sent. Safe to call when it is not running.
  void cancel() {
    if (_timer == null) {
      return;
    }
    _stop();
    notifyListeners();
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
    progress = null;
    WidgetsBinding.instance.removeObserver(this);
    for (final Listenable l in cancelOn) {
      l.removeListener(cancel);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      cancel(); // a phone in a pocket must not send on resume
    }
  }

  @override
  void dispose() {
    if (_timer != null) {
      _stop();
    }
    super.dispose();
  }
}
