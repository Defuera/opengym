import 'dart:async';

import 'package:flutter/material.dart';

import '../app/deps.dart';
import '../data/convex_types.dart';
import '../data/upload_item.dart';
import '../models.dart';
import '../store.dart';
import '../stores/composer_controller.dart';
import '../theme.dart';
import '../widgets/attachment_strip.dart';
import '../widgets/choice_sheet.dart';
import '../widgets/composer_options.dart';
import '../widgets/og_sheet.dart';
import 'chat_file_thumb.dart';
import 'composer_field.dart';

const String commentOfflineNote = 'Offline. The text is saved now. Photos need a connection.';
const String commentUploadFailed = 'Could not upload the photos. Try again, or remove them.';

/// What the comment sheet gives back: the new text (trimmed, may be empty),
/// the ids of the photos that stay (saved ones first, then the new ones, which
/// are uploaded already) and the ids of saved photos the person took away.
class CommentEdit {
  const CommentEdit({required this.text, required this.fileIds, required this.removedIds});

  final String text;
  final List<String> fileIds;
  final List<String> removedIds;
}

/// The sheet of the comment on an exercise (ADR-043). It is the same
/// composer as the chat ([ComposerBar]): text, camera, library, the "+" menu
/// and voice, whose text goes into the field. Returns null when the person
/// closes it, else a [CommentEdit].
Future<CommentEdit?> showCommentSheet(
  BuildContext context,
  AppDeps deps, {
  required String? text,
  required List<String> fileIds,
}) {
  return showOgSheet<CommentEdit>(
    context,
    (BuildContext c) => CommentSheetBody(deps: deps, text: text, fileIds: fileIds),
    title: 'Comment',
    scroll: false,
  );
}

class CommentSheetBody extends StatefulWidget {
  const CommentSheetBody({super.key, required this.deps, required this.text, required this.fileIds});

  final AppDeps deps;
  final String? text;
  final List<String> fileIds;

  @override
  State<CommentSheetBody> createState() => _CommentSheetBodyState();
}

class _CommentSheetBodyState extends State<CommentSheetBody> {
  late final ComposerController _input = ComposerController(initialText: widget.text);
  late final List<String> _saved = List<String>.of(widget.fileIds);
  final Map<String, ImageProvider> _remote = <String, ImageProvider>{};
  final List<String> _taken = <String>[];
  late final bool _hadComment = (widget.text ?? '').trim().isNotEmpty || widget.fileIds.isNotEmpty;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    for (final String id in _saved) {
      if (widget.deps.coach.localFile(id) == null) {
        _lookUp(id);
      }
    }
  }

  /// A saved photo this phone does not hold shows from its address on the server.
  Future<void> _lookUp(String id) async {
    final FileLink? l = await widget.deps.coach.fileLink(id);
    final String? url = l?.url;
    if (mounted && l != null && url != null && l.meta.kind == 'image') {
      setState(() => _remote[id] = NetworkImage(url));
    }
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  int get _count => _saved.length + _input.files.items.length;

  List<StripItem> _savedStrip() => <StripItem>[
        for (final String id in _saved) StripItem(name: 'Photo', image: _savedImage(id)),
      ];

  ImageProvider? _savedImage(String id) {
    final UploadItem? local = widget.deps.coach.localFile(id);
    return local != null ? imageForUpload(local) : _remote[id];
  }

  /// A saved photo asks first (the delete rule); a photo of the unsent draft goes without a question (the field removes it).
  Future<void> _removeSaved(int i) async {
    final bool ok = await confirmDelete(context, title: 'Remove this photo?', label: 'Remove photo');
    if (ok && mounted) {
      setState(() => _taken.add(_saved.removeAt(i)));
    }
  }

  Future<void> _save() async {
    if (_busy) {
      return;
    }
    final String text = _input.text.text.trim();
    if (text.isEmpty && _count == 0) {
      // Nothing is left: the saved comment goes, after a question.
      if (_hadComment) {
        final bool ok = await confirmDelete(context, title: 'Remove this comment?', label: 'Remove comment');
        if (!ok || !mounted) {
          return;
        }
      }
      _done(text, const <String>[]);
      return;
    }
    // The text never waits for the network. Only new photos do: they upload first.
    final List<String> ids = List<String>.of(_saved);
    if (_input.files.items.isNotEmpty) {
      setState(() {
        _busy = true;
        _error = null;
      });
      try {
        ids.addAll(await _input.uploadAll(widget.deps.client, widget.deps.coach));
      } catch (_) {
        if (mounted) {
          setState(() {
            _busy = false;
            _error = commentUploadFailed;
          });
        }
        return;
      }
    }
    _done(text, ids);
  }

  void _done(String text, List<String> ids) {
    FocusManager.instance.primaryFocus?.unfocus(); // the keyboard closes with the sheet
    Navigator.of(context).pop(CommentEdit(text: text, fileIds: ids, removedIds: List<String>.of(_taken)));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.deps.connection,
      builder: (BuildContext context, Widget? child) {
        final bool online = widget.deps.connection.connected;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text('How did it go?', key: const ValueKey<String>('comment-question'), style: OG.muted(size: 15, weight: FontWeight.w600)),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(_error!, key: const ValueKey<String>('comment-error'), style: OG.body(size: 15, weight: FontWeight.w600)),
              ),
            ComposerField(
              deps: widget.deps,
              controller: _input,
              options: ComposerOptions(
                hint: 'For example: I feel my shoulder a bit',
                maxLength: maxExerciseComment,
                imagesOnly: true,
                maxFiles: maxCommentFiles,
                noun: 'comment',
                sendLabel: 'Save',
                sendWhenEmpty: _hadComment,
              ),
              onSend: _save,
              sending: _busy,
              // The text, the mic and Save never switch off for the link; only new photos need it (ADR-043).
              quietNote: online ? null : commentOfflineNote,
              attachOff: !online,
              leading: _savedStrip(),
              onRemoveLeading: _busy ? null : _removeSaved,
              disabled: _busy,
              onError: (String? e) => setState(() => _error = e),
            ),
          ],
        );
      },
    );
  }
}

/// Opens the comment sheet for the open exercise and saves what comes back.
/// The text and the photo ids go into the open session in one write (the
/// outbox path of ADR-003); a saved photo the person took away is removed
/// from the server afterwards, and a failure there leaves only an unused file.
Future<void> editExerciseComment(BuildContext context, AppDeps deps, AppStore store, Exercise ex) async {
  final CommentEdit? r = await showCommentSheet(context, deps, text: ex.comment, fileIds: ex.commentFileIds);
  if (r == null) {
    return;
  }
  store.setComment(r.text, r.fileIds);
  for (final String id in r.removedIds) {
    unawaited(deps.client.removeFile(id).catchError((Object _) {}));
  }
}
