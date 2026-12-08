import 'package:flutter/material.dart';

import '../app/deps.dart';
import '../models.dart';
import '../entry_category.dart';
import '../data/outbox.dart' show ChatDelivery;
import '../data/upload_item.dart';
import '../stores/auto_send.dart';
import '../stores/coach_store.dart';
import '../stores/voice_controller.dart';
import '../theme.dart';
import '../coach_action_text.dart';
import '../log_draft_text.dart';
import '../widgets/chat_bubble.dart';
import '../widgets/coach_turn_parts.dart';
import '../widgets/composer_bar.dart';
import '../widgets/log_draft_card.dart';
import '../widgets/note_box.dart';
import '../widgets/og_button.dart';
import '../widgets/og_icon_button.dart';
import '../widgets/saved_chips.dart';
import '../widgets/text_sheet.dart';
import 'attach_flow.dart';
import 'chat_file_thumb.dart';
import 'chat_proposal.dart';
import 'chat_threads_sheet.dart';
import 'entry_screen.dart';
import 'program_screen.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.deps, this.autofocus = false});

  final AppDeps deps;

  /// Put the cursor in the composer when the screen opens (the log chat).
  final bool autofocus;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _text = TextEditingController();
  final FocusNode _focus = FocusNode();
  String? _pickError;
  final Set<String> _deciding = <String>{};
  late final VoiceController _voice;
  late final AutoSend _auto = AutoSend(onFire: _send, cancelOn: <Listenable>[_text, _focus]);

  CoachStore get _coach => widget.deps.coach;

  @override
  void initState() {
    super.initState();
    _voice = VoiceController(
      recorder: widget.deps.voice,
      transcribe: _coach.transcribeVoice,
      onText: _putVoiceText,
      onDiscard: _coach.discardVoice,
      onStart: _auto.cancel,
    );
    if (widget.autofocus) {
      WidgetsBinding.instance.addPostFrameCallback((Duration _) {
        if (mounted) {
          _focus.requestFocus();
        }
      });
    }
  }

  /// The text of a recording goes into the field (after a space when the field
  /// holds text). A 2-second countdown starts (ADR-050); then it sends by itself
  /// unless the person taps Edit.
  void _putVoiceText(String heard) {
    final String have = _text.text.trimRight();
    final String joined = have.isEmpty ? heard : '$have $heard';
    _text.value = TextEditingValue(
      text: joined,
      selection: TextSelection.collapsed(offset: joined.length),
    );
    _auto.start();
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

  Future<void> _send() async {
    _auto.cancel();
    final String text = _text.text;
    _text.clear();
    // Accepted at once, whatever the link says (ADR-037): it shows in the thread and goes out in the background.
    final bool accepted = await _coach.send(text);
    if (!accepted) {
      _text.text = text; // nothing to send: keep what the user typed
    }
    if (mounted) {
      _focus.requestFocus(); // sending keeps the keyboard open
    }
  }

  /// Hands a pick to the next message. A pick over the limit is dropped and a quiet line says so.
  void _addPicked(UploadItem item) {
    _auto.cancel();
    if (!_coach.addAttachment(item)) {
      _pickError = 'A message holds up to $messageMaxFiles files.';
    }
  }

  Future<void> _attach() async {
    _auto.cancel();
    _pickError = null; // [_addPicked] sets it again when a pick did not fit
    final String? error = await runAttachFlow(context, widget.deps.pickers, _addPicked, includeCamera: false);
    if (mounted) {
      setState(() => _pickError = error ?? _pickError);
    }
  }

  Future<void> _camera() async {
    _auto.cancel();
    _pickError = null;
    final String? error = await runCameraFlow(widget.deps.pickers, _addPicked);
    if (mounted) {
      setState(() => _pickError = error ?? _pickError);
    }
  }

  void _openEntry(String id) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (BuildContext c) => EntryScreen(deps: widget.deps, entryId: id)),
    );
  }

  /// A tap on a quick answer is an ordinary message with the same context.
  Future<void> _answer(Message m, String id, String label) =>
      _coach.send(label, answer: m.turnId == null ? null : ChatAnswer(turnId: m.turnId!, id: id));

  Future<void> _rename(Thread t) async {
    final String? title = await showTextSheet(
      context,
      title: 'Rename chat',
      label: 'Title',
      actionLabel: 'Save',
      initialText: t.title,
    );
    if (title != null) {
      await _coach.renameThread(t.id, title);
    }
  }

  Future<void> _agree(Proposal p) async {
    setState(() => _deciding.add(p.proposalId));
    final String? programId = await _coach.acceptProposal(p.proposalId);
    if (!mounted) {
      return;
    }
    setState(() => _deciding.remove(p.proposalId));
    if (programId != null) {
      _openProgram(programId);
    }
  }

  Future<void> _cancel(Proposal p) async {
    setState(() => _deciding.add(p.proposalId));
    await _coach.declineProposal(p.proposalId);
    if (mounted) {
      setState(() => _deciding.remove(p.proposalId));
    }
  }

  void _openProgram(String id) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (BuildContext c) => ProgramScreen(deps: widget.deps, programId: id)),
    );
  }

  bool _showHint(CoachStore c) => c.messages.isEmpty && !c.loadingMessages && !c.sending && c.retryReason == null;

  List<Widget> _items(CoachStore c) {
    final List<Widget> items = <Widget>[];
    for (final Message m in c.messages) {
      items.add(ChatBubble(
        text: m.text,
        mine: m.mine,
        voice: m.voice,
        voiceFailedText: 'Could not read the recording.',
        onRetryVoice: () => c.retryVoice(m.id),
        delivery: switch (m.mine ? c.delivery(m.id) : null) {
          ChatDelivery.sending => 'sending',
          ChatDelivery.notSent => 'notSent',
          null => null,
        },
        onRetrySend: () => c.retryMessage(m.id),
        copyable: m.voice != 'pending' && m.voice != 'failed' && m.text.isNotEmpty,
        media: <Widget>[
          // The audio itself is never shown, only its text.
          for (final String id in (m.voice == null ? m.fileIds : const <String>[]))
            ChatFileThumb(key: ValueKey<String>('file-$id'), coach: c, fileId: id),
        ],
      ));
      items.add(const SizedBox(height: 12));
      final LogDraft? draft = m.logDraft;
      if (!m.mine && draft != null) {
        // A log draft: one card (same frame as a whole-workout list), and the
        // question under it only while the draft is open.
        items.add(LogDraftCard(
          kind: draft.kindLabel,
          color: parseHexColor(draft.color),
          summary: draft.summary,
          when: logDraftWhen(draft),
          rows: logDraftRows(draft),
          exercises: draft.session?.exercises ?? const <(String, String)>[],
          state: draft.state,
          appliedLabel: draft.noEntry ? 'Saved' : 'Logged',
        ));
        items.add(const SizedBox(height: 8));
        if (draft.noEntry && draft.applied) {
          // A goal, limit or note was saved: nothing else to open, so only Close.
          items.add(LogEndLine(label: 'Saved', onClose: () => Navigator.of(context).pop()));
          items.add(const SizedBox(height: 12));
        }
      }
      final String? madeEntry = m.entryId;
      if (!m.mine && madeEntry != null) {
        items.add(LogEndLine(onClose: () => Navigator.of(context).pop(), onOpen: () => _openEntry(madeEntry)));
        items.add(const SizedBox(height: 12));
      }
      final ExerciseDraft? exDraft = m.exerciseDraft;
      if (!m.mine && exDraft != null) {
        // An exercise draft (ADR-051): the same card as a log draft, with old -> new rows. The buttons are the question under it.
        items.add(LogDraftCard(kind: 'Exercise', summary: exDraft.title, rows: exDraft.rows, state: exDraft.state, appliedLabel: 'Changed'));
        items.add(const SizedBox(height: 8));
        if (exDraft.applied) {
          items.add(LogEndLine(label: 'Changed', onClose: () => Navigator.of(context).pop()));
          items.add(const SizedBox(height: 12));
        }
      }
      final SessionTimesDraft? stDraft = m.sessionTimesDraft;
      if (!m.mine && stDraft != null) {
        // A session times draft (ADR-053): the same card, with old -> new rows for start, end and duration, and the reason.
        items.add(LogDraftCard(kind: 'Session times', summary: stDraft.title, rows: stDraft.rows, state: stDraft.state, appliedLabel: 'Changed'));
        items.add(const SizedBox(height: 8));
        if (stDraft.applied) {
          items.add(LogEndLine(label: 'Changed', onClose: () => Navigator.of(context).pop()));
          items.add(const SizedBox(height: 12));
        }
      }
      // Under a draft card only the actions that left something out show a line; a plain reply shows one line for each action.
      final List<CoachAction> shown = <CoachAction>[for (final CoachAction a in m.actions) if ((draft == null && exDraft == null && stDraft == null) || a.reason != null) a];
      if (!m.mine && shown.isNotEmpty) {
        items.add(ActionLines(lines: <String>[for (final CoachAction a in shown) coachActionLine(a)]));
        items.add(const SizedBox(height: 8));
      }
      final CoachPlan? plan = m.proposal;
      if (!m.mine && plan != null && plan.rows.isNotEmpty) {
        items.add(PlanList(title: plan.title, rows: plan.rows));
        items.add(const SizedBox(height: 8));
      }
      final CoachQuestion? q = m.question;
      if (!m.mine && q != null && (draft == null || draft.open) && (exDraft == null || exDraft.open) && (stDraft == null || stDraft.open)) {
        // The quick answers stay live only on the newest message.
        items.add(QuestionBlock(
          text: q.text,
          answers: <(String, String)>[for (final QuickAnswer a in q.answers) (a.id, a.label)],
          enabled: identical(m, c.messages.last),
          onAnswer: (String id, String label) => _answer(m, id, label),
        ));
        items.add(const SizedBox(height: 12));
      }
      final String? pid = m.proposalId;
      if (pid != null && !m.mine) {
        final Proposal? p = c.proposalById(pid);
        items.add(ChatProposal(
          proposal: p,
          live: pid == c.liveProposalId,
          busy: _deciding.contains(pid),
          programId: c.currentAbout?.id,
          onOpenProgram: _openProgram,
          onAgree: () => p == null ? null : _agree(p),
          onCancel: () => p == null ? null : _cancel(p),
        ));
        if (p != null) {
          items.add(const SizedBox(height: 12));
        }
      }
    }
    if (c.saved.isNotEmpty) {
      items.add(SavedChips(labels: c.saved));
      items.add(const SizedBox(height: 12));
    }
    final List<Message> all = c.messages;
    final bool listening = all.isNotEmpty && all.last.voice == 'pending';
    if (c.thinking && !listening) {
      items.add(const ChatBubble(text: 'Thinking…', mine: false, copyable: false));
      items.add(const SizedBox(height: 12));
    }
    final String? why = c.retryReason;
    if (why != null) {
      items.add(Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          NoteBox(title: 'That did not work.', message: why),
          const SizedBox(height: 8),
          OgButton(
            onPressed: c.retry,
            child: const Text('Try again'),
          ),
        ],
      ));
      items.add(const SizedBox(height: 12));
    }
    return items.reversed.toList();
  }

  /// The place of the open session when this chat was opened from it (ADR-035). It follows the session, so a change by the coach shows at once.
  String? _sessionPlaceName(CoachStore c) {
    final Session? a = widget.deps.store.active;
    final String? sid = c.chatContext?.openSessionId;
    if (a == null || sid == null || a.id != sid) {
      return null;
    }
    return widget.deps.places.byId(a.placeId)?.name;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[_coach, widget.deps.connection, _voice, widget.deps.store, widget.deps.places]),
      builder: (BuildContext context, Widget? child) {
        final CoachStore c = _coach;
        // A send problem is shown with its retry action, not twice.
        final String err = c.retryReason != null ? (_pickError ?? '') : (c.error ?? _pickError ?? '');
        return Scaffold(
          body: SafeArea(
            child: Column(
              children: <Widget>[
                GestureDetector(
                  // A tap on the empty part of the header closes the keyboard too.
                  behavior: HitTestBehavior.translucent,
                  onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
                  child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
                  child: Row(
                    children: <Widget>[
                      OgIconButton(
                        icon: Icons.chevron_left,
                        size: 44,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: GestureDetector(
                            key: const ValueKey<String>('chat-title'),
                            behavior: HitTestBehavior.opaque,
                            onTap: c.currentThread == null ? null : () => _rename(c.currentThread!),
                            child: Text(
                              c.currentThread?.title ?? c.draftTitle ?? (c.isDraft ? 'New chat' : 'Coach'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: OG.display(24),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      OgIconButton(
                        key: const ValueKey<String>('chat-threads'),
                        icon: Icons.forum_outlined,
                        size: 44,
                        onPressed: () => showChatThreadsSheet(
                          context,
                          coach: c,
                          canStartNew: true, // a new chat is local until its first message goes out (ADR-037)
                        ),
                      ),
                    ],
                  ),
                  ),
                ),
                if (c.contextLine != null) Align(alignment: Alignment.centerLeft, child: ContextLine(text: c.contextLine!, place: _sessionPlaceName(c))),
                if (err.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                    child: Text(err, style: OG.body(size: 15, weight: FontWeight.w600)),
                  ),
                Expanded(
                  // A tap on the messages closes the keyboard; so does a drag.
                  child: GestureDetector(
                    key: const ValueKey<String>('chat-messages'),
                    behavior: HitTestBehavior.translucent,
                    onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
                    child: _showHint(c)
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 40),
                              child: Text(
                                c.contextHint ?? 'Ask anything about your training, or say what you did.',
                                key: const ValueKey<String>('chat-hint'),
                                textAlign: TextAlign.center,
                                style: OG.muted(size: 16),
                              ),
                            ),
                          )
                        : ListView(
                            reverse: true,
                            physics: const AlwaysScrollableScrollPhysics(),
                            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                            children: _items(c),
                          ),
                  ),
                ),
                // Only the composer rebuilds on a countdown tick, not the thread.
                ListenableBuilder(
                  listenable: _auto,
                  builder: (BuildContext _, Widget? __) => ComposerBar(
                  hint: c.composerHint ?? 'Message',
                  controller: _text,
                  focusNode: _focus,
                  // Never off for the link, a loading thread or a coach reply (ADR-037): typing and sending always work.
                  quietNote: widget.deps.connection.connected
                      ? null
                      : 'Offline. Messages are sent when the connection is back.',
                  attachments: stripItems(c.attachments),
                  onRemoveAttachment: (int i) {
                    _auto.cancel();
                    c.removeAttachment(i);
                  },
                  onAttach: _attach,
                  onCamera: _camera,
                  onSend: _send,
                  onMic: _voice.transcribing ? null : _voice.start, // the one real block: a recording is being read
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
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
