import 'package:flutter/material.dart';

import '../app/deps.dart';
import '../models.dart';
import '../planner.dart';
import '../store.dart';
import '../stores/countdown_store.dart';
import '../stores/exercise_art_store.dart';
import '../stores/exercise_store.dart';
import '../stores/hint_store.dart';
import '../theme.dart';
import '../widgets/choice_sheet.dart';
import '../widgets/comment_line.dart';
import '../widgets/exercise_anim.dart';
import '../widgets/exercise_card.dart';
import '../widgets/exercise_carousel.dart';
import '../widgets/exercise_panel.dart';
import '../widgets/hint_card.dart';
import '../widgets/item_state.dart';
import '../widgets/note_box.dart';
import '../widgets/og_icon_button.dart';
import '../widgets/og_sheet.dart';
import '../widgets/set_list.dart';
import '../widgets/time_list.dart';
import 'comment_photos.dart';
import 'comment_sheet.dart';
import 'exercise_sheet.dart';

/// Maps the active session's exercises onto the carousel.
class ExerciseStrip extends StatelessWidget {
  const ExerciseStrip({super.key, required this.store, required this.onAdd, this.exercises});

  final AppStore store;

  /// The person's exercises: a card shows the orange "!" for one the coach cannot describe. Null: no badge.
  final ExerciseStore? exercises;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final ExerciseStore? ex = exercises;
    if (ex == null) {
      return _strip(context);
    }
    return ListenableBuilder(listenable: ex, builder: (BuildContext c, Widget? w) => _strip(c));
  }

  Widget _strip(BuildContext context) {
    final List<Exercise> list = store.active?.exercises ?? <Exercise>[];
    final List<Widget> cards = <Widget>[];
    for (int i = 0; i < list.length; i++) {
      final Exercise e = list[i];
      final bool fin = allDone(e);
      final int done = e.sets.where((SetEntry s) => s.done).length;
      cards.add(ExerciseCard(
        key: ValueKey<String>(e.id),
        name: e.name,
        progressLabel: '$done / ${e.sets.length}',
        state: i == store.curEx ? ItemState.current : (fin ? ItemState.finished : ItemState.idle),
        onTap: () => store.pickExercise(i),
        onDiscard: () async {
          final bool ok = await confirmDelete(context, title: 'Remove this exercise?', label: 'Remove exercise');
          if (ok && context.mounted) {
            store.discardExercise(i);
          }
        },
      ));
    }
    // The add button stays at the right of the strip: it does not scroll away.
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(
          child: Stack(
            children: <Widget>[
              ExerciseCarousel(
                selectedIndex: store.curEx,
                onReorder: store.moveExercise,
                endPad: 24,
                children: cards,
              ),
              // The cards fade out before the add button, so the button never looks as if it covers one.
              const Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                width: 24,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: <Color>[Color(0x00F2F1EC), OG.ground]),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 2, 20, 0),
          child: AddCard(key: const ValueKey<String>('add-exercise'), onTap: onAdd, label: 'Add exercise', compact: true),
        ),
      ],
    );
  }
}

/// Maps the current exercise onto the big card (title plus list of sets).
class SessionPanel extends StatefulWidget {
  const SessionPanel({super.key, required this.store, this.art, this.deps});

  final AppStore store;

  /// With it the exercise has its comment line (the shared composer needs the app's stores). Null: no comment line.
  final AppDeps? deps;

  /// The exercise pictures. Null: no picture shows.
  final ExerciseArtStore? art;

  @override
  State<SessionPanel> createState() => _SessionPanelState();
}

class _SessionPanelState extends State<SessionPanel> {
  late String? _exId = store.currentExercise?.id;

  AppStore get store => widget.store;
  AppDeps? get deps => widget.deps;
  ExerciseArtStore? get art => widget.art;

  @override
  void initState() {
    super.initState();
    store.addListener(_onStore);
  }

  @override
  void dispose() {
    store.removeListener(_onStore);
    // Leaving the session hides the hint; it is not a dismissal.
    final HintStore? h = deps?.hints;
    if (h != null) {
      Future<void>.microtask(h.hide);
    }
    super.dispose();
  }

  /// Another exercise: the hint hides and the count starts over.
  void _onStore() {
    final String? id = store.currentExercise?.id;
    if (id != _exId) {
      _exId = id;
      deps?.hints?.resetTaps();
      deps?.hints?.hide();
    }
  }

  /// A tap on a stepper button: five quick ones in a row offer [hint].
  void _tapped(String key, String hint) {
    deps?.hints?.tapped(key, hint);
  }

  Widget? _hintCard() {
    final HintStore? h = deps?.hints;
    final Hint? cur = h?.current;
    if (h == null || cur == null) {
      return null;
    }
    return HintCard(text: cur.text, onClose: h.dismiss);
  }

  @override
  Widget build(BuildContext context) {
    final Exercise? ex = store.currentExercise;
    if (ex == null) {
      return const NoteBox(
        title: 'No exercises yet.',
        message: 'Add one from the row above.',
        centered: true,
      );
    }
    final ImageProvider? image = art?.imageFor(ex.name);
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[store.countdown, if (deps?.hints != null) deps!.hints!, if (deps != null) deps!.exercises]),
      builder: (BuildContext c, Widget? w) => _panel(c, ex, image),
    );
  }

  Widget _panel(BuildContext context, Exercise ex, ImageProvider? image) {
    final AppDeps? d = deps;
    final CountdownStore cd = store.countdown;
    int? cdIndex;
    for (int i = 0; i < ex.sets.length; i++) {
      if (cd.isFor(ex.sets[i])) {
        cdIndex = i;
      }
    }
    return ExercisePanel(
      name: ex.name,
      hint: _hint(ex),
      // No picture yet: the same corner keeps a way to the exercise sheet.
      trailing: image != null
          ? _ArtThumb(name: ex.name, image: image, deps: d)
          : d == null
              ? null
              : Semantics(
                  label: 'Exercise details',
                  button: true,
                  child: OgIconButton(
                    key: const ValueKey<String>('exercise-details'),
                    icon: Icons.info_outline,
                    onPressed: () => showExerciseSheet(context, d, name: ex.name),
                  ),
                ),
      children: <Widget>[
        if (ex.isTime)
          TimeList(
            entries: <TimeRowData>[
              for (final SetEntry x in ex.sets)
                TimeRowData(
                  id: x,
                  minutes: x.minutes ?? 0,
                  distanceKm: x.distanceKm == null ? null : fmtKg(x.distanceKm!),
                  done: x.done,
                ),
            ],
            selected: store.curSet,
            onSelect: store.pickSet,
            onAdd: store.addSet,
            onRemove: store.removeSetAt,
            onMinutesChanged: (double d) {
              if (d.abs() == 1) {
                _tapped('min${d > 0 ? '+' : '-'}', holdToStep5Min);
              }
              store.changeMinutes(d);
            },
            onHoldUsed: () => d?.hints?.learned(holdToStep5Min),
            belowEditor: _hintCard(),
            onMinutesSet: store.setMinutes,
            onDistanceChanged: store.setDistance,
            onToggle: store.toggleSet,
            checkPrefix: 'set-check-${store.curEx}',
            countdownIndex: cdIndex,
            remaining: cd.remaining,
            getReady: cdIndex == null ? 0 : cd.getReadyLeft,
            paused: cd.paused,
            onStart: () => store.startCountdown(store.curSet),
            onPauseResume: () => cd.paused ? cd.resume() : cd.pause(),
            onReset: cd.cancel,
          )
        else
          SetList(
          sets: <SetRowData>[
            for (final SetEntry x in ex.sets)
              SetRowData(
                id: x,
                reps: x.reps,
                kg: fmtKg(x.kg),
                done: x.done,
                failed: x.failed,
                isMax: x.isMax,
              ),
          ],
          selected: store.curSet,
          onSelect: store.pickSet,
          onAdd: store.addSet,
          onRemove: store.removeSetAt,
          onRepsChanged: (int x) {
            if (x.abs() == 1) {
              _tapped('reps${x > 0 ? '+' : '-'}', holdToStep10);
            }
            store.changeReps(x);
          },
          onKgChanged: (double x) {
            if (x.abs() == 2.5) {
              _tapped('kg${x > 0 ? '+' : '-'}', holdToStep10);
            }
            store.changeKg(x);
          },
          onHoldUsed: () => d?.hints?.learned(holdToStep10),
          belowEditor: _hintCard(),
          onRepsSet: store.setReps,
          onKgSet: store.setKg,
          onFailedChanged: (bool _) => store.toggleFailed(),
          onToggle: store.toggleSet,
          checkPrefix: 'set-check-${store.curEx}',
        ),
        if (d != null)
          CommentLine(
            comment: ex.comment,
            photos: commentPhotoTiles(context, d, ex.commentFileIds),
            onEdit: () => editExerciseComment(context, d, store, ex),
          ),
      ],
    );
  }
}

String? _hint(Exercise ex) {
  final String? note = ex.note;
  final String? fresh =
      ex.fresh ? 'First time here. Set your numbers once; next time they are pre-filled.' : null;
  if (note != null && note.isNotEmpty) {
    return fresh == null ? note : '$note\n$fresh';
  }
  return fresh;
}

/// The small picture at the right of the exercise title. A tap opens the
/// exercise sheet (ADR-048), which shows the picture large. Without the app's
/// stores ([deps] null) it opens the picture alone.
class _ArtThumb extends StatelessWidget {
  const _ArtThumb({required this.name, required this.image, this.deps});

  final String name;
  final ImageProvider image;
  final AppDeps? deps;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: const ValueKey<String>('exercise-anim'),
      behavior: HitTestBehavior.opaque,
      onTap: () => deps != null ? showExerciseSheet(context, deps!, name: name) : _showLarge(context),
      child: ExerciseAnim(image: image, size: 72, square: true),
    );
  }

  void _showLarge(BuildContext context) {
    showOgSheet<void>(
      context,
      (BuildContext c) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: ExerciseAnim(key: const ValueKey<String>('exercise-anim-large'), image: image),
          ),
        ),
      ),
      title: name,
    );
  }
}
