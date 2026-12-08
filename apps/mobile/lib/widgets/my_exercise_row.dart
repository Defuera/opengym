import 'package:flutter/material.dart';

import '../theme.dart';
import 'needs_input_badge.dart';
import 'og_button.dart';

/// One row of "My exercises": a picture, the person's name, the library name
/// when it differs, "n times · last <date>", and a small "Not checked" tag
/// while the coach only guessed. [sameAs] is the name of an exercise that may
/// be the same one; with it a line and a "Merge" button show under the row.
class MyExerciseRow extends StatelessWidget {
  const MyExerciseRow({
    super.key,
    required this.thumb,
    required this.name,
    required this.stats,
    required this.onTap,
    this.libraryName,
    this.notChecked = false,
    this.needsInput = false,
    this.sameAs,
    this.onMerge,
  });

  final Widget thumb;
  final String name;
  final String? libraryName;
  final String stats;
  final bool notChecked;

  /// The coach has no description yet: an orange "!" shows after the name.
  final bool needsInput;
  final VoidCallback onTap;
  final String? sameAs;
  final VoidCallback? onMerge;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: ogBox(radius: 16, offset: 3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                children: <Widget>[
                  thumb,
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        NameWithBadge(name: name, maxLines: 2, show: needsInput, style: OG.body(size: 17, weight: FontWeight.w800)),
                        if (libraryName != null)
                          Text(libraryName!, maxLines: 1, overflow: TextOverflow.ellipsis, style: OG.muted(size: 14)),
                        Text(stats, style: OG.muted(size: 14)),
                        if (notChecked)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Container(
                              key: const ValueKey<String>('not-checked-tag'),
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: OG.soft,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text('Not checked', style: OG.muted(size: 12, weight: FontWeight.w700)),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right, size: 26, color: OG.ink),
                ],
              ),
            ),
          ),
          if (sameAs != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text('Possibly the same as $sameAs',
                        key: const ValueKey<String>('possibly-same'), style: OG.muted(size: 14)),
                  ),
                  const SizedBox(width: 8),
                  OgButton(
                    key: const ValueKey<String>('merge-button'),
                    minHeight: 40,
                    radius: 12,
                    shadow: false,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    onPressed: onMerge,
                    child: const Text('Merge'),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
