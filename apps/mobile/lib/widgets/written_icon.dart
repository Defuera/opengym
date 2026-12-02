import 'package:flutter/material.dart';

import '../theme.dart';

/// A small quiet icon: this session is written to the phone's health store.
class WrittenIcon extends StatelessWidget {
  const WrittenIcon({super.key, this.size = 16});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Written to Health',
      excludeFromSemantics: true,
      child: Icon(
        Icons.cloud_done_outlined,
        key: const ValueKey<String>('written-icon'),
        size: size,
        color: OG.mute,
        semanticLabel: 'Written to Health',
      ),
    );
  }
}
