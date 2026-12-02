import 'package:flutter/material.dart';

import '../theme.dart';
import 'og_button.dart';
import 'og_sheet.dart';

/// The confirm step before a merge. It says which name stays and lets the
/// person flip it. Nothing is deleted: the other name is still found as "also
/// logged as" and can be separated again. Returns 0 when [nameA] stays, 1 when
/// [nameB] stays, null when the person cancels. [nameA] stays at first.
Future<int?> showMergeSheet(
  BuildContext context, {
  required String nameA,
  required String timesA,
  required String nameB,
  required String timesB,
}) {
  return showOgSheet<int>(
    context,
    (BuildContext c) => _MergeBody(nameA: nameA, timesA: timesA, nameB: nameB, timesB: timesB),
    title: 'Merge these two?',
  );
}

class _MergeBody extends StatefulWidget {
  const _MergeBody({required this.nameA, required this.timesA, required this.nameB, required this.timesB});

  final String nameA;
  final String timesA;
  final String nameB;
  final String timesB;

  @override
  State<_MergeBody> createState() => _MergeBodyState();
}

class _MergeBodyState extends State<_MergeBody> {
  int _stays = 0;

  @override
  Widget build(BuildContext context) {
    final String keep = _stays == 0 ? widget.nameA : widget.nameB;
    final String gone = _stays == 0 ? widget.nameB : widget.nameA;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text('They become one exercise. The name that stays:', style: OG.muted()),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: ogBox(radius: 16, offset: 3, color: OG.done),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(keep, key: const ValueKey<String>('merge-keeps'), style: OG.body(size: 19, weight: FontWeight.w800)),
              Text(_stays == 0 ? widget.timesA : widget.timesB, style: OG.muted(size: 14)),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Text('"$gone" is still found in your history. You can separate them later.',
            key: const ValueKey<String>('merge-note'), style: OG.muted(size: 15)),
        const SizedBox(height: 4),
        GestureDetector(
          key: const ValueKey<String>('merge-flip'),
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _stays = 1 - _stays),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text('Keep "$gone" instead ›', style: OG.body(size: 16, weight: FontWeight.w700).copyWith(color: OG.accent)),
          ),
        ),
        const SizedBox(height: 6),
        OgButton(
          key: const ValueKey<String>('merge-confirm'),
          variant: OgVariant.accent,
          onPressed: () => Navigator.of(context).pop(_stays),
          child: const Text('Merge'),
        ),
        const SizedBox(height: 8),
        OgButton(
          variant: OgVariant.dashed,
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Not now'),
        ),
      ],
    );
  }
}
