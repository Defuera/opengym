# ADR-051: Saying What an Exercise Really Is Happens in the Coach Chat, With a Draft Card

## Status

Accepted for the requirement (the owner's words below, also in `docs/requirements.md`, section "Exercises"). The design details are Proposed: the owner has not confirmed them one by one.

Labels used below: **Verified** means read in source or run in a test. **Inferred** means reasoned, not checked. Nothing here was run on a device, against a deployed backend or with a real AI model.

## Date

2026-12-07

## Context

The owner opened the exercise sheet of his exercise "Flat Abs" and tapped "This is not what I do". He typed: "I'm doing it on the flat floor. That's why I'm calling it flat. Maybe we should come up with a better name." The `define_exercise` job (ADR-048) answered with a card "A new exercise from your words: The exercise is done on a flat floor. The movement, starting position, and ending position of one repetition are not known." and a button "Use this". His words:

- "It's not. This is not a very good edit, is it?"
- "Also, I want this process just to be like a chat. So AI can ask me more questions and I can reply to it. And then when it's ready, it just gives me like a form for approval, like with all the other things that I need to approve. And it can edit the app once, not the app, edit the exercise once I approve."

### What was measured

The input of the `define_exercise` call of 2026-12-07 18:27 held only his words, his name for the exercise ("Flat Abs") and a shortlist of exercises. It held no logged sets. Nothing in his data says how one repetition of "Flat Abs" moves. So the job could not know the movement, and it still offered "Use this". The job is one call with no way to ask. It cannot ask the one question that would fix the gap. (Source: the owner's report of that session and the input of the call as he described it. The call input was not read again for this ADR. Inferred where it goes beyond that.)

## Decision

1. "This is not what I do" opens the normal coach chat (the one chat, ADR-032) in a new thread. The thread has the context `my_exercise` with the id of his own exercise (`userExerciseId`). The pin line at the top names the exercise. The composer is empty, with the hint "What do you really do?". No message is sent for him.
2. The coach turn gets the exercise as raw data (`exerciseInView`): his row (name, note, understanding), the library exercise it points at (movement, muscles, equipment), his logged sets of that exercise from the last 90 days (date, reps, kg, minutes; no computed summary) and the coach text that named it (the plan notes of those sessions and exercises). The prompt gets two short lines on what the new action is for. It has no per-case rules ("raw data, not prompt rules").
3. A new coach action `draft_exercise` makes a DRAFT, like `draft_log`: nothing is written until he approves. The coach asks in its message until it knows how one repetition goes, then drafts. Fields: `exerciseId`, and any of `name`, `movement`, `muscles`, `equipment`, `sameAs`.
4. The draft shows as a card in the chat, in the frame of the log draft card, with old -> new rows. The buttons are Approve and Change something. Approve needs a connection, like every draft card.
5. Approve is plain code with no AI call, once. It writes the change through the same code as `correct` and `rename`, sets `understanding: "person"` (so no match job overrides it) and asks for a new picture at the new `rev`. A second approve changes nothing.
6. The old describe step (`ExerciseDescribe`, `ExerciseCorrection`, the candidate and "Use this" cards) is removed from the app. `commands/defineExercise:define`, `commands/userExercises:correct` and the job `define_exercise` stay on the server for older app builds.

Where each part lives (Verified, read in source on 2026-12-07): `backend/convex/functions/model/exerciseDraft.ts` (schema, view, context), `lib/exerciseDraftDb.ts` (draft and approve), `lib/userExercisesEdit.ts` (shared write code), `jobs/coachTurn.ts` (context into the turn), `commands/messages.ts` (approve branch), `apps/mobile/lib/screens/exercise_chat.dart` (entry).

## Bet

- Metric: exercise corrections he approves, compared with corrections he reports as wrong.
- Before: 2 of 2 attempts on 2026-12-07 gave no usable description (the first card said the movement was not known; the owner called the edit not good).
- Expected: an approved description that he does not report as wrong.
- Read date: 2026-12-21.
- Status of the read: not done. The verdict is written on or after the read date.

## Consequences

- Verified by tests (`backend/convex/tests/exerciseDraft.test.ts`, `apps/mobile/test/exercise_sheet_test.dart`): the context carries the row and the sets; the draft is validated; approve writes, is idempotent and the match job does not override it; a changed movement gets a new `rev` and a new picture key; the entry opens the chat with the context; the card shows and Approve is sent once.
- Not run: the app, a deploy, a real coach call. How well the coach asks the right question is Inferred and is what the bet measures.
- The coach may draft a `sameAs` of a catalogue exercise. A catalogue exercise has an empty movement until someone writes one (ADR-048), so a `sameAs` card shows the name only.
- Open: the draft card does not show the new picture before approval.
- Voice messages carry the context of the thread, so he can answer the coach by voice.
