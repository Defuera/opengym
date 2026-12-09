import 'package:flutter/material.dart';

import '../theme.dart';
import 'og_button.dart';

/// The body of the "Change plan" sheet: one text field for what to change, a
/// "Rebuild" button, and a line when offline or after a failure. The text is
/// written in [input], the shared composer (text, voice, photos, files), which
/// the screen builds on [controller]. The caller owns [controller], so typed text
/// survives closing the sheet.
class ProposalFeedback extends StatelessWidget {
  const ProposalFeedback({
    super.key,
    required this.controller,
    required this.input,
    required this.failed,
    required this.online,
    required this.onRebuild,
    this.hint = 'Change something? For example: no water bottles, I have dumbbells',
  });

  /// The grey text of the empty box.
  final String hint;

  final TextEditingController controller;

  /// The composer on [controller] (no send button of its own: "Rebuild" is the action).
  final Widget input;
  final bool failed;
  final bool online;

  /// Called with the trimmed text.
  final void Function(String feedback) onRebuild;

  void _send() {
    final String t = controller.text.trim();
    if (t.isNotEmpty) {
      FocusManager.instance.primaryFocus?.unfocus();
      onRebuild(t);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (BuildContext context, Widget? child) {
        final bool can = online && controller.text.trim().isNotEmpty;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            input,
            const SizedBox(height: 12),
            OgButton(
              variant: OgVariant.accent,
              onPressed: can ? _send : null,
              child: const Text('Rebuild'),
            ),
            if (!online)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                    'Offline. You can rebuild when you are back online.',
                    style: OG.muted(size: 14)),
              ),
            if (failed && online)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('Could not rebuild. Try again.',
                    style: OG.muted(size: 14)),
              ),
          ],
        );
      },
    );
  }
}
