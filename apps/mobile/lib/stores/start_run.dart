import 'dart:async';

import '../data/convex_client.dart';
import '../models.dart';
import '../planner.dart';

/// One start request (or, with feedback, a rebuild of an earlier one) (a chosen activity name and an optional note, or a typed text): sends `commands/start:request` with a
/// client-made request id, then watches `queries/start:request`.
///
/// [result] completes with the proposal when the request is ready, and with
/// null on a failed request, a send error, or [budget] running out. It never
/// throws. [cancel] stops watching; [result] then stays unfinished.
///
/// The live subscription alone is not enough: a phone can be paused and then
/// never gets the update. So after the request is sent the run also reads the
/// request every [pollEvery] ([StartRequest] `ready` or `failed` from a read
/// ends the run like the subscription does). A read that throws is ignored.
///
/// After [budget] ran out the run keeps watching ([gaveUp] is true): an answer
/// that comes later completes [late], so the session screen can offer it.
class StartRun {
  StartRun({
    required ConvexClient client,
    String? name,
    String? text,
    String? feedback,
    String? previousRequestId,
    List<Map<String, dynamic>>? previousPlan,
    required Duration budget,
    this.pollEvery = const Duration(seconds: 5),
  }) : requestId = newId() {
    _timer = Timer(budget, _giveUp);
    _start(client, name, text, feedback, previousRequestId, previousPlan);
  }

  final String requestId;

  /// How often the request is read, besides the live subscription.
  final Duration pollEvery;
  Timer? _poller;
  bool _polling = false;
  final Completer<StartProposal?> _done = Completer<StartProposal?>();
  StreamSubscription<StartRequest?>? _sub;
  Timer? _timer;
  final Completer<StartProposal> _late = Completer<StartProposal>();
  bool _cancelled = false;
  bool _gaveUp = false;

  Future<StartProposal?> get result => _done.future;

  /// [budget] ran out before an answer came.
  bool get gaveUp => _gaveUp;

  /// The proposal of an answer that came after [budget] ran out. It stays
  /// unfinished when no such answer comes.
  Future<StartProposal> get late => _late.future;

  Future<void> _start(
    ConvexClient client,
    String? name,
    String? text,
    String? feedback,
    String? previousRequestId,
    List<Map<String, dynamic>>? previousPlan,
  ) async {
    try {
      // Listen first, so an answer cannot be missed.
      _sub = client.watchStartRequest(requestId).listen(
        _onRequest,
        onError: (Object e) => _finish(null),
      );
      await client.requestStart(
        requestId: requestId,
        name: name,
        text: text,
        feedback: feedback,
        previousRequestId: previousRequestId,
        previousPlan: previousPlan,
      );
      if (!_cancelled && (!_done.isCompleted || _gaveUp)) {
        _poller = Timer.periodic(pollEvery, (_) => _poll(client));
      }
    } catch (_) {
      _finish(null);
    }
  }

  /// An answer from the subscription or from a poll.
  void _onRequest(StartRequest? r) {
    if (_cancelled || r == null || r.pending) {
      return;
    }
    final StartProposal? p = r.status == 'ready' ? r.proposal : null;
    if (_gaveUp) {
      _sub?.cancel();
      _poller?.cancel();
      if (p != null && !_late.isCompleted) {
        _late.complete(p);
      }
      return;
    }
    _finish(p);
  }

  Future<void> _poll(ConvexClient client) async {
    if (_polling || _cancelled) {
      return;
    }
    _polling = true;
    try {
      _onRequest(await client.readStartRequest(requestId));
    } catch (_) {
      // Ignored: the next tick tries again.
    } finally {
      _polling = false;
    }
  }

  void _finish(StartProposal? p) {
    if (_cancelled || _done.isCompleted) {
      return;
    }
    _release();
    _done.complete(p);
  }

  /// The budget ran out: [result] is null, and the run keeps watching for [late].
  void _giveUp() {
    if (_cancelled || _done.isCompleted) {
      return;
    }
    _gaveUp = true;
    _done.complete(null);
  }

  void _release() {
    _timer?.cancel();
    _poller?.cancel();
    _sub?.cancel();
  }

  void cancel() {
    _cancelled = true;
    _release();
  }
}
