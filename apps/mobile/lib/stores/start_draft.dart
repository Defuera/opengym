import 'package:flutter/widgets.dart';

import 'composer_controller.dart';

/// The steps of the Start tab: the list of types, the "Other" form, the details.
enum StartStep { types, other, details }

/// What the Start tab holds between tab switches: the step, the chosen type,
/// the note for today and the text typed under "Other". Owned by the plus
/// sheet; the Start tab only reads it.
class StartDraft extends ChangeNotifier {
  /// The optional note for today (max 2000).
  /// Its photos and files wait in [noteInput] and go with the request.
  final ComposerController noteInput = ComposerController();
  TextEditingController get note => noteInput.text;

  /// What the user wants to do, typed under "Other" (max 2000), with its files.
  final ComposerController otherInput = ComposerController();
  TextEditingController get otherText => otherInput.text;
  StartStep _step = StartStep.types;
  String _type = '';

  StartStep get step => _step;

  /// The type of step 2 (a name from the log).
  String get type => _type;

  void openOther() {
    _step = StartStep.other;
    notifyListeners();
  }

  /// Step 2 for [name], a type with sets.
  void pick(String name) {
    _type = name;
    _step = StartStep.details;
    notifyListeners();
  }

  /// Back to the list of types. Typed values stay.
  void back() {
    _step = StartStep.types;
    notifyListeners();
  }

  @override
  void dispose() {
    noteInput.dispose();
    otherInput.dispose();
    super.dispose();
  }
}
