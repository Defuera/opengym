import 'package:flutter/material.dart';

import '../app/deps.dart';
import '../data/upload_item.dart';
import '../planner.dart';
import '../stores/auto_send.dart';
import '../stores/voice_controller.dart';
import '../theme.dart';
import '../widgets/attachment_strip.dart';
import '../widgets/composer_bar.dart';
import 'attach_flow.dart';
import 'chat_file_thumb.dart';

/// The most photos a description takes (the server takes 4).
const int maxDescribePhotos = 4;

const String describeHint = 'Describe what you do: the equipment, how you start, how you move.';

/// The step "describe what you do" (ADR-048). It is the same composer as the
/// chat ([ComposerBar]): text, photos and voice, whose text goes into the
/// field. New photos upload when the person sends. [onSend] gets the words
/// and the ids of the uploaded photos.
class ExerciseDescribe extends StatefulWidget {
  const ExerciseDescribe({super.key, required this.deps, required this.onSend, this.initialText = ''});

  final AppDeps deps;
  final String initialText;
  final void Function(String words, List<String> fileIds) onSend;

  @override
  State<ExerciseDescribe> createState() => _ExerciseDescribeState();
}

class _ExerciseDescribeState extends State<ExerciseDescribe> {
  late final TextEditingController _text = TextEditingController(text: widget.initialText);
  final FocusNode _focus = FocusNode();
  late final VoiceController _voice;
  late final AutoSend _auto = AutoSend(onFire: _send, cancelOn: <Listenable>[_text, _focus]);
  final List<UploadItem> _added = <UploadItem>[];
  final Map<UploadItem, String> _uploaded = Map<UploadItem, String>.identity();
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _voice = VoiceController(
      recorder: widget.deps.voice,
      transcribe: widget.deps.coach.transcribeVoice,
      onText: _putVoiceText,
      onDiscard: widget.deps.coach.discardVoice,
      onStart: _auto.cancel,
    );
  }

  void _putVoiceText(String heard) {
    final String have = _text.text.trimRight();
    final String joined = have.isEmpty ? heard : '$have $heard';
    _text.value = TextEditingValue(text: joined, selection: TextSelection.collapsed(offset: joined.length));
    _auto.start(); // a 2-second countdown, then it sends by itself unless the person taps Edit (ADR-050)
  }

  /// Edit: the countdown stops, the field takes focus and the keyboard opens, cursor at the end.
  void _edit() {
    _auto.cancel();
    _text.selection = TextSelection.collapsed(offset: _text.text.length);
    _focus.requestFocus();
  }

  @override
  void dispose() {
    _auto.dispose();
    _voice.dispose();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _addPicked(UploadItem item) {
    _auto.cancel();
    if (!item.mime.startsWith('image/')) {
      _error = 'Add photos only.';
    } else if (_added.length >= maxDescribePhotos) {
      _error = 'Up to $maxDescribePhotos photos.';
    } else {
      _added.add(item);
    }
  }

  Future<void> _attach() async {
    _auto.cancel();
    _error = null;
    final String? e = await runAttachFlow(context, widget.deps.pickers, _addPicked, includeCamera: false);
    if (mounted) {
      setState(() => _error = e ?? _error);
    }
  }

  Future<void> _camera() async {
    _auto.cancel();
    _error = null;
    final String? e = await runCameraFlow(widget.deps.pickers, _addPicked);
    if (mounted) {
      setState(() => _error = e ?? _error);
    }
  }

  Future<void> _send() async {
    _auto.cancel();
    final String words = _text.text.trim();
    if (_busy || words.isEmpty) {
      return;
    }
    final List<String> ids = <String>[];
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      for (final UploadItem u in _added) {
        final String id = _uploaded.putIfAbsent(u, newId);
        await widget.deps.client.uploadFile(fileId: id, name: u.name, mime: u.mime, bytes: await u.read());
        widget.deps.coach.rememberFile(id, u);
        ids.add(id);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Could not upload the photos. Try again, or remove them.';
        });
      }
      return;
    }
    if (!mounted) {
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _busy = false);
    widget.onSend(words, ids);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[_voice, _auto, widget.deps.connection]),
      builder: (BuildContext context, Widget? child) {
        final bool online = widget.deps.connection.connected;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(describeHint, key: const ValueKey<String>('describe-hint'), style: OG.muted(size: 15, weight: FontWeight.w600)),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(_error!, key: const ValueKey<String>('describe-error'), style: OG.body(size: 15, weight: FontWeight.w600)),
              ),
            ComposerBar(
              hint: 'For example: seated machine, I pull the bar to my chest',
              controller: _text,
              focusNode: _focus,
              maxLength: 2000,
              quietNote: online ? null : 'Offline. The coach is asked when the link is back. Photos need a connection.',
              attachOff: !online,
              attachments: <StripItem>[for (final UploadItem u in _added) StripItem(name: u.name, image: imageForUpload(u))],
              onRemoveAttachment: _busy ? null : (int i) {
                _auto.cancel();
                setState(() => _added.removeAt(i));
              },
              onAttach: _attach,
              onCamera: _camera,
              onSend: _send,
              sending: _busy,
              sendLabel: 'Send',
              onMic: _voice.transcribing ? null : _voice.start,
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
