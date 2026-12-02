import 'dart:async';

import 'package:flutter/material.dart';

import '../app/deps.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/og_sheet.dart';
import 'exercise_correction.dart';
import 'exercise_detail.dart';

/// Opens the exercise sheet (ADR-048). Give the logged [name] (a tap on the
/// picture in a session) or the [id] of the person's exercise (the list).
Future<void> showExerciseSheet(BuildContext context, AppDeps deps, {String? name, String? id}) {
  assert((name == null) != (id == null), 'give a name or an id');
  return showOgSheet<void>(
    context,
    (BuildContext c) => ExerciseSheetBody(deps: deps, name: name, id: id),
    title: 'Exercise',
    scroll: false,
  );
}

/// Follows the exercise live and switches between the exercise and the step
/// "describe what you do".
class ExerciseSheetBody extends StatefulWidget {
  const ExerciseSheetBody({super.key, required this.deps, this.name, this.id});

  final AppDeps deps;
  final String? name;
  final String? id;

  @override
  State<ExerciseSheetBody> createState() => _ExerciseSheetBodyState();
}

class _ExerciseSheetBodyState extends State<ExerciseSheetBody> {
  MyExercise? _item;
  bool _loaded = false;
  bool _correcting = false;
  bool _ensured = false;
  StreamSubscription<MyExercise?>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = widget.deps.exercises.watchOne(id: widget.id, name: widget.name).listen(_onItem, onError: (Object _) {});
  }

  void _onItem(MyExercise? e) {
    final String? n = widget.name;
    if (e == null && n != null && !_ensured) {
      // The server has no row for this name yet: ask for one, the live read brings it.
      _ensured = true;
      widget.deps.exercises.ensure(n);
    }
    if (mounted) {
      setState(() {
        _item = e;
        _loaded = true;
      });
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final MyExercise? e = _item;
    if (e == null) {
      return ListenableBuilder(
        listenable: widget.deps.connection,
        builder: (BuildContext c, Widget? w) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Text(
            widget.deps.connection.connected
                ? (_loaded ? 'Looking for this exercise…' : 'Loading…')
                : 'Offline. This opens when the connection is back.',
            key: const ValueKey<String>('exercise-sheet-wait'),
            textAlign: TextAlign.center,
            style: OG.muted(size: 16),
          ),
        ),
      );
    }
    if (_correcting) {
      return SingleChildScrollView(
        child: ExerciseCorrection(
          deps: widget.deps,
          item: e,
          onDone: () => setState(() => _correcting = false),
          onBack: () => setState(() => _correcting = false),
        ),
      );
    }
    return ExerciseDetail(
      deps: widget.deps,
      item: e,
      onCorrect: () => setState(() => _correcting = true),
      onClose: () => Navigator.of(context).pop(),
    );
  }
}
