import 'package:opengym/models.dart';

const LibraryExercise abWheel = LibraryExercise(
  exerciseId: 'cat:ab-wheel',
  name: 'Ab Wheel Rollout',
  movement: 'Kneel, hold the wheel, roll out until your body is straight, then pull back in.',
  muscles: <String>['abs'],
);

/// The coach guessed. The person calls it "Flat abs".
MyExercise flatAbs({String understanding = 'ai', LibraryExercise? exercise = abWheel, String? note, MyExerciseArt? art}) => MyExercise(
      userExerciseId: 'ux:flat abs',
      myName: 'Flat abs',
      myNote: note,
      understanding: understanding,
      exercise: exercise,
      timesLogged: 5,
      lastDone: '2026-12-01',
      art: art ?? const MyExerciseArt(status: 'ready', url: 'https://x.test/ab.png'),
    );

MyExercise legPress({String understanding = 'person', List<ExerciseRef> same = const <ExerciseRef>[], int times = 12}) => MyExercise(
      userExerciseId: 'ux:leg press',
      myName: 'Leg press',
      understanding: understanding,
      exercise: const LibraryExercise(exerciseId: 'cat:leg-press', name: 'Leg Press', movement: 'Push the sled away with both legs.'),
      timesLogged: times,
      lastDone: '2026-11-28',
      possiblySameAs: same,
    );

const ExerciseProposal sampleProposal = ExerciseProposal(
  candidates: <ExerciseCandidate>[
    ExerciseCandidate(exerciseId: 'cat:crunch', name: 'Crunch', movement: 'Lie on your back and curl your shoulders up.'),
    ExerciseCandidate(exerciseId: 'cat:plank', name: 'Plank', why: 'You said you hold still on your elbows.'),
  ],
  make: ExerciseMake(name: 'Flat abs', movement: 'Lie flat, press your lower back down, lift your legs a little.'),
);
