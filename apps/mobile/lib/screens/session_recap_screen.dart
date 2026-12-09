import 'package:flutter/material.dart';

import '../app/deps.dart';
import '../models.dart';
import '../planner.dart';
import '../session_text.dart';
import '../stores/review_store.dart';
import '../stores/session_load_store.dart';
import '../theme.dart';
import '../widgets/body_figure.dart';
import '../widgets/choice_sheet.dart';
import '../widgets/debrief_card.dart';
import '../widgets/note_box.dart';
import '../widgets/og_button.dart';
import '../widgets/og_icon_button.dart';
import '../widgets/recap_exercise_card.dart';
import '../widgets/sheet_link.dart';
import '../widgets/review_card.dart';
import 'review_parts_of.dart';
import '../widgets/written_icon.dart';
import 'chat_screen.dart';
import 'comment_photos.dart';
import 'entry_screen.dart';
import 'place_mark_view.dart';
import 'session_edit_screen.dart';
import 'session_edit_chat.dart';
import 'session_screen.dart';
import 'start_flow.dart';

/// A finished session: what was done, set by set, the note, the coach's
/// review and the body figure of what it loaded. Edit and Delete are here.
/// It reads the store, so a change from the edit screen shows at once.
class SessionRecapScreen extends StatefulWidget {
  const SessionRecapScreen({super.key, required this.deps, required this.sessionId});

  final AppDeps deps;
  final String sessionId;

  @override
  State<SessionRecapScreen> createState() => _SessionRecapScreenState();
}

class _SessionRecapScreenState extends State<SessionRecapScreen> {
  late final ReviewStore _review = ReviewStore(client: widget.deps.client)..watch(widget.sessionId);
  late final SessionLoadStore _load = SessionLoadStore(client: widget.deps.client)
    ..watch(widget.sessionId);

  @override
  void dispose() {
    _review.dispose();
    _load.dispose();
    super.dispose();
  }

  Future<void> _edit(Session s) {
    return Navigator.of(context).push(
      MaterialPageRoute<bool>(
        builder: (BuildContext c) => SessionEditScreen(deps: widget.deps, session: s),
      ),
    );
  }

  Future<void> _delete() async {
    final bool ok = await confirmDelete(
      context,
      title: 'Delete this session?',
      label: 'Delete session',
      message: 'It is removed from your log now and erased for good after 72 hours.',
    );
    if (!ok) {
      return;
    }
    widget.deps.store.removeSession(widget.sessionId);
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  /// Opens the debrief chat of this session (ADR-041): the same thread every
  /// time. With [answer] (a tap on a quick answer) the answer is the first
  /// message the person sends; the normal coach turn replies to it.
  Future<void> _openDebrief({String? answer}) async {
    final NavigatorState nav = Navigator.of(context);
    final String? threadId = await _review.openChat(widget.sessionId);
    if (threadId == null || !mounted) {
      return;
    }
    final AppDeps d = widget.deps;
    await d.coach.openThread(threadId);
    if (answer != null) {
      await d.coach.send(answer);
    }
    await nav.push(MaterialPageRoute<void>(builder: (BuildContext c) => ChatScreen(deps: d)));
  }

  /// Opens the session again as it was before the finish, on the session screen.
  void _continue() {
    final AppDeps d = widget.deps;
    if (!d.store.continueSession(widget.sessionId)) {
      return;
    }
    Navigator.of(context).pushReplacement(MaterialPageRoute<void>(
      builder: (BuildContext c) => SessionScreen(store: d.store, deps: d, rebuild: rebuildFor(d)),
    ));
  }

  /// Edit with the coach, Edit and Delete live behind the menu button at the top right.
  Future<void> _menu(Session s) async {
    final String? c = await showChoiceSheet(
      context,
      title: 'Session',
      choices: const <SheetChoice>[
        SheetChoice(value: 'coach', label: 'Edit with the coach', key: ValueKey<String>('recap-edit-coach')),
        SheetChoice(value: 'edit', label: 'Edit', key: ValueKey<String>('recap-edit')),
        SheetChoice(value: 'delete', label: 'Delete', variant: OgVariant.plain, key: ValueKey<String>('recap-delete')),
      ],
    );
    if (!mounted) {
      return;
    }
    if (c == 'coach') {
      await openEditSessionChat(Navigator.of(context), widget.deps, s);
    } else if (c == 'edit') {
      _edit(s);
    } else if (c == 'delete') {
      await _delete();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[widget.deps.store, widget.deps.entries, widget.deps.trackerWriter, _review, _load]),
      builder: (BuildContext context, Widget? child) {
        final Session? s = widget.deps.store.sessionById(widget.sessionId);
        return Scaffold(
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
              children: <Widget>[
                Row(
                  children: <Widget>[
                    OgIconButton(
                      icon: Icons.chevron_left,
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Text('Session', style: OG.display(32))),
                    if (s != null && widget.deps.trackerWriter.isWritten(s.id)) ...<Widget>[
                      const WrittenIcon(size: 20),
                      const SizedBox(width: 8),
                    ],
                    if (s != null)
                      OgIconButton(
                        key: const ValueKey<String>('recap-menu'),
                        icon: Icons.more_horiz,
                        onPressed: () => _menu(s),
                      ),
                  ],
                ),
                const SizedBox(height: 18),
                if (s == null)
                  const NoteBox(title: 'This session is gone.', message: 'It was deleted.')
                else
                  ..._body(s),
              ],
            ),
          ),
        );
      },
    );
  }

  /// The log entry that made this session, when the log chat did.
  LogEntry? _fromEntry(Session s) {
    for (final LogEntry e in widget.deps.entries.entries) {
      if (e.read?.made?.sessionId == s.id) {
        return e;
      }
    }
    return null;
  }

  /// Slot one: the debrief of a new review, an old review as it was, or a quiet
  /// line while the coach is still writing. No review: nothing.
  List<Widget> _debrief(Review? review) {
    if (review == null) {
      return <Widget>[if (_review.pending) const DebriefPending()];
    }
    if (!review.isDebrief) {
      if (review.summary.trim().isEmpty) {
        return const <Widget>[];
      }
      return <Widget>[
        ReviewCard(title: 'Coach review', summary: review.summary, changes: review.changes),
        const SizedBox(height: 16),
      ];
    }
    final CoachQuestion? q = review.question;
    return <Widget>[
      DebriefCard(
        message: review.message,
        parts: review.isStructured ? reviewPartsOf(review) : null,
        question: q?.text,
        answers: <(String, String)>[for (final QuickAnswer a in q?.answers ?? const <QuickAnswer>[]) (a.id, a.label)],
        answered: review.debriefAnswered,
        failed: _review.openFailed,
        onAnswer: (String id, String label) => _openDebrief(answer: label),
        onOpenChat: _openDebrief,
      ),
      const SizedBox(height: 16),
    ];
  }

  List<Widget> _body(Session s) {
    final bool gym = s.kind == 'gym';
    final String? focus = s.focus;
    final String? note = s.note?.trim();
    final Review? review = _review.current;
    final Map<String, int>? load = _load.load;
    final double? km = s.distanceKm;
    // A session logged as one text has no length of its own until the text is read.
    final bool spanKnown = (s.endedAt ?? s.startedAt) > s.startedAt;
    final bool showTimes = hasRealTimes(s) && spanKnown;
    return <Widget>[
      if (widget.deps.store.canContinue(s.id)) ...<Widget>[
        OgButton(
          key: const ValueKey<String>('recap-continue'),
          onPressed: _continue,
          child: const Text('Continue session'),
        ),
        const SizedBox(height: 6),
        Text('Finished by mistake? You can go on for 1 hour after the end.', style: OG.muted(size: 14)),
        const SizedBox(height: 16),
      ],
      Text(s.type, key: const ValueKey<String>('recap-type'), style: OG.display(28)),
      if (focus != null && focus.isNotEmpty)
        Text(focus, key: const ValueKey<String>('recap-focus'), style: OG.muted(weight: FontWeight.w600)),
      const SizedBox(height: 6),
      Text(
        showTimes
            ? '${sessionDate(s)} · ${sessionStart(s)} · ${sessionDuration(s)}'
            : sessionDate(s),
        key: const ValueKey<String>('recap-when'),
        style: OG.muted(),
      ),
      if (_fromEntry(s) case final LogEntry e) ...<Widget>[
        const SizedBox(height: 6),
        SheetLink(
          key: const ValueKey<String>('recap-from-log'),
          label: 'From your log',
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (BuildContext c) => EntryScreen(deps: widget.deps, entryId: e.id)),
          ),
        ),
      ],
      PlaceMarkView(
        deps: widget.deps,
        placeId: s.placeId,
        onPick: (String id) => widget.deps.store.setSessionPlace(s.id, id),
      ),
      const SizedBox(height: 10),
      if (s.parsePending)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text('Reading your text…', key: const ValueKey<String>('recap-parsing'), style: OG.muted()),
        ),
      // The order the owner asked for (2026-11-26): the coach's debrief, then the muscles it worked, then the log.
      ..._debrief(review),
      if (load != null && load.values.any((int v) => v > 0)) ...<Widget>[
        Text('What it worked', style: OG.display(24)),
        const SizedBox(height: 10),
        BodyFigure(key: const ValueKey<String>('recap-figure'), load: load, loadOnly: true, onTap: (String _) {}),
        const SizedBox(height: 16),
      ],
      if (!gym && (s.minutes != null || km != null || spanKnown))
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: ogBox(shadow: false),
          child: Text(
            '${s.minutes ?? sessionMinutes(s)} min${km == null ? '' : ', ${fmtKg(km)} km'}',
            key: const ValueKey<String>('recap-activity'),
            style: OG.body(size: 18, weight: FontWeight.w700),
          ),
        ),
      for (final Exercise e in s.exercises) ...<Widget>[
        RecapExerciseCard(name: e.name, lines: <String>[for (final SetEntry x in e.sets) setLine(x)], comment: e.comment, photos: commentPhotoTiles(context, widget.deps, e.commentFileIds)),
        const SizedBox(height: 10),
      ],
      if (note != null && note.isNotEmpty) ...<Widget>[
        const SizedBox(height: 6),
        Text('Note', style: OG.muted(size: 14, weight: FontWeight.w600)),
        const SizedBox(height: 4),
        Text(note, key: const ValueKey<String>('recap-note'), style: OG.body()),
        const SizedBox(height: 16),
      ],
    ];
  }
}
