import 'package:flutter/material.dart';

import '../stores/ai_model_store.dart';
import '../stores/connection_store.dart';
import '../theme.dart';
import '../widgets/og_icon_button.dart';
import 'coach_model_panel.dart';

/// The coach model on its own screen, opened from Settings (owner's request, 2026-12-03).
class CoachModelScreen extends StatelessWidget {
  const CoachModelScreen(
      {super.key, required this.store, required this.connection});

  final AiModelStore store;
  final ConnectionStore connection;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
          children: <Widget>[
            Row(
              children: <Widget>[
                OgIconButton(
                    icon: Icons.chevron_left,
                    onPressed: () => Navigator.of(context).pop()),
                const SizedBox(width: 12),
                Expanded(child: Text('Coach model', style: OG.display(32))),
              ],
            ),
            CoachModelPanel(store: store, connection: connection),
          ],
        ),
      ),
    );
  }
}
