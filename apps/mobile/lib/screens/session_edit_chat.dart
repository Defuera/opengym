import 'package:flutter/material.dart';

import '../app/deps.dart';
import '../models.dart';
import 'chat_screen.dart';

/// "Edit with the coach" (ADR-053): opens a new chat about one finished
/// session. The context is `session` with the id of that session (the server
/// reads the session itself). The pin line names it, the composer is empty. The
/// coach drafts a change; nothing changes until the person approves the card.
Future<void> openEditSessionChat(NavigatorState nav, AppDeps deps, Session s) async {
  final String name = s.focus == null || s.focus!.isEmpty ? s.type : '${s.type} ${s.focus}';
  await deps.coach.openPart(
    context: ChatContext(screen: 'session', openSessionId: s.id),
    line: 'Session · $name',
    hint: 'Tell the coach what is wrong with this session. It shows a card to approve.',
    composerHint: 'What should change?',
  );
  await nav.push(MaterialPageRoute<void>(builder: (BuildContext c) => ChatScreen(deps: deps, autofocus: true)));
}
