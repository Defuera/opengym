import 'package:flutter/material.dart';

import '../theme.dart';

/// A text link: ink colour, bold 16, underlined. The tap area is at least 48 px
/// high; the text keeps its own 24 px line, the rest is padding (12 px above and below).
class UnderlineLink extends StatelessWidget {
  const UnderlineLink({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(
          label,
          style: OG.body(size: 16, weight: FontWeight.w700).copyWith(
            height: 1.5,
            decoration: TextDecoration.underline,
            decorationThickness: 1.5,
          ),
        ),
      ),
    );
  }
}
