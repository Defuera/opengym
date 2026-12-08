import 'package:flutter/material.dart';

import '../app/deps.dart';
import '../models.dart';
import 'chat_screen.dart';

/// "Edit with the coach" and "Describe it to the coach" (ADR-051): opens the one chat about the person's
/// own exercise. It is a new thread with the context `my_exercise` (the pin
/// line at the top names the exercise) and an empty composer. The coach asks
/// until it knows how one repetition goes, then drafts the exercise; nothing
/// changes until the person approves the card.
Future<void> openExerciseChat(NavigatorState nav, AppDeps deps, MyExercise item) async {
  await deps.coach.openPart(
    context: ChatContext(screen: 'my_exercise', userExerciseId: item.userExerciseId),
    line: 'Exercise · ${item.myName}',
    hint: 'Tell the coach what you really do. It asks what it needs, then shows a card to approve.',
    composerHint: 'What do you really do?',
  );
  await nav.push(MaterialPageRoute<void>(builder: (BuildContext c) => ChatScreen(deps: deps, autofocus: true)));
}
