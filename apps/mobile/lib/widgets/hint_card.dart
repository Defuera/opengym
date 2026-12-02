import 'package:flutter/material.dart';

import '../theme.dart';

/// A small quiet hint: a light bulb, the words and a close button. It is not
/// a dialog and never blocks a tap outside itself.
class HintCard extends StatelessWidget {
  const HintCard({super.key, required this.text, required this.onClose});

  final String text;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 2, 2, 2),
      decoration: BoxDecoration(
        color: OG.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: OG.soft, width: 2),
      ),
      child: Row(
        children: <Widget>[
          const Icon(Icons.lightbulb_outline, size: 20, color: OG.mute),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: OG.body(size: 14, weight: FontWeight.w600, color: OG.mute))),
          GestureDetector(
            key: const ValueKey<String>('hint-close'),
            behavior: HitTestBehavior.opaque,
            onTap: onClose,
            child: const SizedBox(width: 44, height: 44, child: Icon(Icons.close, size: 18, color: OG.mute)),
          ),
        ],
      ),
    );
  }
}
