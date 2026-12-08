import 'package:flutter/material.dart';

import '../theme.dart';
import 'item_state.dart';
import 'needs_input_badge.dart';
import 'og_button.dart';

/// One-line carousel chip: name, count such as "1 / 6", and a discard cross.
/// Reordering is done by long-press drag in [ExerciseCarousel].
class ExerciseCard extends StatelessWidget {
  const ExerciseCard({
    super.key,
    required this.name,
    required this.progressLabel,
    this.state = ItemState.idle,
    this.needsInput = false,
    this.onTap,
    this.onDiscard,
    this.width = 220,
  });

  final String name;
  final String progressLabel;
  final ItemState state;

  /// The coach has no description of it: an orange "!" shows after the name.
  final bool needsInput;
  final VoidCallback? onTap;
  final VoidCallback? onDiscard;
  final double width;

  @override
  Widget build(BuildContext context) {
    final bool current = state == ItemState.current;
    final Color fg = current ? OG.white : OG.ink;
    final Color sub = current ? const Color(0xFFCFCFCF) : OG.mute;
    final Color bg = current
        ? OG.ink
        : (state == ItemState.finished ? OG.done : OG.card);
    return SizedBox(
      width: width,
      height: 46,
      child: Container(
        decoration: ogBox(
          color: bg,
          offset: current ? 4 : 3,
          shadowColor: current ? OG.accent : OG.ink,
          radius: 14,
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: Row(
                    children: <Widget>[
                      Flexible(
                        child: NameWithBadge(
                          name: name,
                          maxLines: 1,
                          show: needsInput,
                          style: OG.body(size: 15, weight: FontWeight.w700, color: fg),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(progressLabel, style: OG.body(size: 13, color: sub)),
                    ],
                  ),
                ),
              ),
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onDiscard,
              child: SizedBox(
                width: 40,
                height: 44,
                child: Icon(Icons.close, size: 18, color: fg),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Trailing "Add" card for the carousel.
class AddCard extends StatelessWidget {
  const AddCard({super.key, required this.onTap, this.label = 'Add', this.compact = false});

  final VoidCallback? onTap;
  final String label;

  /// Only the plus, in a square. For a button that stays beside a strip.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: compact ? 46 : 84,
      child: OgButton(
        onPressed: onTap,
        radius: 14,
        minHeight: 42,
        padding: EdgeInsets.zero,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(Icons.add, size: 20, semanticLabel: compact ? label : null),
            if (!compact) ...<Widget>[
              const SizedBox(width: 4),
              Text(label, style: OG.body(size: 14, weight: FontWeight.w600)),
            ],
          ],
        ),
      ),
    );
  }
}
