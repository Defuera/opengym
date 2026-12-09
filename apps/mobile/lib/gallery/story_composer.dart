import 'package:flutter/material.dart';

import '../theme.dart';
import '../widgets/attachment_strip.dart';
import '../widgets/composer_bar.dart';
import '../widgets/composer_options.dart';

/// The configuration of the one shared composer, as the app uses it. Every row
/// of the gallery draws the same [ComposerBar] from a [ComposerOptions] value.
/// Tap the mic to see what a transcript does on that configuration: with a send
/// button and the countdown on, the Edit ring fills; otherwise the text only
/// lands in the field.
const List<(String, ComposerOptions)> composerPresets = <(String, ComposerOptions)>[
  ('Chat (send, countdown)', ComposerOptions.chat()),
  ('Comment (images only, Save)', ComposerOptions(imagesOnly: true, noun: 'comment', sendLabel: 'Save', hint: 'For example: I feel my shoulder a bit')),
  ('Start note (no send, no countdown)', ComposerOptions.field(maxLength: 2000, hint: 'Short on time, go easy, left hand is sore…')),
  ('Log text (no send, no countdown)', ComposerOptions.field(noun: 'log', hint: '45 min, 8 km, easy pace', minLines: 4, maxLines: 10)),
  ('Plan feedback (no send, no countdown)', ComposerOptions.field(maxLength: 1000, hint: 'Change something? For example: no water bottles')),
  ('Voice only (a short rule, a session note)', ComposerOptions.textAndVoice(maxLength: 120, hint: 'Leg extension machine')),
];

/// One preset, drawn from the shared composer with pretend callbacks.
class ComposerPresetDemo extends StatefulWidget {
  const ComposerPresetDemo({super.key, required this.options});

  final ComposerOptions options;

  @override
  State<ComposerPresetDemo> createState() => _ComposerPresetDemoState();
}

class _ComposerPresetDemoState extends State<ComposerPresetDemo> {
  final TextEditingController _c = TextEditingController();
  final List<String> _files = <String>[];
  bool _counting = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _speak() {
    _c.text = 'I did three sets of squats';
    setState(() => _counting = widget.options.send && widget.options.autoSend);
  }

  void _add() => setState(() {
        if (_files.length < widget.options.maxFiles) {
          _files.add('photo ${_files.length + 1}.jpg');
        }
      });

  @override
  Widget build(BuildContext context) {
    final ComposerOptions o = widget.options;
    return ComposerBar(
      controller: _c,
      hint: o.hint,
      maxLength: o.maxLength,
      minLines: o.minLines,
      maxLines: o.maxLines,
      attachments: <StripItem>[for (final String f in _files) StripItem(name: f)],
      onRemoveAttachment: (int i) => setState(() => _files.removeAt(i)),
      onAttach: o.attach ? _add : null,
      onCamera: o.camera ? _add : null,
      onMic: o.voice ? _speak : null,
      onSend: o.send ? () => setState(() => _counting = false) : null,
      sendLabel: o.sendLabel,
      sendWhenEmpty: o.sendWhenEmpty,
      countdown: _counting ? 0.5 : null,
      onEdit: () => setState(() => _counting = false),
    );
  }
}

/// The knobs: one switch per part of [ComposerOptions]. Every combination renders from the same widget.
class ComposerKnobsDemo extends StatefulWidget {
  const ComposerKnobsDemo({super.key});

  @override
  State<ComposerKnobsDemo> createState() => _ComposerKnobsDemoState();
}

class _ComposerKnobsDemoState extends State<ComposerKnobsDemo> {
  ComposerOptions _o = const ComposerOptions();
  int _gen = 0;

  Widget _knob(String label, bool value, ComposerOptions Function(bool) change) {
    return SwitchListTile(
      dense: true,
      title: Text(label, style: OG.body(size: 15)),
      value: value,
      onChanged: (bool v) => setState(() {
        _o = change(v);
        _gen++;
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _knob('Voice', _o.voice, (bool v) => _o.copyWith(voice: v)),
        _knob('Camera', _o.camera, (bool v) => _o.copyWith(camera: v)),
        _knob('"+" (library and files)', _o.attach, (bool v) => _o.copyWith(attach: v)),
        _knob('Images only', _o.imagesOnly, (bool v) => _o.copyWith(imagesOnly: v)),
        _knob('Send button', _o.send, (bool v) => _o.copyWith(send: v)),
        _knob('Send countdown after voice', _o.autoSend, (bool v) => _o.copyWith(autoSend: v)),
        const SizedBox(height: 8),
        ComposerPresetDemo(key: ValueKey<int>(_gen), options: _o),
      ],
    );
  }
}

/// Every preset in a column, each with its name.
Widget composerPresetsStory(BuildContext context) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      for (final (String name, ComposerOptions o) in composerPresets) ...<Widget>[
        Text(name, style: OG.muted(size: 14, weight: FontWeight.w600)),
        const SizedBox(height: 6),
        ComposerPresetDemo(options: o),
        const SizedBox(height: 18),
      ],
    ],
  );
}
