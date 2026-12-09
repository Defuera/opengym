/// What one use of the shared composer ([ComposerBar]) offers. Plain values, no
/// behaviour: every use of the composer in the app is one of these. The
/// connected wrapper (`lib/screens/composer_field.dart`) wires voice, pickers
/// and uploads from it; the gallery shows each combination.
///
/// The owner's rule (2026-11-27, confirmed 2026-12-09): every place where the
/// person writes free words has text, voice, photos and files. A screen turns a
/// part off only with a reason that is written in ADR-043.
class ComposerOptions {
  const ComposerOptions({
    this.voice = true,
    this.camera = true,
    this.attach = true,
    this.imagesOnly = false,
    this.send = true,
    this.autoSend = true,
    this.sendLabel = 'Send',
    this.sendWhenEmpty = false,
    this.maxFiles = 10,
    this.noun = 'message',
    this.maxLength,
    this.hint = 'Message',
    this.minLines = 1,
    this.maxLines = 5,
  });

  /// The chat: text, voice with the send countdown (ADR-050), camera, "+".
  const ComposerOptions.chat({this.maxFiles = 10, this.hint = 'Message'})
      : voice = true,
        camera = true,
        attach = true,
        imagesOnly = false,
        send = true,
        autoSend = true,
        sendLabel = 'Send',
        sendWhenEmpty = false,
        noun = 'message',
        maxLength = null,
        minLines = 1,
        maxLines = 5;

  /// A field whose action is a button of the screen ("Start", "Log", "Rebuild").
  /// There is no send button, and a voice transcript only lands in the field:
  /// the countdown is off, so a recording never starts or saves by itself.
  const ComposerOptions.field({
    this.maxFiles = 10,
    this.noun = 'request',
    this.maxLength,
    this.hint = '',
    this.minLines = 2,
    this.maxLines = 6,
  })  : voice = true,
        camera = true,
        attach = true,
        imagesOnly = false,
        send = false,
        autoSend = false,
        sendLabel = 'Send',
        sendWhenEmpty = false;

  /// Voice on, nothing to attach (a short rule or note that has no file to go to).
  const ComposerOptions.textAndVoice({this.maxLength, this.hint = '', this.minLines = 2, this.maxLines = 4})
      : voice = true,
        camera = false,
        attach = false,
        imagesOnly = false,
        send = false,
        autoSend = false,
        sendLabel = 'Send',
        sendWhenEmpty = false,
        maxFiles = 0,
        noun = 'text';

  /// The mic button and the recording bar.
  final bool voice;

  /// The camera button (one tap).
  final bool camera;

  /// The "+" button: photo library and files.
  final bool attach;

  /// True: only photos are taken (a comment on an exercise).
  final bool imagesOnly;

  /// True: the composer has its own send button. False: the screen has the action button.
  final bool send;

  /// True: a voice transcript starts the 2-second send countdown (ADR-050). Only
  /// where "send" is harmless to repeat (the chat). Needs [send].
  final bool autoSend;

  /// What a screen reader says for the send button ("Save" where send saves).
  final String sendLabel;

  /// True: send works with an empty field and nothing attached.
  final bool sendWhenEmpty;

  /// The most files one use holds.
  final int maxFiles;

  /// "message", "note", "comment": names the thing in "A message holds up to 10 files."
  final String noun;
  final int? maxLength;
  final String hint;
  final int minLines;
  final int maxLines;

  /// The same options with some values changed (the gallery uses this for its knobs).
  ComposerOptions copyWith({
    bool? voice,
    bool? camera,
    bool? attach,
    bool? imagesOnly,
    bool? send,
    bool? autoSend,
    String? sendLabel,
    bool? sendWhenEmpty,
    int? maxFiles,
    String? noun,
    int? maxLength,
    String? hint,
    int? minLines,
    int? maxLines,
  }) {
    return ComposerOptions(
      voice: voice ?? this.voice,
      camera: camera ?? this.camera,
      attach: attach ?? this.attach,
      imagesOnly: imagesOnly ?? this.imagesOnly,
      send: send ?? this.send,
      autoSend: autoSend ?? this.autoSend,
      sendLabel: sendLabel ?? this.sendLabel,
      sendWhenEmpty: sendWhenEmpty ?? this.sendWhenEmpty,
      maxFiles: maxFiles ?? this.maxFiles,
      noun: noun ?? this.noun,
      maxLength: maxLength ?? this.maxLength,
      hint: hint ?? this.hint,
      minLines: minLines ?? this.minLines,
      maxLines: maxLines ?? this.maxLines,
    );
  }
}
