/// Maps Convex documents to app models and back. Pure Dart.
///
/// Convex documents carry client-made ids under other names (`sessionId`,
/// `goalId`, `itemId`, `importId`). The models call them `id`.
library;

import '../models.dart';
import '../models/json_util.dart';
import 'convex_types.dart';

/// Deep copy with every map typed `Map<String, dynamic>`.
Object? normalize(Object? v) {
  if (v is Map) {
    return <String, dynamic>{
      for (final MapEntry<Object?, Object?> e in v.entries) e.key.toString(): normalize(e.value),
    };
  }
  if (v is List) {
    return <dynamic>[for (final Object? e in v) normalize(e)];
  }
  return v;
}

Map<String, dynamic> _doc(Object? v, String idKey) {
  final Map<String, dynamic> m = asMap(normalize(v));
  m['id'] = m[idKey];
  return m;
}

List<T> _list<T>(Object? v, T Function(Object?) one) {
  return <T>[for (final Object? e in asList(v)) one(e)];
}

Session decodeSession(Object? v) => Session.fromJson(_doc(v, 'sessionId'));
List<Session> decodeSessions(Object? v) => _list(v, decodeSession);

Goal decodeGoal(Object? v) => Goal.fromJson(_doc(v, 'goalId'));
List<Goal> decodeGoals(Object? v) => _list(v, decodeGoal);

ContextItem decodeContextItem(Object? v) => ContextItem.fromJson(_doc(v, 'itemId'));
List<ContextItem> decodeContext(Object? v) => _list(v, decodeContextItem);

ImportJob decodeImport(Object? v) => ImportJob.fromJson(_doc(v, 'importId'));
List<ImportJob> decodeImports(Object? v) => _list(v, decodeImport);

Place decodePlace(Object? v) => Place.fromJson(asMap(normalize(v)));
List<Place> decodePlaces(Object? v) => _list(v, decodePlace);

ExerciseArt decodeExerciseArt(Object? v) => ExerciseArt.fromJson(asMap(normalize(v)));
List<ExerciseArt> decodeExerciseArts(Object? v) => _list(v, decodeExerciseArt);

MyExercise decodeMyExercise(Object? v) => MyExercise.fromJson(asMap(normalize(v)));
List<MyExercise> decodeMyExercises(Object? v) => _list(v, decodeMyExercise);

/// The answer of `queries/userExercises:get`: one exercise, or null.
MyExercise? decodeMyExerciseOrNull(Object? v) => v is Map ? decodeMyExercise(v) : null;

ExerciseProposal decodeExerciseProposal(Object? v) => ExerciseProposal.fromJson(asMap(normalize(v)));

Thread decodeThread(Object? v) => Thread.fromJson(_doc(v, 'threadId'));
List<Thread> decodeThreads(Object? v) => _list(v, decodeThread);

Message decodeMessage(Object? v) => Message.fromJson(_doc(v, 'messageId'));
List<Message> decodeMessages(Object? v) => _list(v, decodeMessage);

AiSettings decodeAiSettings(Object? v) => AiSettings.fromJson(asMap(normalize(v)));

/// The answer of `queries/sessions:load`: muscle key -> level, or null.
Map<String, int>? decodeSessionLoad(Object? v) {
  if (v == null) {
    return null;
  }
  final Map<String, dynamic> m = asMap(normalize(v));
  return <String, int>{
    for (final MapEntry<String, dynamic> e in m.entries)
      if (e.value is num) e.key: (e.value as num).toInt(),
  };
}

AboutMe decodeAboutMe(Object? v) => AboutMe.fromJson(normalize(v));
List<AskItem> decodeAskAfter(Object? v) => _list(v, (Object? e) => AskItem.fromJson(normalize(e)));

FileMeta decodeFileMeta(Object? v) => FileMeta.fromJson(_doc(v, 'fileId'));

/// The answer of `queries/files:get`: meta plus a URL, or null when unknown.
FileLink? decodeFileLink(Object? v) {
  if (v is! Map) {
    return null;
  }
  final Map<String, dynamic> m = asMap(normalize(v));
  return FileLink(decodeFileMeta(m), strOrNull(m['url']));
}

Stored<Plan> decodePlan(Object? v) {
  final Map<String, dynamic> m = asMap(normalize(v));
  final Plan p = Plan.fromJson(asMap(m['plan']));
  return Stored<Plan>(p, stored: m['stored'] == true, source: p.source);
}

Program decodeProgram(Object? v) => Program.fromJson(asMap(normalize(v)));
List<Program> decodePrograms(Object? v) => _list(v, decodeProgram);

/// One proposal (the shape `queries/proposals:forThread` returns per item): null when it is not a map.
Proposal? decodeProposal(Object? v) => v is Map ? Proposal.fromJson(asMap(normalize(v))) : null;

/// The answer of `queries/proposals:forThread`: the proposals, oldest first.
List<Proposal> decodeProposals(Object? v) => _list(v, (Object? e) => Proposal.fromJson(asMap(normalize(e))));

/// The answer of `commands/debrief:open`: `{ threadId }`.
String decodeDebriefThread(Object? v) {
  final String id = str(asMap(normalize(v))['threadId']);
  if (id.isEmpty) {
    throw const ConvexCallException('The server sent an answer the app does not understand.');
  }
  return id;
}

/// The answer of `commands/proposals:accept`: `{ programId }`.
String decodeAccepted(Object? v) {
  final String id = str(asMap(normalize(v))['programId']);
  if (id.isEmpty) {
    throw const ConvexCallException('The server sent an answer the app does not understand.');
  }
  return id;
}

/// The answer of `queries/start:request`: null, or the request state.
OpenRemote decodeOpenRemote(Object? v) {
  final Map<String, dynamic> m = asMap(normalize(v));
  final Object? s = m['session'];
  final Object? rev = m['rev'];
  return OpenRemote(session: s is Map ? Session.fromJson(asMap(s)) : null, rev: rev is num ? rev.toInt() : 0);
}

StartRequest? decodeStartRequest(Object? v) {
  return v is Map ? StartRequest.fromJson(asMap(normalize(v))) : null;
}

Stored<Dashboard> decodeDashboard(Object? v) {
  final Map<String, dynamic> m = asMap(normalize(v));
  final Dashboard d = Dashboard.fromJson(asMap(m['dashboard']));
  return Stored<Dashboard>(d, stored: m['stored'] == true, source: d.source);
}

/// The value is null when the session does not exist on the server yet, or has no review (`pending`: the coach is still writing it).
Stored<Review?> decodeReview(Object? v) {
  final Map<String, dynamic> m = asMap(normalize(v));
  final Object? r = m['review'];
  final Object? d = m['debrief'];
  final Review? review = r is Map ? Review.fromJson(asMap(r), debrief: d is Map ? asMap(d) : null) : null;
  return Stored<Review?>(
    review,
    stored: m['stored'] == true,
    source: review?.source ?? 'rules',
    pending: m['pending'] == true,
  );
}

/// Contract shape of a session, with the client-made id as `sessionId`.
Map<String, dynamic> encodeSession(Session s) {
  final Map<String, dynamic> m = s.toContractJson();
  m['sessionId'] = m.remove('id');
  return m;
}

LogEntry decodeEntry(Object? v) => LogEntry.fromJson(asMap(normalize(v)));
List<LogEntry> decodeEntries(Object? v) => _list(v, decodeEntry);
