import 'package:flutter/material.dart';

import '../app/deps.dart';
import '../data/convex_types.dart';
import '../models.dart';
import '../stores/exercise_store.dart';
import '../theme.dart';
import '../widgets/choice_sheet.dart';
import '../widgets/exercise_picture.dart';
import '../widgets/needs_input_badge.dart';
import '../widgets/og_button.dart';
import '../widgets/underline_link.dart';
import '../widgets/understanding_card.dart';

/// The picture of [item] in its sheet: the picture at the current revision,
/// else the picture drawn for the name.
ImageProvider? exerciseImage(AppDeps deps, MyExercise item) {
  final String? url = item.art.url;
  if (item.art.hasPicture) {
    return deps.art.imageForUrl(url!);
  }
  return deps.art.imageFor(item.myName);
}

/// The exercise sheet (ADR-048, ADR-051): the same layout for every exercise,
/// on one 20 px edge. A small label, the picture, the name, then by state:
/// the confirmed or guessed description in a card, or (the coach has no
/// description) a line and the "Describe it to the coach" button.
/// [onCorrect] opens the exercise chat; the badge, the button and the
/// "Edit with the coach" link all call it. [onClose] closes the sheet.
class ExerciseDetail extends StatefulWidget {
  const ExerciseDetail({super.key, required this.deps, required this.item, required this.onCorrect, required this.onClose});

  final AppDeps deps;
  final MyExercise item;
  final VoidCallback onCorrect;
  final VoidCallback onClose;

  @override
  State<ExerciseDetail> createState() => _ExerciseDetailState();
}

class _ExerciseDetailState extends State<ExerciseDetail> {
  String? _error;
  bool _busy = false;

  ExerciseStore get _store => widget.deps.exercises;

  Future<void> _run(Future<void> Function() action, {VoidCallback? after}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      if (mounted) {
        after?.call();
      }
    } catch (e) {
      if (mounted) {
        _error = e is ConvexCallException ? e.message : 'Could not save. Try again.';
      }
    }
    if (mounted) {
      setState(() => _busy = false);
    }
  }

  Future<void> _archive() async {
    final String? c = await showChoiceSheet(
      context,
      title: 'Archive this exercise?',
      message: 'It leaves your list. Your history stays. Type the name again to bring it back.',
      choices: const <SheetChoice>[
        SheetChoice(value: 'archive', label: 'Archive', key: ValueKey<String>('confirm-archive')),
        SheetChoice(value: 'keep', label: 'Keep it', variant: OgVariant.plain),
      ],
    );
    if (c == 'archive' && mounted) {
      await _run(() => _store.archive(widget.item), after: widget.onClose);
    }
  }

  @override
  Widget build(BuildContext context) {
    final MyExercise e = widget.item;
    final bool needs = e.needsInput;
    final LibraryExercise? lib = e.exercise;
    // The badge button is 48 px high, so its name line is 16 px higher than
    // the plain line. The spacing around the name gives those 16 px back.
    return SingleChildScrollView(
      key: const ValueKey<String>('exercise-detail'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const SizedBox(height: 4),
          Text(
            'EXERCISE',
            key: const ValueKey<String>('exercise-label'),
            style: OG.body(size: 13, weight: FontWeight.w700, color: OG.mute).copyWith(letterSpacing: 0.8, height: 16 / 13),
          ),
          const SizedBox(height: 12),
          ExercisePicture(image: exerciseImage(widget.deps, e), drawing: e.art.drawing),
          SizedBox(height: needs ? 12 : 20),
          NameWithBadge(
            textKey: const ValueKey<String>('exercise-my-name'),
            name: e.myName,
            style: OG.display(26).copyWith(height: 32 / 26),
            show: needs,
            onTap: needs ? widget.onCorrect : null,
          ),
          if (needs) ...<Widget>[
            Text(
              'The coach needs your input to describe this exercise.',
              key: const ValueKey<String>('understanding-none'),
              style: OG.muted(size: 16).copyWith(height: 1.5),
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              child: OgButton(
                key: const ValueKey<String>('describe-button'),
                variant: OgVariant.accent,
                onPressed: widget.onCorrect,
                child: const Text('Describe it to the coach'),
              ),
            ),
          ] else ...<Widget>[
            const SizedBox(height: 8),
            UnderstandingCard(
              movement: lib!.movement,
              muscles: lib.muscles,
              equipment: lib.equipment,
              guess: !e.checkedByPerson,
              onRight: _busy ? null : () => _run(() => _store.confirm(e)),
            ),
            const SizedBox(height: 12),
            UnderlineLink(key: const ValueKey<String>('edit-with-coach'), label: 'Edit with the coach \u203a', onTap: widget.onCorrect),
          ],
          if (_error != null) ...<Widget>[
            const SizedBox(height: 10),
            Text(_error!, key: const ValueKey<String>('detail-error'), style: OG.body(size: 15, weight: FontWeight.w600)),
          ],
          if (e.merged.isNotEmpty) const SizedBox(height: 12),
          for (final ExerciseRef r in e.merged)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: <Widget>[
                  Expanded(child: Text('Also logged as: ${r.myName}', style: OG.body(size: 16))),
                  GestureDetector(
                    key: ValueKey<String>('separate-${r.userExerciseId}'),
                    behavior: HitTestBehavior.opaque,
                    onTap: _busy ? null : () => _run(() => _store.unmerge(r)),
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Text('Separate', style: OG.body(size: 16, weight: FontWeight.w700).copyWith(color: OG.accent)),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          GestureDetector(
            key: const ValueKey<String>('archive-link'),
            behavior: HitTestBehavior.opaque,
            onTap: _archive,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text('Archive this exercise', style: OG.muted(size: 14, weight: FontWeight.w600).copyWith(height: 20 / 14)),
            ),
          ),
        ],
      ),
    );
  }
}
