import 'package:flutter/material.dart';

import '../app/deps.dart';
import '../data/convex_types.dart';
import '../models.dart';
import '../stores/exercise_store.dart';
import '../theme.dart';
import '../widgets/choice_sheet.dart';
import '../widgets/exercise_picture.dart';
import '../widgets/labeled_field.dart';
import '../widgets/og_button.dart';
import '../widgets/sheet_link.dart';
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

/// The exercise sheet, first step (ADR-048): picture, what the coach
/// understands, the person's note, rename. [onCorrect] opens the coach chat about
/// the exercise (ADR-051). [onClose] closes the sheet.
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
  late final TextEditingController _note = TextEditingController(text: widget.item.myNote ?? '');
  late final TextEditingController _name = TextEditingController(text: widget.item.myName);
  String? _error;
  bool _busy = false;

  @override
  void didUpdateWidget(ExerciseDetail old) {
    super.didUpdateWidget(old);
    // A field the person did not touch follows the server.
    if (_note.text == (old.item.myNote ?? '')) {
      _note.text = widget.item.myNote ?? '';
    }
    if (_name.text == old.item.myName) {
      _name.text = widget.item.myName;
    }
  }

  @override
  void dispose() {
    _note.dispose();
    _name.dispose();
    super.dispose();
  }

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
        SheetChoice(value: 'keep', label: 'Keep it', variant: OgVariant.dashed),
      ],
    );
    if (c == 'archive' && mounted) {
      await _run(() => _store.archive(widget.item), after: widget.onClose);
    }
  }

  @override
  Widget build(BuildContext context) {
    final MyExercise e = widget.item;
    final bool noteChanged = _note.text.trim() != (e.myNote ?? '').trim();
    final bool nameChanged = _name.text.trim().isNotEmpty && _name.text.trim() != e.myName;
    return SingleChildScrollView(
      key: const ValueKey<String>('exercise-detail'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Center(child: ExercisePicture(image: exerciseImage(widget.deps, e), drawing: e.art.drawing)),
          const SizedBox(height: 14),
          Text(e.myName, key: const ValueKey<String>('exercise-my-name'), textAlign: TextAlign.center, style: OG.display(26)),
          const SizedBox(height: 14),
          UnderstandingCard(
            libraryName: e.exercise?.name,
            movement: e.exercise?.movement ?? '',
            confirmed: e.checkedByPerson,
            busy: _busy,
            onRight: () => _run(() => _store.confirm(e)),
            onCorrect: widget.onCorrect,
          ),
          if (_error != null) ...<Widget>[
            const SizedBox(height: 10),
            Text(_error!, key: const ValueKey<String>('detail-error'), style: OG.body(size: 15, weight: FontWeight.w600)),
          ],
          const SizedBox(height: 10),
          Text(
            'Doing a different exercise from now on? Swap it in the session instead. '
            'This screen corrects what this exercise has always been.',
            key: const ValueKey<String>('wrong-use-line'),
            style: OG.muted(size: 14),
          ),
          const SizedBox(height: 18),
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
          LabeledField(
            key: const ValueKey<String>('note-field'),
            label: 'My note',
            controller: _note,
            hint: 'Your own words about this exercise',
            minLines: 2,
            maxLines: 6,
            maxLength: 600,
            autocorrect: true,
            onChanged: (String _) => setState(() {}),
          ),
          if (noteChanged) ...<Widget>[
            const SizedBox(height: 10),
            OgButton(
              key: const ValueKey<String>('note-save'),
              onPressed: _busy ? null : () => _run(() => _store.setNote(e, _note.text.trim())),
              child: const Text('Save note'),
            ),
          ],
          const SizedBox(height: 18),
          LabeledField(
            key: const ValueKey<String>('rename-field'),
            label: 'Name',
            controller: _name,
            maxLength: 80,
            autocorrect: true,
            helper: 'Only your name for it changes. Your history stays.',
            onChanged: (String _) => setState(() {}),
          ),
          const SizedBox(height: 10),
          OgButton(
            key: const ValueKey<String>('rename-save'),
            onPressed: _busy || !nameChanged ? null : () => _run(() => _store.rename(e, _name.text.trim())),
            child: const Text('Rename'),
          ),
          const SizedBox(height: 8),
          SheetLink(key: const ValueKey<String>('archive-link'), label: 'Archive this exercise', onTap: _archive),
        ],
      ),
    );
  }
}
