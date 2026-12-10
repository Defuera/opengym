# ADR-054: A New Start Finishes an Old Open Session at Its Last Set

## Status

Accepted (the owner's words below, also in `docs/requirements.md`, section "Session screen").

Labels used below: **Verified** means read in source or run in a test. **Inferred** means reasoned, not checked. Nothing here was run on a device or against a deployed backend.

## Date

2026-12-09

## Context

The owner, 2026-12-09: "I just started a new session. First of all, for some reason, it shows me not the first exercise, but like almost the last one. Second of all, remove icons from chips, and let's only show them on detailed exercise page, so on bottom sheet. And the last one, please check the generated session ... I did bench press yesterday and I want to do leg work today ... I'm kind of surprised that it didn't generate the leg workout."

Then, after the cause was found: "Okay, so the bug then is that I clicked start new session, and then it was generating for a long time, and then it showed me an old session. Let's just finish an old session if user clicks start new session, or let's ask finish previous session. Let's like have a dialogue, but don't do that."

### Measured

Live data, read only, 2026-12-09, as given to the operator (not re-read for this ADR):
- The start request of 2026-12-09 08:11 ("1 hour before work. Yesterday still felt my knee from before. Today is ok I think") has status ready and a proposal with focus "Legs". The coach did plan legs.
- The open session on the server was still the session started 2026-12-08 08:37 (focus Upper) with done sets (Bench Press 6, Biceps curl lateral 2 and more). He never finished it.
- A similar case happened on 2026-12-07 (a forgotten finish).

### Cause

Verified in `apps/mobile/lib/store.dart`, `begin()`: an open session with a done set was resumed, and the new start was dropped. The new Legs plan was lost, and the old session reopened on its first exercise with an undone set (`openIndex()`), which looked like "almost the last one".

## Decision

1. `AppStore.begin` finishes an open session that has a done set, before the new session begins: `endedAt` is the time of its last done set (the latest set `at`; now when no set has a time). It uses the normal `finish` path (save, outbox, review, Health). A session with no done set is replaced as before.
2. The check happens when the new session begins, not when the request is sent. A request that fails or is cancelled finishes nothing.
3. The app says it in one line (a snack bar): "Your session from <weekday d MMM> was finished at HH:MM." ("from today" on the same day).
4. No dialogue and no "Continue it" choice (the owner's second message).
5. A new session opens on its first exercise (`_select(0)`; test added). An opened old session still opens on its first exercise with an undone set.
6. Home: when the open session's last done set is more than 3 hours old, the "Resume" button has a second line "Last set <weekday HH:MM>. Finish it?" with a text action "Finish". It asks first ("Finish the session at HH:MM, the time of its last set?") and then finishes at the last set.
7. The orange needs-input "!" shows only on the Exercise sheet (ADR-051 addendum). `NeedsInputBadge` and `MyExercise.needsInput` stay.

## Bet

- Metric: start requests answered "ready" whose plan was not opened because an old session was open.
- Before: 1 (2026-12-09 08:11).
- Expected: 0.
- Read date: 2026-12-23.
- Status of the read: not done. The verdict is written on or after the read date.

## Consequences

- A session he forgot is saved with the time of his last set, so its length is true, and Health gets that length.
- A person who started a session by mistake and logged a set cannot "continue" it from a new start. He can still continue a finished session for the continue window (`canContinue`).
- Inferred: the rule also finishes a session that he paused on purpose with done sets, when he starts another one. That is what he asked for.

## Addendum 2026-12-10: every finish ends at the last set

The owner's words: "Yep, we should finish session when the last exercise is marked, not when finish session button is pressed."

`AppStore.finish` now saves the end time as the time of the last done set (`lastSetAt`). When no done set has a time, it saves the current time. A caller can still pass an explicit end time. The session screen does not close on its own when the last set is marked: he can still add a set or an exercise. The Finish button only saves the session.

Consequence: a session that he finishes late, for example at home, has its true length in the log and in Health.
