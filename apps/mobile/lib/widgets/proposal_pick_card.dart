import 'package:flutter/material.dart';

import '../theme.dart';
import 'og_button.dart';

/// One candidate of the coach's proposal: a name, a line under it and a button to pick it.
class ProposalPickCard extends StatelessWidget {
  const ProposalPickCard({super.key, required this.title, required this.line, required this.onPick, this.busy = false});

  final String title;
  final String line;
  final VoidCallback onPick;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: busy ? null : onPick,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: ogBox(radius: 16, offset: 3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(title, style: OG.body(size: 17, weight: FontWeight.w800)),
            if (line.isNotEmpty) ...<Widget>[
              const SizedBox(height: 4),
              Text(line, style: OG.muted(size: 15)),
            ],
          ],
        ),
      ),
    );
  }
}

/// The card "A new exercise from your words": the written movement can be
/// edited before the person saves it.
class MakeCard extends StatelessWidget {
  const MakeCard({super.key, required this.controller, required this.onSave, this.busy = false});

  final TextEditingController controller;
  final VoidCallback onSave;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final OutlineInputBorder idle = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: OG.ink, width: OG.borderWidth),
    );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: ogBox(radius: 16, offset: 3, color: OG.done),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text('A new exercise from your words', style: OG.body(size: 17, weight: FontWeight.w800)),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey<String>('make-movement'),
            controller: controller,
            minLines: 2,
            maxLines: 6,
            maxLength: 400,
            style: OG.body(size: 16),
            decoration: InputDecoration(
              counterText: '',
              filled: true,
              fillColor: OG.card,
              contentPadding: const EdgeInsets.all(12),
              border: idle,
              enabledBorder: idle,
              focusedBorder: idle.copyWith(borderSide: const BorderSide(color: OG.accent, width: 3)),
            ),
          ),
          const SizedBox(height: 10),
          ListenableBuilder(
            listenable: controller,
            builder: (BuildContext context, Widget? child) => OgButton(
              key: const ValueKey<String>('make-save'),
              variant: OgVariant.accent,
              onPressed: busy || controller.text.trim().isEmpty ? null : onSave,
              child: const Text('Use this'),
            ),
          ),
        ],
      ),
    );
  }
}
