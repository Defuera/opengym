import 'dart:async';

import 'package:flutter/material.dart';

import '../theme.dart';
import 'og_button.dart';

/// One playful step of the wait: an icon and a short line.
class CoachLoaderStep {
  const CoachLoaderStep(this.icon, this.line);

  final IconData icon;
  final String line;
}

/// The steps the loader walks through, in a loop. No exclamation marks.
const List<CoachLoaderStep> coachLoaderSteps = <CoachLoaderStep>[
  CoachLoaderStep(Icons.fitness_center, 'Setting up the machines'),
  CoachLoaderStep(Icons.build, 'Oiling the cables'),
  CoachLoaderStep(Icons.layers, 'Racking the plates'),
  CoachLoaderStep(Icons.back_hand, 'Chalking the bar'),
  CoachLoaderStep(Icons.history, 'Checking your last session'),
  CoachLoaderStep(Icons.menu_book, 'Reading your notes'),
  CoachLoaderStep(Icons.scale, 'Counting the dumbbells'),
  CoachLoaderStep(Icons.cleaning_services, 'Wiping the bench'),
  CoachLoaderStep(Icons.water_drop, 'Filling the water bottle'),
  CoachLoaderStep(Icons.edit_note, 'Writing your plan'),
];

/// The waiting card while the coach builds a session: one icon and one line
/// that change every [every] with a soft fade, in a loop. After [slowAfter] a
/// second line says that it takes longer than expected; it stays until the
/// card goes. With reduced motion the line changes without the fade. It never
/// shows a plan: it only waits.
class CoachLoader extends StatefulWidget {
  const CoachLoader({
    super.key,
    required this.title,
    this.actionLabel,
    this.onAction,
    this.every = const Duration(milliseconds: 2500),
    this.slowAfter = const Duration(seconds: 20),
    this.steps = coachLoaderSteps,
  });

  final String title;

  /// A way out (for example "Start empty now"). Null: none.
  final String? actionLabel;
  final VoidCallback? onAction;
  final Duration every;
  final Duration slowAfter;
  final List<CoachLoaderStep> steps;

  @override
  State<CoachLoader> createState() => _CoachLoaderState();
}

class _CoachLoaderState extends State<CoachLoader> {
  Timer? _tick;
  Timer? _slow;
  int _i = 0;
  bool _late = false;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(widget.every, (Timer _) {
      setState(() => _i = (_i + 1) % widget.steps.length);
    });
    _slow = Timer(widget.slowAfter, () => setState(() => _late = true));
  }

  @override
  void dispose() {
    _tick?.cancel();
    _slow?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final CoachLoaderStep step = widget.steps[_i];
    final bool still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final Widget row = Row(
      key: ValueKey<int>(_i),
      children: <Widget>[
        Container(
          width: 44,
          height: 44,
          decoration: ogBox(color: OG.done, radius: 12, offset: 2),
          child: Icon(step.icon, color: OG.ink, size: 24),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Text(step.line, key: const ValueKey<String>('loader-line'), style: OG.body(size: 17, weight: FontWeight.w600)),
        ),
      ],
    );
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: ogBox(radius: 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 3, color: OG.ink)),
              const SizedBox(width: 14),
              Expanded(child: Text(widget.title, style: OG.display(26))),
            ],
          ),
          const SizedBox(height: 16),
          AnimatedSwitcher(
            duration: still ? Duration.zero : const Duration(milliseconds: 400),
            child: row,
          ),
          if (_late) ...<Widget>[
            const SizedBox(height: 14),
            Text(
              'This takes longer than expected. Still working.',
              key: const ValueKey<String>('loader-slow'),
              style: OG.muted(),
            ),
          ],
          if (widget.actionLabel != null) ...<Widget>[
            const SizedBox(height: 18),
            OgButton(onPressed: widget.onAction, child: Text(widget.actionLabel!)),
          ],
        ],
      ),
    );
  }
}

/// The plain message when the coach did not build a session. No plan is made
/// by code (ADR-046): the person tries again or starts an empty session.
class CoachFailedCard extends StatelessWidget {
  const CoachFailedCard({
    super.key,
    required this.message,
    required this.onRetry,
    this.onEmpty,
    this.emptyLabel = 'Start an empty session',
  });

  final String message;
  final VoidCallback onRetry;

  /// The second way out. Null: the card has "Try again" only.
  final VoidCallback? onEmpty;
  final String emptyLabel;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: ogBox(radius: 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(message, key: const ValueKey<String>('coach-failed'), style: OG.body(size: 17, weight: FontWeight.w600)),
          const SizedBox(height: 18),
          OgButton(
            key: const ValueKey<String>('coach-try-again'),
            variant: OgVariant.accent,
            onPressed: onRetry,
            child: const Text('Try again'),
          ),
          if (onEmpty != null) ...<Widget>[
            const SizedBox(height: 12),
            OgButton(
              key: const ValueKey<String>('coach-start-empty'),
              onPressed: onEmpty,
              child: Text(emptyLabel),
            ),
          ],
        ],
      ),
    );
  }
}
