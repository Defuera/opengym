import 'models.dart';

/// The header of the export, one row per set.
const String csvExportHeader =
    'date,start_time,session_type,focus,exercise,set_number,reps,kg,to_max,failed,minutes,distance_km,note';

/// A CSV file ready to share.
class CsvExport {
  const CsvExport({required this.name, required this.content, required this.sessions});

  /// `gym-days-exercises-<from>_<to>.csv`
  final String name;
  final String content;

  /// How many sessions are in the file.
  final int sessions;
}

/// Builds the export of the finished [sessions] (those with an end time; the
/// open session is not in the list or has none). [days] limits it to the last
/// that many days up to [now]; null means everything. Returns null when the
/// period holds no session. Pure Dart: no Flutter, no plugin.
CsvExport? buildCsvExport(List<Session> sessions, {required DateTime now, int? days}) {
  final int? since = days == null ? null : now.subtract(Duration(days: days)).millisecondsSinceEpoch;
  final List<Session> list = <Session>[
    for (final Session s in sessions)
      if (s.endedAt != null && (since == null || s.startedAt >= since)) s,
  ]..sort((Session a, Session b) => a.startedAt.compareTo(b.startedAt));
  if (list.isEmpty) {
    return null;
  }
  final DateTime from = days == null ? _local(list.first.startedAt) : now.subtract(Duration(days: days));
  final StringBuffer out = StringBuffer(csvExportHeader);
  for (final Session s in list) {
    for (final List<String> row in _rows(s)) {
      out.write('\r\n');
      out.write(row.map(csvCell).join(','));
    }
  }
  out.write('\r\n');
  return CsvExport(
    name: 'gym-days-exercises-${_date(from)}_${_date(now)}.csv',
    content: out.toString(),
    sessions: list.length,
  );
}

/// One CSV cell: quoted when it holds a comma, a quote or a line break.
String csvCell(String v) {
  if (v.contains(',') || v.contains('"') || v.contains('\n') || v.contains('\r')) {
    return '"${v.replaceAll('"', '""')}"';
  }
  return v;
}

List<List<String>> _rows(Session s) {
  final String date = _date(_local(s.startedAt));
  // Imported times are not real, so the start time stays empty.
  final String time = s.source == 'import' ? '' : _time(_local(s.startedAt));
  final String type = s.type;
  final String focus = s.focus ?? '';
  if (s.exercises.isEmpty) {
    return <List<String>>[
      <String>[date, time, type, focus, '', '', '', '', '', '', _num(s.minutes), _num(s.distanceKm), s.note ?? ''],
    ];
  }
  final List<List<String>> rows = <List<String>>[];
  for (final Exercise e in s.exercises) {
    int n = 0;
    for (final SetEntry set in e.sets) {
      n++;
      final bool timed = set.isTime;
      rows.add(<String>[
        date,
        time,
        type,
        focus,
        e.name,
        '$n',
        timed ? '' : '${set.reps}',
        timed ? '' : _num(set.kg),
        set.isMax ? 'yes' : '',
        set.failed ? 'yes' : '',
        timed ? _num(set.minutes) : '',
        timed ? _num(set.distanceKm) : '',
        e.comment ?? '',
      ]);
    }
  }
  return rows;
}

DateTime _local(int ms) => DateTime.fromMillisecondsSinceEpoch(ms);

String _two(int v) => v.toString().padLeft(2, '0');

String _date(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${_two(d.month)}-${_two(d.day)}';

String _time(DateTime d) => '${_two(d.hour)}:${_two(d.minute)}';

/// A plain number: 62.5, 60 (no ".0"), empty for null.
String _num(num? v) {
  if (v == null) {
    return '';
  }
  return v == v.roundToDouble() ? v.round().toString() : v.toString();
}
