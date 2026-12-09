import 'package:flutter/material.dart';

import '../theme.dart';
import 'og_button.dart';
import 'start_details.dart';

/// "Other" in the Start tab: one free text (max 2000) that says what the user
/// wants to do, and "Start". The coach names the activity and builds the
/// session. "Start" stays off while the text is empty.
class StartOther extends StatelessWidget {
  const StartOther({
    super.key,
    required this.text,
    required this.input,
    required this.onBack,
    required this.onStart,
  });

  /// Read only to switch "Start" on and off.
  final TextEditingController text;

  /// The shared composer for the text (and the photos and files), built by the screen.
  final Widget input;
  final VoidCallback onBack;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        StartStepHeader(title: 'Other', onBack: onBack),
        const SizedBox(height: 8),
        Flexible(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text('What do you want to do?', style: OG.muted(size: 14, weight: FontWeight.w600)),
                const SizedBox(height: 6),
                ClipRRect(borderRadius: BorderRadius.circular(16), child: input),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: text,
          builder: (BuildContext context, TextEditingValue v, Widget? child) {
            return OgButton(
              variant: OgVariant.accent,
              onPressed: v.text.trim().isEmpty ? null : onStart,
              child: const Text('Start'),
            );
          },
        ),
      ],
    );
  }
}
