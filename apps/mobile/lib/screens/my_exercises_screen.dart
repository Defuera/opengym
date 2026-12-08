import 'package:flutter/material.dart';

import '../app/deps.dart';
import '../data/convex_types.dart';
import '../exercise_text.dart';
import '../models.dart';
import '../stores/exercise_store.dart';
import '../theme.dart';
import '../widgets/exercise_picture.dart';
import '../widgets/merge_sheet.dart';
import '../widgets/my_exercise_row.dart';
import '../widgets/note_box.dart';
import '../widgets/og_chip.dart';
import '../widgets/og_icon_button.dart';
import 'exercise_detail.dart';
import 'exercise_sheet.dart';

/// "My exercises" (ADR-048): every exercise the person has, to search, check
/// and merge. A tap on a row opens the exercise sheet.
class MyExercisesScreen extends StatefulWidget {
  const MyExercisesScreen({super.key, required this.deps});

  final AppDeps deps;

  @override
  State<MyExercisesScreen> createState() => _MyExercisesScreenState();
}

class _MyExercisesScreenState extends State<MyExercisesScreen> {
  final TextEditingController _search = TextEditingController();
  bool _onlyNotChecked = false;
  String? _error;

  ExerciseStore get _store => widget.deps.exercises;

  @override
  void initState() {
    super.initState();
    _store.start();
  }

  @override
  void dispose() {
    _store.stop();
    _search.dispose();
    super.dispose();
  }

  MyExercise? _byId(String id) {
    for (final MyExercise e in _store.items) {
      if (e.userExerciseId == id) {
        return e;
      }
    }
    return null;
  }

  /// Asks which name stays, then merges. The one with more sessions stays at first.
  Future<void> _merge(MyExercise row, ExerciseRef other) async {
    final MyExercise? o = _byId(other.userExerciseId);
    final bool otherFirst = (o?.timesLogged ?? 0) > row.timesLogged;
    final MyExercise? first = otherFirst ? o : row;
    final MyExercise? second = otherFirst ? row : o;
    if (first == null || second == null) {
      return;
    }
    final int? stays = await showMergeSheet(
      context,
      nameA: first.myName,
      timesA: exerciseStats(first),
      nameB: second.myName,
      timesB: exerciseStats(second),
    );
    if (stays == null || !mounted) {
      return;
    }
    final MyExercise keep = stays == 0 ? first : second;
    final MyExercise gone = stays == 0 ? second : first;
    try {
      await _store.merge(gone, keep);
      if (mounted) {
        setState(() => _error = null);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = e is ConvexCallException ? e.message : 'Could not merge. Try again.');
      }
    }
  }

  Widget _row(MyExercise e) {
    final ExerciseRef? same = e.possiblySameAs.isEmpty ? null : e.possiblySameAs.first;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: KeyedSubtree(
        key: ValueKey<String>('my-exercise-${e.userExerciseId}'),
        child: MyExerciseRow(
          thumb: ExerciseThumb(image: exerciseImage(widget.deps, e)),
          name: e.myName,
          libraryName: e.otherName,
          stats: exerciseStats(e),
          notChecked: !e.checkedByPerson,
          needsInput: e.needsInput,
          onTap: () => showExerciseSheet(context, widget.deps, id: e.userExerciseId),
          sameAs: same?.myName,
          onMerge: same == null ? null : () => _merge(e, same),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge(<Listenable>[_store, _search, widget.deps.art]),
          builder: (BuildContext context, Widget? child) {
            final List<MyExercise> shown = <MyExercise>[
              for (final MyExercise e in _store.items)
                if (exerciseMatches(e, _search.text) && (!_onlyNotChecked || !e.checkedByPerson)) e,
            ];
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
              children: <Widget>[
                Row(
                  children: <Widget>[
                    OgIconButton(icon: Icons.chevron_left, onPressed: () => Navigator.of(context).pop()),
                    const SizedBox(width: 12),
                    Expanded(child: Text('My exercises', style: OG.display(32))),
                  ],
                ),
                const SizedBox(height: 18),
                _searchField(),
                const SizedBox(height: 12),
                Wrap(
                  children: <Widget>[
                    KeyedSubtree(
                      key: const ValueKey<String>('filter-not-checked'),
                      child: IntrinsicWidth(
                        child: OgChip(
                          label: 'Not checked',
                          selected: _onlyNotChecked,
                          onTap: () => setState(() => _onlyNotChecked = !_onlyNotChecked),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (_error != null) ...<Widget>[
                  Text(_error!, key: const ValueKey<String>('my-exercises-error'), style: OG.body(size: 15, weight: FontWeight.w600)),
                  const SizedBox(height: 10),
                ],
                if (_store.error != null)
                  NoteBox(title: 'Your exercises are not available.', message: _store.error!)
                else if (_store.loading && _store.items.isEmpty)
                  Text(widget.deps.connection.connected ? 'Loading…' : 'Your exercises load when you are connected.', style: OG.muted())
                else if (shown.isEmpty)
                  NoteBox(
                    title: _store.items.isEmpty ? 'No exercises yet.' : 'Nothing found.',
                    message: _store.items.isEmpty
                        ? 'Exercises you log in a session show up here.'
                        : 'Change the search, or turn the filter off.',
                  ),
                for (final MyExercise e in shown) _row(e),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _searchField() {
    final OutlineInputBorder idle = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: OG.ink, width: OG.borderWidth),
    );
    return TextField(
      key: const ValueKey<String>('exercise-search'),
      controller: _search,
      style: OG.body(),
      decoration: InputDecoration(
        hintText: 'Search my exercises',
        hintStyle: OG.muted(),
        prefixIcon: const Icon(Icons.search, color: OG.mute),
        filled: true,
        fillColor: OG.card,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: idle,
        enabledBorder: idle,
        focusedBorder: idle.copyWith(borderSide: const BorderSide(color: OG.accent, width: 3)),
      ),
    );
  }
}
