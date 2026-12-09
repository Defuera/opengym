import 'package:flutter/material.dart';

import '../store.dart';
import '../widgets/choice_sheet.dart';
import '../widgets/og_button.dart';

const List<String> _weekdays = <String>['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const List<String> _months = <String>['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "09:05" of [ms] (local time).
String clockOf(int ms) {
  final DateTime t = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}

/// "Tue" of [ms].
String weekdayOf(int ms) => _weekdays[DateTime.fromMillisecondsSinceEpoch(ms).weekday - 1];

/// "Tue 8 Dec" of [ms]; "today" for the day of [now].
String dayOf(int ms, DateTime now) {
  final DateTime t = DateTime.fromMillisecondsSinceEpoch(ms);
  if (t.year == now.year && t.month == now.month && t.day == now.day) {
    return 'today';
  }
  return '${_weekdays[t.weekday - 1]} ${t.day} ${_months[t.month - 1]}';
}

/// Tells the person, once, that the start finished the old open session:
/// "Your session from Tue 8 Dec was finished at 09:05." Nothing when no
/// session was finished.
void announceAutoFinish(BuildContext context, AppStore store) {
  final AutoFinished? f = store.takeAutoFinished();
  if (f == null || !context.mounted) {
    return;
  }
  final String day = dayOf(f.startedAt, DateTime.now());
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
    key: const ValueKey<String>('auto-finished-note'),
    content: Text('Your session from $day was finished at ${clockOf(f.endedAt)}.'),
  ));
}

/// Home: whether the open session was last touched more than [staleAfter] ago.
const Duration staleAfter = Duration(hours: 3);

bool openSessionIsStale(AppStore store, int nowMs) {
  final int? t = store.lastSetAt;
  return store.active != null && t != null && nowMs - t > staleAfter.inMilliseconds;
}

/// Asks, then finishes the open session at its last set. True when finished.
Future<bool> finishAtLastSet(BuildContext context, AppStore store) async {
  final int? t = store.lastSetAt;
  if (t == null) {
    return false;
  }
  final String? c = await showChoiceSheet(
    context,
    title: 'Finish the session at ${clockOf(t)}, the time of its last set?',
    choices: const <SheetChoice>[
      SheetChoice(value: 'finish', label: 'Finish and save', variant: OgVariant.accent, key: ValueKey<String>('stale-finish-confirm')),
      SheetChoice(value: 'stay', label: 'Keep it open'),
    ],
  );
  if (c != 'finish') {
    return false;
  }
  store.finish(endedAt: t);
  return true;
}
