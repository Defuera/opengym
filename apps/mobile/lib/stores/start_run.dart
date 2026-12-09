import 'dart:async';

import '../data/convex_client.dart';
import '../models.dart';
import '../planner.dart';

/// One start request (or, with feedback, a rebuild of an earlier one): sends
/// `commands/start:request` with a client-made request id, then watches
/// `queries/start:request`.
///
/// [result] completes with the proposal when the request is ready, and with
/// null on a `failed` request or when [budget] runs out. It never throws.
/// [cancel] stops watching; [result] then stays unfinished.
///
/// The websocket can be dead without the phone knowing for up to a minute. So
/// nothing here waits for it. The run reads the request over HTTPS every
/// [pollEvery], from the first moment (a read that finds nothing, or fails,
/// is not an answer). The request goes out over the websocket first. When
/// that send is not done after [wsSendWait], or threw, the same request goes
/// over HTTPS, again on every tick, until one send worked or a read saw the
/// request on the server. The command is idempotent on the request id.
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
    List<String>? fileIds,
    required Duration budget,
    this.pollEvery = const Duration(seconds: 3),
    this.wsSendWait = const Duration(seconds: 4),
  }) : requestId = newId() {
    _timer = Timer(budget, _giveUp);
    _start(client, name, text, feedback, previousRequestId, previousPlan, fileIds);
  }

  final String requestId;

  /// How often the request is read, besides the live subscription.
  final Duration pollEvery;

  /// How long the websocket send may take before the HTTPS send starts.
  final Duration wsSendWait;
  Timer? _wsWait;
  bool _sent = false;
  bool _wsSlow = false;
  bool _httpSending = false;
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

  void _start(
    ConvexClient client,
    String? name,
    String? text,
    String? feedback,
    String? previousRequestId,
    List<Map<String, dynamic>>? previousPlan,
    List<String>? fileIds,
  ) {
    // Listen first, so an answer cannot be missed.
    _sub = client.watchStartRequest(requestId).listen(
          _onRequest,
          // A broken live link is not an answer: the HTTPS poll decides.
          onError: (Object _) {},
        );
    Future<void> Function() send(
      Future<void> Function({
        required String requestId,
        String? name,
        String? text,
        String? feedback,
        String? previousRequestId,
        List<Map<String, dynamic>>? previousPlan,
        List<String>? fileIds,
      }) call,
    ) =>
        () => call(
              requestId: requestId,
              name: name,
              text: text,
              feedback: feedback,
              previousRequestId: previousRequestId,
              previousPlan: previousPlan,
              fileIds: fileIds,
            );
    _sendHttp = send(client.requestStartOverHttp);
    _poller = Timer.periodic(pollEvery, (_) => _tick(client));
    _wsWait = Timer(wsSendWait, () => _wsSlow = true);
    send(client.requestStart)().then((_) {
      _sent = true;
      _wsWait?.cancel();
    }, onError: (Object _) {
      _wsSlow = true;
      _wsWait?.cancel();
    });
    _tick(client);
  }

  late final Future<void> Function() _sendHttp;

  /// One poll tick: the HTTPS send when it is due, and one read.
  void _tick(ConvexClient client) {
    if (_cancelled) {
      return;
    }
    if (!_sent && _wsSlow && !_httpSending) {
      _httpSending = true;
      _sendHttp().then<void>((_) {
        _sent = true;
      }, onError: (Object _) {}).whenComplete(() => _httpSending = false);
    }
    _poll(client);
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
      final StartRequest? r = await client.readStartRequest(requestId);
      if (r != null) {
        _sent = true; // The server has the request.
      }
      _onRequest(r);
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
    _wsWait?.cancel();
    _sub?.cancel();
  }

  void cancel() {
    _cancelled = true;
    _release();
  }
}
