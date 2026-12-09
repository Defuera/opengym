import 'package:flutter/material.dart';

import '../app/deps.dart';
import '../data/upload_item.dart';
import '../entry_text.dart';
import '../models.dart';
import '../planner.dart';
import '../stores/composer_controller.dart';
import '../stores/entries_store.dart';
import '../theme.dart';
import '../widgets/attachment_strip.dart';
import '../widgets/composer_options.dart';
import '../widgets/note_box.dart';
import '../widgets/og_icon_button.dart';
import 'composer_field.dart';

const String entryOfflineNote = 'Offline. Notes need a connection to save.';

/// The form that changes an existing [entry]: the time, and the shared composer
/// ([ComposerBar]) with its photos and files (add or remove), its text and one
/// button that saves. A new note is made in the log chat, not here. A failed
/// save keeps everything typed.
class EntryFormScreen extends StatefulWidget {
  const EntryFormScreen({super.key, required this.deps, required this.entry});

  final AppDeps deps;
  final LogEntry entry;

  @override
  State<EntryFormScreen> createState() => _EntryFormScreenState();
}

class _EntryFormScreenState extends State<EntryFormScreen> {
  final ComposerController _input = ComposerController();
  TextEditingController get _text => _input.text;
  late final String _id;
  late DateTime _at;
  late final List<EntryFile> _existing;
  /// The new files as the store sends them. One object per picked file, so a retry after a failed save does not upload twice.
  final Map<UploadItem, NewEntryFile> _sent = Map<UploadItem, NewEntryFile>.identity();
  String? _pickError;

  List<NewEntryFile> get _added => <NewEntryFile>[
        for (final UploadItem u in _input.files.items) _sent.putIfAbsent(u, () => NewEntryFile(u)),
      ];

  EntriesStore get _store => widget.deps.entries;

  @override
  void initState() {
    super.initState();
    final LogEntry e = widget.entry;
    _id = e.id;
    _text.text = e.text;
    _at = DateTime.fromMillisecondsSinceEpoch(e.at);
    _existing = List<EntryFile>.of(e.files);
    _store.error = null;
  }

  @override
  void dispose() {
    _input.dispose();
    _store.error = null; // a failure of this form is not shown on the next screen
    super.dispose();
  }

  int get _fileCount => _existing.length + _input.files.items.length;

  bool get _canSave => _text.text.trim().isNotEmpty || _fileCount > 0;

  Future<void> _save() async {
    if (!_canSave) {
      return;
    }
    final bool ok = await _store.save(
      entryId: _id,
      text: _text.text,
      at: _at.millisecondsSinceEpoch,
      createdAt: widget.entry.createdAt,
      keep: <String>[for (final EntryFile f in _existing) f.id],
      added: _added,
    );
    if (ok && mounted) {
      Navigator.of(context).pop(true);
    }
  }

  /// The files the note already has, before the new ones in the composer strip.
  List<StripItem> _leading() => <StripItem>[
        for (final EntryFile f in _existing) StripItem(name: f.name, image: f.isImage && f.url != null ? NetworkImage(f.url!) : null),
      ];

  void _removeExisting(int i) => setState(() => _existing.removeAt(i));

  Future<void> _pickDate() async {
    final DateTime now = DateTime.now();
    final DateTime? d = await showDatePicker(
      context: context,
      initialDate: _at.isAfter(now) ? now : _at,
      firstDate: DateTime(2000),
      lastDate: now.isAfter(_at) ? now : _at,
    );
    if (d != null) {
      setState(() => _at = DateTime(d.year, d.month, d.day, _at.hour, _at.minute));
    }
  }

  Future<void> _pickTime() async {
    final TimeOfDay? t =
        await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_at));
    if (t != null) {
      setState(() => _at = DateTime(_at.year, _at.month, _at.day, t.hour, t.minute));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[_store, widget.deps.connection]),
      builder: (BuildContext context, Widget? child) {
        final bool online = widget.deps.connection.connected;
        final bool busy = _store.busy;
        final String err = _pickError ?? _store.error ?? '';
        final bool failed = _store.error != null;
        final int ms = _at.millisecondsSinceEpoch;
        return Scaffold(
          body: SafeArea(
            child: Column(
              children: <Widget>[
                Expanded(
                  child: ListView(
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          OgIconButton(
                            icon: Icons.chevron_left,
                            onPressed: busy ? null : () => Navigator.of(context).pop(),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text('Edit note', style: OG.display(32)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: <Widget>[
                          const Spacer(),
                          _WhenLink(
                            key: const ValueKey<String>('entry-date'),
                            label: whenLabel(ms),
                            onTap: busy ? null : _pickDate,
                          ),
                          Text(', ', style: OG.muted()),
                          _WhenLink(
                            key: const ValueKey<String>('entry-time'),
                            label: clockText(ms),
                            onTap: busy ? null : _pickTime,
                          ),
                        ],
                      ),
                      if (err.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 14),
                        NoteBox(
                          title: failed ? 'That did not work. Press send to try again.' : 'Attach',
                          message: err,
                        ),
                      ],
                      if (busy) ...<Widget>[
                        const SizedBox(height: 14),
                        Row(
                          children: <Widget>[
                            const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 3),
                            ),
                            const SizedBox(width: 12),
                            Text(_store.progress ?? 'Saving…',
                                key: const ValueKey<String>('entry-progress'), style: OG.muted()),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                ListenableBuilder(
                  listenable: Listenable.merge(<Listenable>[_text, _input.files]),
                  builder: (BuildContext context, Widget? child) => ComposerField(
                    deps: widget.deps,
                    controller: _input,
                    options: ComposerOptions(
                      // The note has no send countdown: "send" saves the edit, and a recording only lands in the field.
                      autoSend: false,
                      sendLabel: 'Save',
                      maxLength: entryMaxText,
                      maxFiles: entryMaxFiles,
                      noun: 'note',
                      hint: _fileCount > 0 ? 'Add a comment: "dinner"' : 'A meal, how you feel, anything.',
                    ),
                    sending: busy,
                    offlineNote: online ? null : entryOfflineNote,
                    leading: _leading(),
                    onRemoveLeading: busy ? null : _removeExisting,
                    disabled: busy,
                    onError: (String? e) => setState(() => _pickError = e),
                    onSend: _save,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The day or the clock time of the note, as a quiet link that opens a picker.
class _WhenLink extends StatelessWidget {
  const _WhenLink({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Text(
          label,
          style: OG.muted(weight: FontWeight.w700).copyWith(decoration: TextDecoration.underline),
        ),
      ),
    );
  }
}
