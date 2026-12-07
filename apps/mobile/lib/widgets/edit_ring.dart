import 'dart:ui' show PathMetric;

import 'package:flutter/material.dart';

import '../theme.dart';

/// The Edit button of the send countdown (ADR-050): a pencil in the size and
/// shape of the other composer buttons. Its own border is the countdown: the
/// accent colour fills the border clockwise from the top centre as [progress]
/// goes from 0 to 1. The rest of the border keeps the normal colour. No other mark.
class EditRing extends StatelessWidget {
  const EditRing({super.key, required this.progress, required this.onTap});

  final double progress;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Edit message',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: Container(
              width: 36,
              height: 36,
              foregroundDecoration: ShapeDecoration(shape: _FillBorder(progress.clamp(0.0, 1.0))),
              decoration: BoxDecoration(
                color: OG.card,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: OG.ink, width: OG.borderWidth),
              ),
              child: const Icon(Icons.edit_outlined, size: 22),
            ),
          ),
        ),
      ),
    );
  }
}

/// Paints the accent part of the border over the normal border.
class _FillBorder extends ShapeBorder {
  const _FillBorder(this.progress);

  final double progress;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => Path()..addRect(rect);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => Path()..addRect(rect);

  @override
  ShapeBorder scale(double t) => this;

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (progress <= 0) {
      return;
    }
    const double r = 12;
    final Rect b = rect.deflate(OG.borderWidth / 2);
    const double rr = r - OG.borderWidth / 2;
    // A path that starts at the top centre and goes clockwise.
    final Path full = Path()
      ..moveTo(b.center.dx, b.top)
      ..lineTo(b.right - rr, b.top)
      ..arcToPoint(Offset(b.right, b.top + rr), radius: const Radius.circular(rr))
      ..lineTo(b.right, b.bottom - rr)
      ..arcToPoint(Offset(b.right - rr, b.bottom), radius: const Radius.circular(rr))
      ..lineTo(b.left + rr, b.bottom)
      ..arcToPoint(Offset(b.left, b.bottom - rr), radius: const Radius.circular(rr))
      ..lineTo(b.left, b.top + rr)
      ..arcToPoint(Offset(b.left + rr, b.top), radius: const Radius.circular(rr))
      ..close();
    final Paint fill = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = OG.borderWidth
      ..color = OG.accent;
    for (final PathMetric m in full.computeMetrics()) {
      canvas.drawPath(m.extractPath(0, m.length * progress), fill);
    }
  }

  @override
  bool operator ==(Object other) => other is _FillBorder && other.progress == progress;

  @override
  int get hashCode => progress.hashCode;
}
