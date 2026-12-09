import 'package:flutter/widgets.dart';

import '../data/convex_client.dart';
import '../data/upload_item.dart';
import '../planner.dart';
import 'coach_store.dart';

/// The files that wait next to the text of a composer. [LocalComposerFiles] is
/// the usual one; the chat gives one that reads its message store.
abstract class ComposerFiles implements Listenable {
  List<UploadItem> get items;

  /// Adds a file. False when it was not taken (the store is full).
  bool add(UploadItem item);
  void removeAt(int index);
  void clear();
}

class LocalComposerFiles extends ChangeNotifier implements ComposerFiles {
  @override
  final List<UploadItem> items = <UploadItem>[];

  @override
  bool add(UploadItem item) {
    items.add(item);
    notifyListeners();
    return true;
  }

  @override
  void removeAt(int index) {
    if (index >= 0 && index < items.length) {
      items.removeAt(index);
      notifyListeners();
    }
  }

  @override
  void clear() {
    if (items.isNotEmpty) {
      items.clear();
      notifyListeners();
    }
  }
}

/// The text, the focus and the files of one use of [ComposerField]. A screen
/// that already owns a text controller or a focus node passes them in.
class ComposerController {
  ComposerController({TextEditingController? text, FocusNode? focus, ComposerFiles? files, String? initialText})
      : text = text ?? TextEditingController(text: initialText),
        focus = focus ?? FocusNode(),
        files = files ?? LocalComposerFiles(),
        _ownsText = text == null,
        _ownsFocus = focus == null,
        _ownsFiles = files == null;

  final TextEditingController text;
  final FocusNode focus;
  final ComposerFiles files;
  final bool _ownsText;
  final bool _ownsFocus;
  final bool _ownsFiles;
  final Map<UploadItem, String> _ids = Map<UploadItem, String>.identity();

  /// Uploads the waiting files and returns their ids, in order. A retry after a
  /// failure reuses the ids, so a file that went up is not sent twice. Throws
  /// when an upload fails (nothing is half-sent: the caller keeps the files).
  Future<List<String>> uploadAll(ConvexClient client, CoachStore coach) async {
    final List<String> ids = <String>[];
    for (final UploadItem u in List<UploadItem>.of(files.items)) {
      final String id = _ids.putIfAbsent(u, newId);
      await client.uploadFile(fileId: id, name: u.name, mime: u.mime, bytes: await u.read());
      coach.rememberFile(id, u);
      ids.add(id);
    }
    return ids;
  }

  /// Empties the text and the files after a send.
  void clear() {
    text.clear();
    files.clear();
  }

  void dispose() {
    if (_ownsText) {
      text.dispose();
    }
    if (_ownsFocus) {
      focus.dispose();
    }
    if (_ownsFiles && files is ChangeNotifier) {
      (files as ChangeNotifier).dispose();
    }
  }
}
