import 'package:flutter/material.dart';

import '../theme.dart';

/// The parts of a review (ADR-041, addendum 2026-12-09): a bold headline, then
/// the sections "Good", "Not so good" and "Next time". Each point shows what
/// happened in ink and why it matters below it in mute. A section with no
/// points is not shown.
class ReviewParts extends StatelessWidget {
  const ReviewParts({
    super.key,
    required this.headline,
    this.good = const <(String, String)>[],
    this.bad = const <(String, String)>[],
    this.next,
  });

  final String headline;

  /// Points as (what, why).
  final List<(String, String)> good;
  final List<(String, String)> bad;
  final (String, String)? next;

  Widget _section(String label, List<(String, String)> points) {
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(label.toUpperCase(), style: OG.muted(size: 12, weight: FontWeight.w700).copyWith(letterSpacing: 0.8)),
          for (final (String, String) p in points) ...<Widget>[
            const SizedBox(height: 6),
            Text(p.$1, style: OG.body(size: 16)),
            if (p.$2.trim().isNotEmpty) Text(p.$2, style: OG.muted(size: 15)),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final (String, String)? n = next;
    return Column(
      key: const ValueKey<String>('review-parts'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(headline, style: OG.body(size: 17, weight: FontWeight.w700)),
        if (good.isNotEmpty) _section('Good', good),
        if (bad.isNotEmpty) _section('Not so good', bad),
        if (n != null) _section('Next time', <(String, String)>[n]),
      ],
    );
  }
}
