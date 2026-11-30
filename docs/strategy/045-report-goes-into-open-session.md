# ADR-045: What the Person Reports During an Open Session Goes Into That Session

## Status

Proposed. Decided by the agent on 2026-11-30 from one real chat. The owner has not confirmed it.

## Date

2026-11-30

## Context

Evidence (from the task brief that asked for this change; the stored thread data was not read here, so these are reported facts, not re-verified):

- A chat on 2026-11-30 was pinned to an open gym session (the thread had `openSessionId`, the message context had `screen: "exercise"`).
- The person wrote "Just did a warm up with gymnast abs", "35,40,45 And in parallel tricep 15,20,20", "For lats I did 20 reps last set. For tricep 15".
- The coach used `draft_log` with a `session`. On "Done" the code made a SEPARATE saved session (`source: "import"`, id `l-<turn>-s`, zero duration). The open session stayed unchanged. The person ended with two sessions for one workout.

Verified by reading the code on 2026-11-30:

- `applyLogDraft` (`backend/convex/functions/lib/logDraftDb.ts`) always wrote a new session through `writeImportItems` when the draft held a `session`. It did not look at the open session.
- The same message bumps `thread.openSessionId` when the first message of a thread carries `context.openSessionId` (`commands/messages.ts`).

Same chat, other findings fixed in the same change:

- The coach said "I drafted your gymnast abs warm-up without a rep count", but the draft showed 4 x 26. Verified: `withUsualSets` in `logDraftDb.ts` fills an exercise that has no sets with its usual sets. The model does not know that.
- Five `remove_open_exercise` actions were all stored as rejected ("the session changed since the coach read it"), and the stored text still said "I removed the other planned exercises". See "Part B" below.

## Decision

### A. A gym log goes into the open session

When the person presses Done on a draft that holds a gym session, and the thread is pinned to a session (`thread.openSessionId`) that is still the open session now, and the draft time is not earlier than one hour before that session started:

- Code writes the reported sets into the open session. An exercise is matched by name with the same name key that `openSession.ts` already uses (trimmed, lower case, spaces joined). The reported sets fill the not-done slots in order. Sets already done stay as they are. Extra reported sets follow the last set. A planned slot the report does not reach stays planned. An exercise that is not in the session is added with its sets done. An exercise reported with no sets changes nothing.
- Each written set is `done: true` with `at` = the time of Done (the person reports it now; the draft has no per-set time).
- The open session gets `rev + 1`, `updatedBy: "coach"`, so the phone takes the server copy under the existing rule (ADR-028).
- No second session is made. No log entry is made: the person's words repeat the sets, and the finished session is the record. This avoids double counting in the coach picture. (`madeSession` in `model/reviewFacts.ts` only hides body notes that made a session. That rule does not apply here because nothing is made.)
- The reply says "Added to your open session: <summary>." Goals, limits and notes in the same draft are written as before.
- An activity draft (a run, a ride), a draft about an earlier time, or a session that is not open any more: unchanged. Done makes its own session and entry.

How this fits earlier decisions:

- ADR-002 says the AI never writes facts. It does not here. The coach only drafts. The person presses Done. Plain code, with no AI call, writes the sets. This is the same rule as the existing Done path of ADR-032, which writes a session the person approved. The only difference is the place the sets go.
- ADR-018 and ADR-032 (log by text, one chat): the person reports in the chat and approves the draft. Unchanged.
- ADR-028 (the phone wins, the open session lives on the server): the write goes through the same row and rev rule as the other coach writes. The app keeps its own copy if it has unsent changes.
- Inferred, not verified: the app adopts the server copy of a newer rev when it has no unsent local change (`docs/api-contract.md`, open session section). No app build was run against this change.

The coach is told one fact in its prompt: with an open session, a gym session draft is saved into that session on Done. It gets no rule about what to do with this.

### B. Several open-session actions in one turn

Verified (code): `executeActions` applied all actions in one write, but every session action first compared the `rev` the coach read at the START of the turn (`jobs/coachTurn.ts` `input`, before the AI call) with the `rev` at the time of writing (`lib/coachToolsDb.ts`, old `sessionProblem`). Any app save in between made ALL actions fail. `commands/openSession.ts` `put` adds 1 to `rev` on every save, even when nothing changed.

Inferred (no live data read): the app saved the open session while the model was thinking (several seconds), so the first remove already failed. The rev of the first action was stale, not changed by an earlier action of the same turn.

Fix: the turn now also carries a stamp of each exercise and the place as the coach read them (`seen`). A newer `rev` refuses an action only when the exercise it touches (or the place, or the exercise to add after) is not as the coach read it. Without `seen`, and for a whole-session rebuild, a newer `rev` still refuses. The write is still one batch, with one `rev + 1`.

### The text never claims a rejected change

When any action is rejected, code appends "Not done: remove Leg press (the session changed since the coach read it). Ask me again if you still want it." to the stored text. The app already shows each rejected action as "Not changed: <reason>" under the message, so no app change is needed. The model text stays; it is not rewritten.

### C. Usual sets are shown as a fact by code

A draft stores the names of exercises that code filled with usual sets (`usualSets`). The view gives `usualSets: true` on each such exercise, and the draft card shows "usual sets" next to its sets. No prompt rule was added.

## Consequences

- One workout is one session. The person approves each reported set group before it becomes a fact.
- A person who reports sets for an exercise in a different kind (time versus reps) gets the sets in the shape reported (not handled; edge case, unverified in use).
- A thread opened on one session keeps `openSessionId`. A later open session with another id does not receive the log.
- Open: whether the owner wants an entry row kept as well. This ADR leaves it out.
