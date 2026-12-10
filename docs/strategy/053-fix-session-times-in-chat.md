# ADR-053: Fixing a Session He Forgot to Finish Happens in the Coach Chat, With a Draft Card

## Status

Accepted for the requirement (the owner's words below, also in `docs/requirements.md`, section "The debrief after a session"). The design details are Proposed: the owner has not confirmed them one by one.

Labels used below: **Verified** means read in source, read in the library on disk, or run in a test. **Inferred** means reasoned, not checked. Nothing here was run on a device, against a deployed backend or with a real AI model.

## Date

2026-12-08

## Context

The owner, 2026-12-08: "So for the problem when I forgot to finish my exercise in time, can we have kind of, I want to be able to fix it in chat. I want to just say, oh, I forgot to click the end button. So then agent can fix it themselves because they know when I was kind of in the gym and they can reason and they can see the logs, right?"

### What was measured

Live data, read only, 2026-12-08, as given to the operator (not re-read for this ADR): the session of 2026-12-07 ("Gym", focus "Legs", source app) started at 16:47 CET and ended 2026-12-08 07:46, 899 minutes. Its done sets: Stationary Bike 40 min at 16:55, Hip clamp x2 at 18:06, Flat Abs at 18:14. He forgot to tap Finish and finished it the next morning. The start to the last done set is 87 minutes. On finish, the app wrote the session to Health Connect as a workout of about 15 hours, and the writer writes once per session id, so a later edit did not reach Health.

## Decision

1. **A new coach action `draft_session_times`.** Arguments: `{ sessionId, startedAt?, endedAt?, why }`. `startedAt` and `endedAt` are ISO date-times WITH an offset (a time with no offset is refused by the schema, so the server zone is never guessed). `why` is 1 to 200 characters. At least one time is needed. It is a DRAFT like `draft_exercise` (ADR-051): nothing is written until the person approves on the card. At most one proposal per turn.
2. **Server checks, at draft time and again at approval.** The session is the person's, live and finished (the open session is not in the log, so it counts as unknown). The end is after the start. The duration is 1 minute to 12 hours. No done set time (`at`) falls outside the new window, so no logged set is lost from the session. The new times differ from the stored ones. A draft that fails a check is rejected with the reason.
3. **What the coach sees, as raw data.** The recent log of the coach (the last 10 finished sessions) now carries, for each session: `sessionId`, `startedAt` and `endedAt` as local ISO with the offset of the person's zone, and for each exercise `setTimes`, the time of each set that has one. No computed fact. The tracker data (workouts of the last 14 days with average heart rate, daily values) was already in the input; a tracker workout that overlaps a logged session shows as numbers on that session. No heart-rate series reaches the coach, only the average of a workout. The prompt has two short sentences on what the action is for and no rule about how to choose the times.
4. **The card.** The same card as the exercise draft, with the rows `Start 16:47 -> 16:47`, `End 07:46 (8 Dec) -> 18:20`, `Duration 899 min -> 93 min` and `Why`. A day is shown only when it differs from the day of the old start. Buttons: Approve and Change something.
5. **Approve is written by the server, in one transaction, in plain code, once.** The approval mutation re-reads the session, refuses when the times are no longer those the draft saw (the person or another device changed them), checks the new times again, patches `startedAt` and `endedAt` on the session row and nothing else, marks the draft applied and asks the read models to rebuild. A second approve changes nothing and says so. A session that already has the new times is marked applied and left alone.
6. **The phone takes the times without an outbox write.** When the card turns from open to applied while the chat is followed, the app sets the same times on its local copy (`AppStore.applySessionTimes`) and does not queue a save. The live subscription brings the same row anyway.
7. **Health Connect (Android).** When a session that was already written changes its start or end, by this approval or by the session Edit screen, and the writer switch is on, the app writes it again with `clientRecordVersion` + 1 and the same `clientRecordId`, so the Health entry gets the new times. The version per session id (with the start and end it carried) is kept in the tracker prefs; an id written before versions existed counts as version 1. A session that was never written is written now, at version 1. An unchanged time writes nothing. The backfill also writes again a session whose times differ from its last write (a rewrite that failed). iPhone: the plugin only adds records, so nothing is written again there.

## Why this is allowed (ADR-002)

The AI does not write facts. Here the coach only proposes two times and a reason. The change is the person's own edit of his own session, made by his approval on the card, by plain code. Sets, comments, notes, place and every other field stay as he logged them. It is the same act as the session Edit screen, reached by words.

## Why the server writes, not the phone (the approve path)

ADR-051's rename addendum had two writers (server and phone) and needed rules to keep them apart. Here one writer is enough and safer:

- The approval already runs on the server, it has the draft and the stored session, and it can check that the session still has the times the draft saw. A phone-side `updateSession` would send a whole session copy through the outbox. A stale copy (for example edited offline meanwhile) could then overwrite sets. A patch of two fields cannot.
- No double write: the phone queues nothing. The outbox is not involved, so there is no second save of the same times.
- Local log and server agree: the live subscription brings the patched row, and the applied card sets the same times on the phone at once, so a session beyond the live window, or an offline blink, shows the new times too.
- Idempotent: the draft is marked applied; a repeat approve, or a repeat of the same client message id, changes nothing.

Cost: approving needs a connection, like every draft card.

## Health Connect replace: evidence

- Verified, library on disk: `connect-client-1.2.0-alpha06` (`~/.gradle/caches/modules-2/files-2.1/androidx.health.connect/connect-client/1.2.0-alpha06`, the `Metadata` class read with `javap`) has `manualEntry(String clientRecordId, long clientRecordVersion, Device device)` and `getClientRecordVersion()`. No source jar is on disk, so the behaviour text comes from the reference page.
- Verified, reference page read 2026-12-08 (`developer.android.com/reference/kotlin/androidx/health/connect/client/records/metadata/Metadata`), property `clientRecordId`: "There is guaranteed a single entry for any type of data with same client provided identifier for a given client. Any new insertions with the same client provided identifier will either replace or be ignored depending on associated [clientRecordVersion]." Property `clientRecordVersion`: "This determines conflict resolution outcome when there are multiple insertions of the same [clientRecordId]. Data with the highest [clientRecordVersion] takes precedence. [clientRecordVersion] starts with 0."
- So a write with the same id and a higher version replaces; the same version is ignored. The app starts at 1 and writes +1. The distance record (`<id>-distance`) carries the same version.
- Not verified: that it works on the owner's phone and what the Health apps show. Nothing ran on a device.

## Bet

- Metric: finished sessions whose recorded duration is more than 2x the span from the start to the last done set, left uncorrected for more than 1 day.
- Before: 1 (the session of 2026-12-07: 899 minutes against 87 minutes).
- Expected: 0.
- Read date: 2026-12-22.
- Status of the read: not done. The verdict is written on or after the read date.

## Consequences

- Verified by tests: `backend/convex/tests/sessionTimes.test.ts` (schema, the checks, the coach input carries `sessionId`, times and `setTimes`, the card rows, rejections, approve once and idempotent, refusal when the times changed meanwhile), `apps/mobile/test/session_times_test.dart` (the card, the approval sets the phone's copy and queues no save, the rewrite at version 2 with the same record id, no rewrite for unchanged times, switch off writes nothing, never-written session is written at version 1, iPhone writes nothing).
- Not built: a dialog at Finish when the last set is long ago. The owner chose the chat way.
- Open: a record written by the plugin before 2026-12-03 has no client record id, so a rewrite adds a second record (Inferred from ADR-036, Addendum 2026-12-03). An outbox save of the session that is still queued on the phone when the approval runs could send the old times again (Inferred; the server refuses nothing here, the session Edit screen is the normal source of such a queue). The first write of the 899-minute session is not explained by the code: `workoutWriteFor` returns null above 12 hours (`tracker_write_mapping.dart`), so the 15-hour record he saw cannot come from the current code (Verified by reading; the cause is not known).

## Addendum 2026-12-08: Edit with the coach

The owner, in his words: "How can I edit this long session? I'm going to the session screen and I press menu and I see edit and delete. Maybe we should edit with coach there."

- The menu of the session recap screen has "Edit with the coach" as its first choice (before Edit and Delete). It opens a new chat with the context `screen: "session"` and `openSessionId` set to that finished session. No new field: the open session is never a live row in `sessions`, so an open session id adds nothing. The composer is empty, with the hint "What should change?".
- The server adds `sessionInView` to the coach input: the session with its times and the time of each set (`logForPrompt` with times), plus the note. Nothing is added when the session is not his or is gone.
- The coach uses the existing draft actions. Today that is `draft_session_times`. No action edits sets yet.


## Addendum 2026-12-10: a time within 1 minute of a set moves to the set

The owner's words, with a screenshot of the refused draft: "This seems to be not working as intended."

What happened (read from the live data): the last set of the 9 Dec Legs session was at 08:55:47. The coach sees set times to the minute, so it wrote an end of 08:55:00. The check refused it: "a logged set would fall outside the session".

Fix: `snapToSets` runs before the check. A start up to 1 minute after the first set moves to that set. An end up to 1 minute before the last set moves to that set. A bigger gap is still refused.
