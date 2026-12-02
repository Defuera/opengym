import 'json_util.dart';

/// A row of the central exercise library (ADR-048): what the coach understands
/// an exercise to be. [movement] may be empty.
class LibraryExercise {
  const LibraryExercise({
    required this.exerciseId,
    required this.name,
    this.movement = '',
    this.muscles = const <String>[],
    this.equipment,
    this.measure,
    this.private = false,
    this.rev = 1,
  });

  final String exerciseId;
  final String name;
  final String movement;
  final List<String> muscles;
  final String? equipment;
  final String? measure;
  final bool private;
  final int rev;

  factory LibraryExercise.fromJson(Map<String, dynamic> j) => LibraryExercise(
        exerciseId: str(j['exerciseId']),
        name: str(j['name']),
        movement: str(j['movement']).trim(),
        muscles: strList(j['muscles']),
        equipment: strOrNull(j['equipment']),
        measure: strOrNull(j['measure']),
        private: j['private'] == true,
        rev: intOf(j['rev'], 1),
      );
}

/// Another exercise of the person, named only by id and name.
class ExerciseRef {
  const ExerciseRef({required this.userExerciseId, required this.myName});

  final String userExerciseId;
  final String myName;

  factory ExerciseRef.fromJson(Map<String, dynamic> j) =>
      ExerciseRef(userExerciseId: str(j['userExerciseId']), myName: str(j['myName']));
}

/// The state of the picture at the current revision of an exercise.
class MyExerciseArt {
  const MyExerciseArt({this.status = 'none', this.url});

  final String status;
  final String? url;

  bool get hasPicture => url != null && url!.isNotEmpty;

  /// A new picture is being drawn: the old one (if any) shows until it is ready.
  bool get drawing => status == 'pending';

  factory MyExerciseArt.fromJson(Map<String, dynamic> j) =>
      MyExerciseArt(status: str(j['status'], 'none'), url: strOrNull(j['url']));
}

/// One exercise of the person (`queries/userExercises:list` and `get`).
class MyExercise {
  const MyExercise({
    required this.userExerciseId,
    required this.myName,
    this.myNote,
    this.understanding = 'ai',
    this.exercise,
    this.timesLogged = 0,
    this.lastDone,
    this.art = const MyExerciseArt(),
    this.possiblySameAs = const <ExerciseRef>[],
    this.merged = const <ExerciseRef>[],
    this.mergedInto,
    this.archived = false,
  });

  final String userExerciseId;
  final String myName;
  final String? myNote;

  /// "ai" (the coach guessed) or "person" (the person confirmed or corrected).
  final String understanding;
  final LibraryExercise? exercise;
  final int timesLogged;

  /// `YYYY-MM-DD`, or null when never done.
  final String? lastDone;
  final MyExerciseArt art;
  final List<ExerciseRef> possiblySameAs;
  final List<ExerciseRef> merged;
  final String? mergedInto;
  final bool archived;

  bool get checkedByPerson => understanding == 'person';

  /// The coach has a movement text for it.
  bool get hasDescription => (exercise?.movement ?? '').isNotEmpty;

  /// The library name when it differs from the person's name, else null.
  String? get otherName {
    final String? n = exercise?.name;
    if (n == null || n.trim().isEmpty || n.trim().toLowerCase() == myName.trim().toLowerCase()) {
      return null;
    }
    return n.trim();
  }

  factory MyExercise.fromJson(Map<String, dynamic> j) {
    final Map<String, dynamic> ex = asMap(j['exercise']);
    return MyExercise(
      userExerciseId: str(j['userExerciseId']),
      myName: str(j['myName']),
      myNote: strOrNull(j['myNote']),
      understanding: str(j['understanding'], 'ai'),
      exercise: j['exercise'] is Map ? LibraryExercise.fromJson(ex) : null,
      timesLogged: intOf(j['timesLogged']),
      lastDone: strOrNull(j['lastDone']),
      art: MyExerciseArt.fromJson(asMap(j['art'])),
      possiblySameAs: _refs(j['possiblySameAs']),
      merged: _refs(j['merged']),
      mergedInto: strOrNull(j['mergedInto']),
      archived: j['archived'] == true,
    );
  }
}

List<ExerciseRef> _refs(Object? v) => <ExerciseRef>[
      for (final Object? e in asList(v)) ExerciseRef.fromJson(asMap(e)),
    ];

/// One candidate of the coach's proposal after "describe what you do".
class ExerciseCandidate {
  const ExerciseCandidate({
    required this.exerciseId,
    required this.name,
    this.movement = '',
    this.why = '',
    this.private = false,
  });

  final String exerciseId;
  final String name;
  final String movement;
  final String why;
  final bool private;

  /// The line a card shows under the name: the movement, else the reason.
  String get line => movement.isNotEmpty ? movement : why;

  factory ExerciseCandidate.fromJson(Map<String, dynamic> j) => ExerciseCandidate(
        exerciseId: str(j['exerciseId']),
        name: str(j['name']),
        movement: str(j['movement']).trim(),
        why: str(j['why']).trim(),
        private: j['private'] == true,
      );
}

/// "A new exercise from your words": the exercise the coach wrote for a `make`.
class ExerciseMake {
  const ExerciseMake({required this.name, required this.movement, this.muscles = const <String>[], this.equipment});

  final String name;
  final String movement;
  final List<String> muscles;
  final String? equipment;

  ExerciseMake withMovement(String text) =>
      ExerciseMake(name: name, movement: text, muscles: muscles, equipment: equipment);

  factory ExerciseMake.fromJson(Map<String, dynamic> j) => ExerciseMake(
        name: str(j['name']),
        movement: str(j['movement']).trim(),
        muscles: strList(j['muscles']),
        equipment: strOrNull(j['equipment']),
      );

  /// The `make` argument of `commands/userExercises:correct`.
  Map<String, dynamic> toArgs() => <String, dynamic>{
        if (name.trim().isNotEmpty) 'name': name.trim(),
        'movement': movement.trim(),
        if (muscles.isNotEmpty) 'muscles': muscles.take(8).toList(),
        if (equipment != null && equipment!.isNotEmpty) 'equipment': equipment,
      };
}

/// The answer of `commands/defineExercise:define`. It saves nothing.
class ExerciseProposal {
  const ExerciseProposal({required this.candidates, required this.make});

  final List<ExerciseCandidate> candidates;
  final ExerciseMake make;

  factory ExerciseProposal.fromJson(Map<String, dynamic> j) => ExerciseProposal(
        candidates: <ExerciseCandidate>[
          for (final Object? e in asList(j['candidates'])) ExerciseCandidate.fromJson(asMap(e)),
        ].take(3).toList(),
        make: ExerciseMake.fromJson(asMap(j['make'])),
      );
}
