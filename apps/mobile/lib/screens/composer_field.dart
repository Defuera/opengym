import 'package:flutter/material.dart';

import '../app/deps.dart';
import '../data/upload_item.dart';
import '../stores/auto_send.dart';
import '../stores/composer_controller.dart';
import '../stores/voice_controller.dart';
import '../theme.dart';
import '../widgets/attachment_strip.dart';
import '../widgets/composer_bar.dart';
import '../widgets/composer_options.dart';
import 'attach_flow.dart';

/// THE input for free words (the owner's rule, 2026-11-27 and 2026-12-09): the
/// shared [ComposerBar] with the voice recorder, the camera, the library, the
/// file picker and the strip of what is attached, wired once. A screen gives it
/// a [ComposerController] and [ComposerOptions] and reads the text and the files
/// from the controller. It never creates its own recorder or picker code.
///
/// Where [options] has `send` false, the screen has its own action button and
/// the transcript of a recording only lands in the field. Where `send` and
/// `autoSend` are true, the countdown of ADR-050 sends by itself through [onSend].
class ComposerField extends StatefulWidget {
  const ComposerField({
    super.key,
    required this.deps,
    required this.controller,
    this.options = const ComposerOptions(),
    this.onSend,
    this.sending = false,
    this.leading = const <StripItem>[],
    this.onRemoveLeading,
    this.quietNote,
    this.offlineNote,
    this.attachOff = false,
    this.onError,
    this.disabled = false,
  });

  final AppDeps deps;
  final ComposerController controller;
  final ComposerOptions options;

  /// The send button (and the end of the countdown). Used only when `options.send` is true.
  final VoidCallback? onSend;
  final bool sending;

  /// Files the thing already holds (saved photos of a comment, files of a note). They show before the new ones and count against `maxFiles`.
  final List<StripItem> leading;
  final ValueChanged<int>? onRemoveLeading;
  final String? quietNote;
  final String? offlineNote;

  /// True: the "+" and the camera show but do not work (a file needs the link).
  final bool attachOff;

  /// Gets the line for a pick that failed or did not fit; null clears it. Without it the field shows the line itself.
  final ValueChanged<String?>? onError;

  /// True: nothing in the strip can be removed (a save is running).
  final bool disabled;

  @override
  State<ComposerField> createState() => _ComposerFieldState();
}

class _ComposerFieldState extends State<ComposerField> {
  late final VoiceController _voice;
  late final AutoSend _auto;
  String? _error;

  ComposerController get _c => widget.controller;
  ComposerOptions get _o => widget.options;
  bool get _autoOn => _o.send && _o.autoSend && widget.onSend != null;

  @override
  void initState() {
    super.initState();
    _auto = AutoSend(onFire: _fire, cancelOn: <Listenable>[_c.text, _c.focus]);
    _voice = VoiceController(
      recorder: widget.deps.voice,
      transcribe: widget.deps.coach.transcribeVoice,
      onText: _putVoiceText,
      onDiscard: widget.deps.coach.discardVoice,
      onStart: _auto.cancel,
    );
  }

  @override
  void dispose() {
    _auto.dispose();
    _voice.dispose();
    super.dispose();
  }

  void _fire() => widget.onSend?.call();

  void _send() {
    _auto.cancel();
    widget.onSend?.call();
  }

  /// The text of a recording goes into the field, after a space when the field
  /// holds text. With the countdown on, the 2-second countdown starts (ADR-050).
  /// With it off the person checks the text and presses the screen's own button.
  void _putVoiceText(String heard) {
    final String have = _c.text.text.trimRight();
    final String joined = have.isEmpty ? heard : '$have $heard';
    _c.text.value = TextEditingValue(text: joined, selection: TextSelection.collapsed(offset: joined.length));
    if (_autoOn) {
      _auto.start();
    }
  }

  /// Edit: the countdown stops, the field takes focus and the keyboard opens, cursor at the end.
  void _edit() {
    _auto.cancel();
    _c.text.selection = TextSelection.collapsed(offset: _c.text.text.length);
    _c.focus.requestFocus();
  }

  void _setError(String? e) {
    final ValueChanged<String?>? cb = widget.onError;
    if (cb != null) {
      cb(e);
    } else if (mounted) {
      setState(() => _error = e);
    }
  }

  void _addPicked(UploadItem item) {
    _auto.cancel();
    if (_o.imagesOnly && !item.mime.startsWith('image/')) {
      _error = 'A ${_o.noun} holds photos only.';
      return;
    }
    if (widget.leading.length + _c.files.items.length >= _o.maxFiles || !_c.files.add(item)) {
      _error = 'A ${_o.noun} holds up to ${_o.maxFiles} ${_o.imagesOnly ? 'photos' : 'files'}.';
    }
  }

  /// Runs a picker. [_addPicked] may set [_error] for a pick that did not fit; a failed picker returns its own line.
  Future<void> _pick(Future<String?> Function() run) async {
    _auto.cancel();
    _error = null;
    final String? e = await run();
    _setError(e ?? _error);
  }

  Future<void> _attach() => _pick(() => runAttachFlow(context, widget.deps.pickers, _addPicked, includeCamera: false));

  Future<void> _camera() => _pick(() => runCameraFlow(widget.deps.pickers, _addPicked));

  List<StripItem> _strip() => <StripItem>[...widget.leading, ...stripItems(_c.files.items)];

  void _remove(int i) {
    _auto.cancel();
    if (i < widget.leading.length) {
      widget.onRemoveLeading?.call(i);
    } else {
      _c.files.removeAt(i - widget.leading.length);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[_voice, _auto, _c.files]),
      builder: (BuildContext context, Widget? child) {
        final ComposerOptions o = _o;
        final String? err = widget.onError == null ? _error : null;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (err != null && err.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(err, key: const ValueKey<String>('composer-error'), style: OG.body(size: 15, weight: FontWeight.w600)),
              ),
            ComposerBar(
              hint: o.hint,
              controller: _c.text,
              focusNode: _c.focus,
              maxLength: o.maxLength,
              minLines: o.minLines,
              maxLines: o.maxLines,
              quietNote: widget.quietNote,
              offlineNote: widget.offlineNote,
              attachOff: widget.attachOff,
              attachments: _strip(),
              onRemoveAttachment: widget.disabled ? null : _remove,
              onAttach: o.attach ? _attach : null,
              onCamera: o.camera ? _camera : null,
              onSend: o.send ? _send : null,
              sending: widget.sending,
              sendLabel: o.sendLabel,
              sendWhenEmpty: o.sendWhenEmpty,
              // The one real block: a recording is being read.
              onMic: o.voice && !_voice.transcribing ? _voice.start : null,
              recording: _voice.recording,
              recordSeconds: _voice.seconds,
              recordLevels: _voice.levels,
              onCancelRecording: _voice.cancel,
              onStopRecording: _voice.stopAndTranscribe,
              transcribing: _voice.transcribing,
              voiceNote: _voice.note,
              onRetryVoice: _voice.canRetry ? _voice.retry : null,
              onDiscardVoice: (_voice.canRetry || _voice.transcribing) ? _voice.cancel : null,
              countdown: _auto.progress,
              onEdit: _edit,
            ),
          ],
        );
      },
    );
  }
}
