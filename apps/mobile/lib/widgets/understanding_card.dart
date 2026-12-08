import 'package:flutter/material.dart';

import '../theme.dart';
import 'underline_link.dart';

/// What the coach understands an exercise to be: the movement text and the
/// muscles and equipment as soft pills, in the card look (white, 2 px ink
/// border, hard shadow). With [guess] true the coach only guessed: a small
/// "The coach's guess" label shows on top and "Yes, that's right" at the
/// bottom right calls [onRight].
class UnderstandingCard extends StatelessWidget {
  const UnderstandingCard({
    super.key,
    required this.movement,
    this.muscles = const <String>[],
    this.equipment,
    this.guess = false,
    this.onRight,
  });

  final String movement;
  final List<String> muscles;
  final String? equipment;
  final bool guess;

  /// Null: the link is off (a change is being saved).
  final VoidCallback? onRight;

  @override
  Widget build(BuildContext context) {
    final List<String> chips = <String>[
      for (final String m in muscles)
        if (m.trim().isNotEmpty) m.trim(),
      if ((equipment ?? '').trim().isNotEmpty) equipment!.trim(),
    ];
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(16, 16, 16, guess ? 4 : 16),
      decoration: ogBox(radius: 16, offset: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (guess) ...<Widget>[
            Text("The coach's guess",
                key: const ValueKey<String>('understanding-guess-label'),
                style: OG.muted(size: 13, weight: FontWeight.w700).copyWith(height: 16 / 13)),
            const SizedBox(height: 12),
          ],
          Text(movement,
              key: const ValueKey<String>('understanding-movement'),
              style: OG.body(size: 16).copyWith(height: 1.5)),
          if (chips.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            Wrap(
              key: const ValueKey<String>('understanding-chips'),
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[for (final String c in chips) _pill(c)],
            ),
          ],
          if (guess) ...<Widget>[
            const SizedBox(height: 0),
            Align(
              alignment: Alignment.centerRight,
              child: KeyedSubtree(
                key: const ValueKey<String>('understanding-right'),
                child: UnderlineLink(label: "Yes, that's right", onTap: onRight),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _pill(String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(color: OG.soft, borderRadius: BorderRadius.circular(999)),
        child: Text(text, style: OG.body(size: 13, weight: FontWeight.w600)),
      );
}
