import 'package:flutter/material.dart';

import '../theme.dart';
import 'og_button.dart';

/// What the coach understands an exercise to be, and what the person can do
/// about it. [libraryName] null means the coach has no exercise for it yet.
///
/// While the coach only guessed ([confirmed] false) the person taps "Right" or
/// "This is not what I do". Once the person decided, a quiet line says so and
/// "Change" opens the same correction.
class UnderstandingCard extends StatelessWidget {
  const UnderstandingCard({
    super.key,
    required this.libraryName,
    required this.movement,
    required this.confirmed,
    required this.onRight,
    required this.onCorrect,
    this.busy = false,
  });

  final String? libraryName;
  final String movement;
  final bool confirmed;
  final VoidCallback onRight;
  final VoidCallback onCorrect;

  /// A change is being saved: the buttons are off.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final String? name = libraryName;
    final bool described = name != null && movement.isNotEmpty;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: ogBox(radius: 16, offset: 3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (name != null)
            Text.rich(
              TextSpan(children: <InlineSpan>[
                TextSpan(text: 'The coach understands this as: ', style: OG.muted(size: 15)),
                TextSpan(text: name, style: OG.body(size: 17, weight: FontWeight.w800)),
              ]),
              key: const ValueKey<String>('understanding-name'),
            ),
          if (described) ...<Widget>[
            const SizedBox(height: 6),
            Text(movement, key: const ValueKey<String>('understanding-movement'), style: OG.body(size: 16)),
          ] else ...<Widget>[
            if (name != null) const SizedBox(height: 6),
            Text('The coach has no description of this exercise yet.',
                key: const ValueKey<String>('understanding-none'), style: OG.muted(size: 16)),
          ],
          const SizedBox(height: 14),
          if (confirmed) ...<Widget>[
            Text('You confirmed this.', key: const ValueKey<String>('understanding-confirmed'), style: OG.muted(size: 14)),
            _link('Change', 'understanding-change'),
          ] else ...<Widget>[
            if (name != null) ...<Widget>[
              OgButton(
                key: const ValueKey<String>('understanding-right'),
                variant: OgVariant.accent,
                onPressed: busy ? null : onRight,
                child: const Text('Right'),
              ),
              const SizedBox(height: 10),
            ],
            OgButton(
              key: const ValueKey<String>('understanding-not'),
              onPressed: busy ? null : onCorrect,
              child: Text(name == null ? 'Describe it' : 'This is not what I do'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _link(String label, String key) => GestureDetector(
        key: ValueKey<String>(key),
        behavior: HitTestBehavior.opaque,
        onTap: busy ? null : onCorrect,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Text('$label ›', style: OG.body(size: 16, weight: FontWeight.w700).copyWith(color: OG.accent)),
        ),
      );
}
