import 'package:flutter/material.dart';

import '../app/deps.dart';
import '../planner.dart';
import '../theme.dart';
import '../widgets/cta_button.dart';
import '../stores/composer_controller.dart';
import '../widgets/composer_options.dart';
import '../widgets/og_button.dart';
import '../widgets/og_icon_button.dart';
import 'composer_field.dart';
import 'session_recap_screen.dart';

/// The form of a time/distance activity (ADR-018): the activity name and one
/// text, "What did you do?". Nothing else. "Log" saves the session at once
/// with the text as its note and opens its recap; the server reads the text
/// into minutes, distance and exercises and the recap updates by itself.
/// It is reached only from the Start tab, when the coach answers a start
/// request with a time/distance activity. The Log tab opens the log chat.
class ActivityLogForm extends StatefulWidget {
  const ActivityLogForm({super.key, required this.deps, required this.activity});

  final AppDeps deps;

  /// The activity name (from the log or typed), at most 40 characters.
  final String activity;

  @override
  State<ActivityLogForm> createState() => _ActivityLogFormState();
}

class _ActivityLogFormState extends State<ActivityLogForm> {
  final ComposerController _input = ComposerController();
  bool _busy = false;
  String? _error;

  TextEditingController get _text => _input.text;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  /// Photos and files upload first (they need the link); the text itself never waits. A failed upload keeps everything typed.
  Future<void> _log() async {
    if (_busy) {
      return;
    }
    List<String> ids = const <String>[];
    if (_input.files.items.isNotEmpty) {
      setState(() {
        _busy = true;
        _error = null;
      });
      try {
        ids = await _input.uploadAll(widget.deps.client, widget.deps.coach);
      } catch (_) {
        if (mounted) {
          setState(() {
            _busy = false;
            _error = 'Could not upload the files. Try again, or remove them.';
          });
        }
        return;
      }
      if (!mounted) {
        return;
      }
    }
    final String? id = widget.deps.store.logText(widget.activity, _text.text, fileIds: ids);
    if (id == null) {
      setState(() => _busy = false);
      return;
    }
    final NavigatorState nav = Navigator.of(context);
    nav.popUntil((Route<dynamic> r) => r.isFirst);
    nav.push(MaterialPageRoute<void>(
      builder: (BuildContext c) => SessionRecapScreen(deps: widget.deps, sessionId: id),
    ));
  }

  @override
  Widget build(BuildContext context) {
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
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          widget.activity,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: OG.display(32),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Text('What did you do?', style: OG.muted(size: 14, weight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  // The same composer as the chat. "Log" is the action, so there is no send button and a recording only lands in the field.
                  ListenableBuilder(
                    listenable: widget.deps.connection,
                    builder: (BuildContext context, Widget? child) {
                      final bool online = widget.deps.connection.connected;
                      return ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: ComposerField(
                          key: const ValueKey<String>('log-text'),
                          deps: widget.deps,
                          controller: _input,
                          disabled: _busy,
                          options: const ComposerOptions.field(maxLength: maxLogTextLength, noun: 'log', hint: '45 min, 8 km, easy pace', minLines: 4, maxLines: 10),
                          attachOff: !online,
                          quietNote: online ? null : 'Offline. The text is saved now. Photos and files need a connection.',
                        ),
                      );
                    },
                  ),
                  if (_error != null) ...<Widget>[
                    const SizedBox(height: 8),
                    Text(_error!, key: const ValueKey<String>('log-error'), style: OG.body(size: 15, weight: FontWeight.w600)),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
              child: ValueListenableBuilder<TextEditingValue>(
                valueListenable: _text,
                builder: (BuildContext context, TextEditingValue v, Widget? child) {
                  return CtaButton(
                    label: 'Log',
                    icon: Icons.check,
                    variant: OgVariant.accent,
                    onPressed: v.text.trim().isEmpty || _busy ? null : _log,
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
