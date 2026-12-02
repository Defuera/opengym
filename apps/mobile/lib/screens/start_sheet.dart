import 'dart:async';

import 'package:flutter/material.dart';

import '../activity_log.dart';
import '../app/deps.dart';
import '../data/screen_awake.dart';
import '../models.dart';
import '../stores/start_draft.dart';
import '../stores/start_run.dart';
import '../theme.dart';
import '../widgets/new_kind_row.dart';
import '../widgets/coach_loader.dart';
import '../widgets/proposal_row.dart';
import '../widgets/sheet_link.dart';
import '../widgets/start_details.dart';
import '../widgets/start_other.dart';
import 'start_flow.dart';

/// The Start tab: step 1 lists the activity types of the log, step 2 takes an
/// optional note and starts. The user chooses the activity; the coach decides
/// the content (ADR-016).
class StartSheet extends StatefulWidget {
  const StartSheet({
    super.key,
    required this.deps,
    required this.nav,
    required this.draft,
    required this.onPreparing,
  });

  /// Kept by the sheet, so typed text and the open step survive a switch to the Log tab.
  final StartDraft draft;

  /// Tells the sheet a request is running (the tab switch is hidden then).
  final ValueChanged<bool> onPreparing;

  final AppDeps deps;

  /// The navigator under the sheet: the sheet closes, then the session opens.
  final NavigatorState nav;

  @override
  State<StartSheet> createState() => _StartSheetState();
}

class _StartSheetState extends State<StartSheet> {
  StartDraft get _draft => widget.draft;
  StartRun? _run;

  /// The loader shows while the link is waited for (no request sent yet).
  bool _waiting = false;
  String _typed = '';
  String? _name;
  String? _text;

  /// Why no session was made (the coach did not answer, or offline); null while none failed.
  String? _failed;
  bool _more = false;

  /// The screen stays on while the loader shows: a phone that sleeps pauses
  /// the app and the answer does not arrive (measured 2026-12-02).
  bool _awakeOn = false;

  void _syncAwake() {
    final bool want = _run != null || _waiting;
    if (want == _awakeOn) {
      return;
    }
    _awakeOn = want;
    final ScreenAwake a = widget.deps.awake;
    unawaited((want ? a.enable() : a.disable()).catchError((Object _) {}));
  }

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _syncAwake();
  }

  @override
  void dispose() {
    _run?.cancel();
    _waiting = false;
    _run = null;
    _syncAwake();
    super.dispose();
  }

  /// An empty session. [name] is used as it is (the draft limits it to 40).
  /// The person adds the exercises by hand; it is not a generated plan.
  void _empty([String name = gymType, String? note]) {
    _waiting = false;
    _run?.cancel();
    _run = null;
    _syncAwake();
    widget.nav.pop();
    openEmpty(widget.nav, widget.deps, activity: name, note: note);
  }

  Future<void> _start() async {
    final String t = _draft.type;
    final String note = _draft.note.text.trim();
    if (t.isNotEmpty) {
      await _request(name: t, text: note.isEmpty ? null : note, fallback: t);
    }
  }

  /// "Other": the free text alone; the coach names the activity.
  Future<void> _startOther() async {
    final String text = _draft.otherText.text.trim();
    if (text.isNotEmpty) {
      await _request(text: text, fallback: activityNameFromText(text));
    }
  }

  /// Sends one start request and opens the proposal. When the coach does not
  /// answer, or the phone is offline, no session is made by code (ADR-046): the
  /// sheet says so and offers "Try again" and "Start an empty session".
  Future<void> _request({String? name, String? text, required String fallback}) async {
    if (_run != null || _waiting) {
      return;
    }
    _name = name;
    _text = text;
    _typed = fallback;
    // A request is not a fact and never waits in the outbox. "Not connected
    // right now" is often only the link opening or coming back, so the loader
    // shows at once and the link is waited for (ADR-046, addendum 2026-12-01).
    // Only a link that is still down after the wait is offline.
    final StartRun? run = widget.deps.connection.connected ? widget.deps.plans.requestStart(name: name, text: text) : null;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _run = run;
      _waiting = run == null;
      _failed = null;
    });
    widget.onPreparing(true);
    if (run == null) {
      final bool up = await widget.deps.connection.waitConnected();
      if (!mounted || !_waiting) {
        return; // "Start empty now" was pressed during the wait
      }
      if (!up) {
        widget.onPreparing(false);
        setState(() {
          _waiting = false;
          _failed = 'You are offline. No session was made.';
        });
        return;
      }
      _waiting = false;
      return _send(widget.deps.plans.requestStart(name: name, text: text), text);
    }
    return _send(run, text);
  }

  Future<void> _send(StartRun run, String? text) async {
    setState(() => _run = run);
    final StartProposal? p = await run.result;
    if (!mounted) {
      return;
    }
    if (p == null) {
      run.cancel();
      widget.onPreparing(false);
      setState(() {
        _run = null;
        _failed = 'The coach did not answer. No session was made.';
      });
      return;
    }
    widget.nav.pop();
    openProposal(widget.nav, widget.deps, p, requestId: run.requestId, note: text);
  }

  @override
  Widget build(BuildContext context) {
    if (_run != null || _waiting) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          CoachLoader(
            title: 'Preparing "$_typed"',
            actionLabel: 'Start empty now',
            onAction: () => _empty(_typed, _text),
          ),
          const SizedBox(height: 8),
        ],
      );
    }
    final String? failed = _failed;
    if (failed != null) {
      return CoachFailedCard(
        message: failed,
        onRetry: () => _request(name: _name, text: _text, fallback: _typed),
        onEmpty: () => _empty(_typed, _text),
      );
    }
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[widget.deps.store, _draft]),
      builder: (BuildContext context, Widget? child) {
        switch (_draft.step) {
          case StartStep.details:
            return StartDetails(
              title: _draft.type,
              note: _draft.note,
              onBack: _draft.back,
              onStart: _start,
            );
          case StartStep.other:
            return StartOther(
              text: _draft.otherText,
              onBack: _draft.back,
              onStart: _startOther,
            );
          case StartStep.types:
            return _types();
        }
      },
    );
  }

  Widget _types() {
    // A log type that is itself named "Other" is left out: "Other" here is the free text.
    final List<StartType> all = startTypes(widget.deps.store.sessions)
        .where((StartType x) => activityKey(x.name) != 'other')
        .toList();
    final (List<StartType> shown, List<StartType> rest) =
        splitCurrent<StartType>(all, (StartType x) => usedRecently(x.lastWhen));
    final List<StartType> types = _more ? <StartType>[...shown, ...rest] : shown;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          types.isEmpty ? 'Nothing in your log yet.' : 'What are you doing?',
          style: OG.muted(),
        ),
        const SizedBox(height: 14),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: 4),
            children: <Widget>[
              for (int i = 0; i < types.length; i++) ...<Widget>[
                ProposalRow(
                  title: types[i].name,
                  primary: i == 0,
                  onTap: () => _draft.pick(types[i].name),
                ),
                const SizedBox(height: 10),
              ],
              if (!_more && rest.isNotEmpty) ...<Widget>[
                Align(
                  alignment: Alignment.centerLeft,
                  child: SheetLink(label: 'More from your log', onTap: () => setState(() => _more = true)),
                ),
                const SizedBox(height: 10),
              ],
              NewKindRow(label: 'Other', onTap: _draft.openOther),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Align(
          alignment: Alignment.centerLeft,
          child: SheetLink(label: 'Start empty, without a plan', onTap: _empty),
        ),
      ],
    );
  }
}
