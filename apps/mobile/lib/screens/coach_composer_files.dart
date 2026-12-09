import 'package:flutter/foundation.dart';

import '../data/upload_item.dart';
import '../stores/coach_store.dart';
import '../stores/composer_controller.dart';

/// The files of the next chat message, kept by the [CoachStore] (its outbox
/// keeps them by path), shown to the shared composer as its files.
class CoachComposerFiles implements ComposerFiles {
  CoachComposerFiles(this._coach);

  final CoachStore _coach;

  @override
  List<UploadItem> get items => _coach.attachments;

  @override
  bool add(UploadItem item) => _coach.addAttachment(item);

  @override
  void removeAt(int index) => _coach.removeAttachment(index);

  /// The store clears them when the message is sent.
  @override
  void clear() {}

  @override
  void addListener(VoidCallback listener) => _coach.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => _coach.removeListener(listener);
}
