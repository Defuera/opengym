import 'package:flutter/material.dart';

import '../theme.dart';
import 'exercise_anim.dart';

/// The big picture of an exercise in its sheet: a box as wide as the content,
/// 224 px high, with the two poses that fade into each other. With no picture
/// yet the box says so. While a new picture is drawn ([drawing]) the old one
/// stays, with a small note under it.
class ExercisePicture extends StatelessWidget {
  const ExercisePicture({super.key, required this.image, this.drawing = false});

  final ImageProvider? image;
  final bool drawing;

  static const double height = 224;

  /// The picture height inside the 2 px border, so the pose keeps its 3:4 shape.
  static const double _inner = height - 2 * OG.borderWidth;

  @override
  Widget build(BuildContext context) {
    final ImageProvider? img = image;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(
          key: img == null ? const ValueKey<String>('exercise-picture-none') : const ValueKey<String>('exercise-picture-box'),
          height: height,
          alignment: Alignment.center,
          clipBehavior: Clip.antiAlias,
          decoration: ogBox(color: const Color(0xFFFBFAF7), radius: 16, shadow: false),
          child: img == null
              ? Text('No picture yet', style: OG.muted(size: 15))
              : ExerciseAnim(key: const ValueKey<String>('exercise-picture'), image: img, size: _inner * 3 / 4, framed: false),
        ),
        if (drawing) ...<Widget>[
          const SizedBox(height: 8),
          Text('Drawing a new picture', key: const ValueKey<String>('picture-drawing'), style: OG.muted(size: 14)),
        ],
      ],
    );
  }
}

/// The small picture of a row in the list. A box with an icon when there is none.
class ExerciseThumb extends StatelessWidget {
  const ExerciseThumb({super.key, required this.image, this.size = 56});

  final ImageProvider? image;
  final double size;

  @override
  Widget build(BuildContext context) {
    final ImageProvider? img = image;
    if (img != null) {
      return ExerciseAnim(image: img, size: size, square: true);
    }
    return Container(
      width: size,
      height: size,
      decoration: ogBox(color: OG.soft, radius: 12, shadow: false),
      alignment: Alignment.center,
      child: const Icon(Icons.fitness_center, size: 22, color: OG.mute),
    );
  }
}
