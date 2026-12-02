import 'package:flutter/material.dart';

import '../theme.dart';
import 'exercise_anim.dart';

/// The big picture of an exercise in its sheet: the two poses that fade into
/// each other. With no picture yet a quiet box says so. While a new picture is
/// drawn ([drawing]) the old one stays, with a small note under it.
class ExercisePicture extends StatefulWidget {
  const ExercisePicture({super.key, required this.image, this.drawing = false});

  final ImageProvider? image;
  final bool drawing;

  @override
  State<ExercisePicture> createState() => _ExercisePictureState();
}

class _ExercisePictureState extends State<ExercisePicture> {
  /// A tap makes the picture big, another tap makes it small again.
  bool _big = false;

  @override
  Widget build(BuildContext context) {
    final ImageProvider? img = widget.image;
    final bool drawing = widget.drawing;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        GestureDetector(
          key: const ValueKey<String>('exercise-picture-toggle'),
          behavior: HitTestBehavior.opaque,
          onTap: img == null ? null : () => setState(() => _big = !_big),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: _big ? 320 : 200),
            child: img == null
              ? AspectRatio(
                  aspectRatio: 3 / 4,
                  child: Container(
                    key: const ValueKey<String>('exercise-picture-none'),
                    decoration: ogBox(color: OG.soft, radius: 12, shadow: false),
                    alignment: Alignment.center,
                    child: const Icon(Icons.fitness_center, size: 40, color: OG.mute),
                  ),
                )
              : ExerciseAnim(key: const ValueKey<String>('exercise-picture'), image: img),
          ),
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
