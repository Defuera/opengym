import 'dart:async';

import '../data/about_repository.dart';
import '../data/convex_client.dart';
import '../data/file_sharer.dart';
import '../data/legacy_outbox_migration.dart';
import '../data/outbox.dart';
import '../data/health_tracker_source.dart';
import '../data/hint_prefs.dart';
import '../data/tracker_prefs.dart';
import '../data/tracker_sync.dart';
import '../data/tracker_writer.dart';
import 'session_times_wiring.dart';
import '../data/audio_timer_cues.dart';
import '../data/local_countdown_signal.dart';
import '../data/screen_awake.dart';
import '../data/wakelock_screen_awake.dart';
import '../data/pickers.dart';
import '../data/voice_recorder.dart';
import '../data/open_session_sync.dart';
import '../data/session_sync.dart';
import '../data/settings_repository.dart';
import '../data/shared_prefs_session_repository.dart';
import '../data/switchable_convex_client.dart';
import '../store.dart';
import '../stores/about_store.dart';
import '../stores/ai_model_store.dart';
import '../stores/coach_store.dart';
import '../stores/connection_store.dart';
import '../stores/context_store.dart';
import '../stores/countdown_store.dart';
import '../stores/dashboard_store.dart';
import '../stores/entries_store.dart';
import '../stores/goals_store.dart';
import '../stores/hint_store.dart';
import '../stores/import_store.dart';
import '../models.dart';
import '../stores/exercise_art_store.dart';
import '../stores/exercise_rename.dart';
import '../stores/exercise_store.dart';
import '../stores/places_store.dart';
import '../stores/plan_store.dart';
import '../stores/program_store.dart';
import '../stores/review_store.dart';
import 'deps.dart';

/// The one place that picks real implementations. To swap one (say, a fake
/// gateway for a demo), change it here and nowhere else.
Future<AppDeps> compose() async {
  final SwitchableConvexClient client = SwitchableConvexClient(
    (String url, String token) => DartvexConvexClient.connect(url: url, token: token),
  );
  // One hold on the screen, shared: the session countdown and the Start loader
  // each take a lease, so one cannot turn off the other's hold.
  final ScreenAwakeHub awakeHub = ScreenAwakeHub(const WakelockScreenAwake());
  final AppStore store = AppStore(
    SharedPrefsSessionRepository(),
    countdown: CountdownStore(
      signal: LocalCountdownSignal(),
      cues: AudioTimerCues(),
      awake: awakeHub.lease(),
    ),
  );
  await store.load();

  late final ConnectionStore connection;
  final Outbox outbox = Outbox(
    repo: SharedPrefsOutboxRepository(),
    client: client,
    isConnected: () => connection.connected,
  );
  await outbox.load();
  connection = ConnectionStore(
    settings: SharedPrefsSettingsRepository(),
    client: client,
  );
  // The phone's health store: reading for the coach and writing finished sessions (ADR-036). Both start off.
  final HealthTrackerSource trackerSource = HealthTrackerSource();
  final TrackerSettings trackerSettings = TrackerSettings(SharedPrefsTrackerPrefs());
  final TrackerSync trackerSync = TrackerSync(
    source: trackerSource,
    client: client,
    settings: trackerSettings,
    isConnected: () => connection.connected,
  );
  final TrackerWriter trackerWriter = TrackerWriter(source: trackerSource, settings: trackerSettings, sessions: () => store.sessions);
  await trackerSettings.load();
  // Sessions never written (finished before the switch was on) go to the store now, in the background.
  unawaited(trackerWriter.backfill());

  final SessionSync sessions = SessionSync(client: client, store: store, outbox: outbox);
  // The open session: saved on the phone first, then kept the same on the server (ADR-028).
  final OpenSessionSync openSession =
      OpenSessionSync(client: client, store: store, isConnected: () => connection.connected);
  final ExerciseStore exercises = ExerciseStore(
    client: client,
    isConnected: () => connection.connected,
  );
  connection.onConnected = () {
    unawaited(outbox.flush());
    unawaited(openSession.flush());
    unawaited(trackerSync.sync());
    unawaited(trackerWriter.backfill());
    exercises.retryPending();
  };

  final DashboardStore dashboard = DashboardStore(client: client);
  final CoachStore coach = CoachStore(
    client: client,
    isConnected: () => connection.connected,
    outbox: outbox,
    waitConnected: connection.waitConnected,
  );
  final ReviewStore reviews = ReviewStore(client: client);
  final PlanStore plans = PlanStore(client: client);
  final GoalsStore goals = GoalsStore(client: client, outbox: outbox);
  final EntriesStore entries = EntriesStore(client: client, isConnected: () => connection.connected);
  final ContextStore context = ContextStore(client: client, outbox: outbox);
  final ImportStore imports = ImportStore(client: client);
  final AiModelStore aiModel = AiModelStore(client: client);
  final PlacesStore places = PlacesStore(client: client);
  final ExerciseArtStore art = ExerciseArtStore(client: client, isConnected: () => connection.connected);
  // The person approved a renamed exercise in the chat: the open session takes the new name (ADR-051).
  final ExerciseRename exerciseRename = ExerciseRename(client: client, store: store, art: art);
  coach.onExerciseApplied = (ExerciseDraft d) => unawaited(exerciseRename.onApplied(d));
  wireSessionTimes(store: store, coach: coach, writer: trackerWriter); // approved session times and the Edit screen reach Health (ADR-053)
  final ProgramStore programs = ProgramStore(client: client);
  final AboutStore about = AboutStore(repo: ConvexAboutRepository(client: client, outbox: outbox));

  // A finished session goes to the outbox on disk first, then to the server.
  store.onSessionSaved = (String id) {
    final session = store.sessionById(id);
    if (session != null) {
      // Then, if the person turned it on, to the health store. A failure there never holds up the save.
      unawaited(trackerWriter.onSessionFinished(session));
      // After the session is on the server, ask how the loaded limits felt.
      // A failure or no link means no question; saving is never held up.
      unawaited(outbox.saveSession(session).then((_) => about.askAfter(id)));
      reviews.watch(id);
    }
  };
  // An activity logged as one text: the text goes to the outbox on disk first; the server reads it into the session.
  store.onTextLogged = (String id) {
    final session = store.sessionById(id);
    if (session != null) {
      unawaited(outbox.logText(session, fileIds: store.takeLogFiles(id)).then((_) => about.askAfter(id)));
      reviews.watch(id);
    }
  };
  // A corrected past session: same id, same save path. No review card, no question.
  store.onSessionEdited = (String id) {
    final session = store.sessionById(id);
    if (session != null) {
      unawaited(outbox.saveSession(session));
    }
  };
  store.onSessionPlaceChanged = (String id, String? placeId) => unawaited(outbox.setSessionPlace(id, placeId));
  store.onSessionRemoved = (String id) => unawaited(outbox.removeSession(id));
  imports.onUndone = store.removeImported;

  // Live subscriptions: opened once, they survive a change of server address.
  sessions.start();
  openSession.start();
  goals.start();
  entries.start();
  context.start();
  about.start();
  aiModel.start();
  places.start();
  programs.start();
  coach.start();
  imports.watchPast();
  dashboard.select(7);

  final HintStore hints = HintStore(SharedPrefsHintRepository());
  await hints.load();

  final AppDeps deps = AppDeps(
    client: client,
    store: store,
    connection: connection,
    outbox: outbox,
    plans: plans,
    dashboard: dashboard,
    goals: goals,
    entries: entries,
    context: context,
    coach: coach,
    imports: imports,
    reviews: reviews,
    pickers: DevicePickers(),
    voice: DeviceVoiceRecorder(),
    about: about,
    aiModel: aiModel,
    tracker: trackerSource,
    trackerSync: trackerSync,
    trackerWriter: trackerWriter,
    places: places,
    art: art,
    programs: programs,
    exercises: exercises,
    awake: awakeHub.lease(),
    sharer: DeviceFileSharer(),
    hints: hints,
  );

  // Do not wait for the network: the app opens straight away.
  unawaited(() async {
    await migrateLegacyOutbox(store, outbox);
    await connection.load();
  }());
  return deps;
}
