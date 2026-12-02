import 'package:flutter/material.dart';

import '../app/deps.dart';
import '../data/convex_types.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/coach_loader.dart';
import '../widgets/proposal_pick_card.dart';
import '../widgets/sheet_link.dart';
import 'exercise_describe.dart';

enum _Step { describe, asking, failed, proposal, saving }

/// "This is not what I do" (ADR-048): the person describes the exercise, the
/// coach proposes up to three library exercises and a new one from the
/// words, the person taps one. Then [onDone] runs (the sheet goes back to the
/// exercise) or [onBack] when the person leaves the step.
class ExerciseCorrection extends StatefulWidget {
  const ExerciseCorrection({super.key, required this.deps, required this.item, required this.onDone, required this.onBack});

  final AppDeps deps;
  final MyExercise item;
  final VoidCallback onDone;
  final VoidCallback onBack;

  @override
  State<ExerciseCorrection> createState() => _ExerciseCorrectionState();
}

class _ExerciseCorrectionState extends State<ExerciseCorrection> {
  _Step _step = _Step.describe;
  String _words = '';
  List<String> _files = <String>[];
  ExerciseProposal? _proposal;
  final TextEditingController _movement = TextEditingController();
  String _failure = 'The coach did not answer.';
  String? _error;
  int _run = 0; // the coach call that counts; leaving the step makes it stale

  @override
  void dispose() {
    _run++;
    _movement.dispose();
    super.dispose();
  }

  Future<void> _ask(String words, List<String> files) async {
    final int run = ++_run;
    setState(() {
      _words = words;
      _files = files;
      _step = _Step.asking;
      _error = null;
    });
    try {
      final ExerciseProposal p = await widget.deps.exercises.define(widget.item, words, fileIds: files);
      if (!mounted || run != _run) {
        return;
      }
      _movement.text = p.make.movement;
      setState(() {
        _proposal = p;
        _step = _Step.proposal;
      });
    } catch (e) {
      if (!mounted || run != _run) {
        return;
      }
      final bool offline = e is ConvexCallException && e.message == const ConvexCallException.unreachable().message;
      setState(() {
        _failure = offline ? 'You are offline. The coach was not asked.' : 'The coach did not answer.';
        _step = _Step.failed;
      });
    }
  }

  Future<void> _save(Future<void> Function() change, {bool noteFromWords = false}) async {
    setState(() {
      _step = _Step.saving;
      _error = null;
    });
    try {
      await change();
    } catch (e) {
      if (mounted) {
        setState(() {
          _step = _Step.proposal;
          _error = e is ConvexCallException ? e.message : 'Could not save. Try again.';
        });
      }
      return;
    }
    // Their words are the note, unless a note exists already. A failure here loses nothing important.
    if (noteFromWords && (widget.item.myNote ?? '').trim().isEmpty) {
      try {
        await widget.deps.exercises.setNote(widget.item, _words.length > 600 ? _words.substring(0, 600) : _words);
      } catch (_) {}
    }
    if (mounted) {
      widget.onDone();
    }
  }

  @override
  Widget build(BuildContext context) {
    switch (_step) {
      case _Step.describe:
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            ExerciseDescribe(deps: widget.deps, initialText: _words, onSend: _ask),
            SheetLink(key: const ValueKey<String>('describe-back'), label: 'Back', onTap: widget.onBack),
          ],
        );
      case _Step.asking:
        return CoachLoader(
          title: 'Finding your exercise',
          actionLabel: 'Change my words',
          onAction: () => setState(() {
            _run++;
            _step = _Step.describe;
          }),
        );
      case _Step.failed:
        return CoachFailedCard(
          message: _failure,
          onRetry: () => _ask(_words, _files),
          emptyLabel: 'Change my words',
          onEmpty: () => setState(() => _step = _Step.describe),
        );
      case _Step.proposal:
      case _Step.saving:
        return _proposalView(_step == _Step.saving);
    }
  }

  Widget _proposalView(bool busy) {
    final ExerciseProposal p = _proposal!;
    final ExerciseMake make = p.make;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text('Pick the one you do.', style: OG.muted(size: 15, weight: FontWeight.w600)),
        const SizedBox(height: 10),
        if (_error != null) ...<Widget>[
          Text(_error!, key: const ValueKey<String>('correction-error'), style: OG.body(size: 15, weight: FontWeight.w600)),
          const SizedBox(height: 10),
        ],
        for (int i = 0; i < p.candidates.length; i++) ...<Widget>[
          KeyedSubtree(
            key: ValueKey<String>('candidate-$i'),
            child: ProposalPickCard(
              title: p.candidates[i].name,
              line: p.candidates[i].line,
              busy: busy,
              onPick: () => _save(() => widget.deps.exercises.correctWith(widget.item, p.candidates[i])),
            ),
          ),
          const SizedBox(height: 10),
        ],
        MakeCard(
          controller: _movement,
          busy: busy,
          onSave: () => _save(
            () => widget.deps.exercises.correctMake(widget.item, make.withMovement(_movement.text.trim())),
            noteFromWords: true,
          ),
        ),
        if (busy) Padding(padding: const EdgeInsets.only(top: 10), child: Text('Saving…', style: OG.muted(size: 14))),
      ],
    );
  }
}
