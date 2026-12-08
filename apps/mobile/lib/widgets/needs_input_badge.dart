import 'package:flutter/material.dart';

import '../theme.dart';

/// The orange of the "needs input" badge.
const Color needsInputOrange = Color(0xFFE5531A);

/// Words for screen readers.
const String needsInputLabel = 'The coach needs your input';

/// A small orange "!" in a circle: the coach needs the person's input to
/// describe this exercise. With [onTap] the tap area is 48 x 48; without it
/// the badge is only a mark.
class NeedsInputBadge extends StatelessWidget {
  const NeedsInputBadge({super.key, this.onTap});

  final VoidCallback? onTap;

  static const double size = 20;

  @override
  Widget build(BuildContext context) {
    final Widget dot = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(color: needsInputOrange, shape: BoxShape.circle),
      child: Text('!', style: OG.body(size: 14, weight: FontWeight.w900, color: OG.white).copyWith(height: 1)),
    );
    final VoidCallback? tap = onTap;
    if (tap == null) {
      return Semantics(
        key: const ValueKey<String>('needs-input-mark'),
        label: needsInputLabel,
        child: ExcludeSemantics(child: dot),
      );
    }
    return Semantics(
      label: needsInputLabel,
      button: true,
      child: GestureDetector(
        key: const ValueKey<String>('needs-input-badge'),
        behavior: HitTestBehavior.opaque,
        onTap: tap,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Padding(padding: const EdgeInsets.only(left: 2), child: ExcludeSemantics(child: dot)),
          ),
        ),
      ),
    );
  }
}

/// A name with the [NeedsInputBadge] right after its last word, on the same
/// line: the last word and the badge never part. With [show] false it is only
/// the name. With [onTap] the badge is a 48 x 48 button and the line is as
/// high as the button (the caller takes that out of its spacing).
class NameWithBadge extends StatelessWidget {
  const NameWithBadge({
    super.key,
    required this.name,
    required this.style,
    required this.show,
    this.onTap,
    this.maxLines,
    this.textKey,
  });

  final String name;
  final TextStyle style;
  final bool show;
  final VoidCallback? onTap;
  final int? maxLines;

  /// Key of the [Text] that holds the name.
  final Key? textKey;

  @override
  Widget build(BuildContext context) {
    if (!show) {
      return Text(name, key: textKey, maxLines: maxLines, overflow: maxLines == null ? null : TextOverflow.ellipsis, style: style);
    }
    final String n = name.trimRight();
    final int cut = n.lastIndexOf(RegExp(r'\s'));
    final String head = cut < 0 ? '' : n.substring(0, cut + 1);
    final String last = cut < 0 ? n : n.substring(cut + 1);
    return Text.rich(
      TextSpan(children: <InlineSpan>[
        if (head.isNotEmpty) TextSpan(text: head),
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Flexible(child: Text(last, maxLines: 1, overflow: TextOverflow.ellipsis, style: style)),
              if (onTap == null) const SizedBox(width: 6),
              NeedsInputBadge(onTap: onTap),
            ],
          ),
        ),
      ]),
      key: textKey,
      maxLines: maxLines,
      overflow: maxLines == null ? TextOverflow.clip : TextOverflow.ellipsis,
      style: style,
    );
  }
}
