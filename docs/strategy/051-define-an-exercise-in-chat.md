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

The input of the `define_exercise` call of 2026-12-07 18:27 held only his words, his name for the exercise ("Flat Abs") and a shortlist of exercises. It held no logged sets. Nothing in his data says how one repetition of "Flat Abs" moves. So the job could not know the movement, and it still offered "Use this". The job is one call with no way to ask. It cannot ask the one question that would fix the gap. (Verified: the stored input of that call in `aiCalls` was read on 2026-12-07, and his sessions, chats and notes were searched for "Flat Abs"; none says how one repetition moves.)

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

## Addendum 2026-12-08: a changed name reaches the open session and the whole log

The owner's words, first: "After I changed the exercise, my session did not get updated." Then, on what should happen: "When I'm changing exercise, I want this exercise to change, and all my previous history needs to be changed. Because I'm editing exercise, I'm not replacing one exercise with another one in the session."

**Measured** (live data, read only, 2026-12-08 08:59, as given to the operator; not re-read for this addendum): the open session held "Rear delts dumbell side raises" (3 planned sets, none done). He approved a draft in the exercise chat that named it "Standing Dumbbell Lateral Raise". The row `ux:1fd0ae54541f771f` then had that `myName`, `nameKeys` of both names and `understanding: "person"`. The open session on the phone, its card, its tab and its picture, and the server `openSession` row, still had the old name.

**Cause** (Verified by reading source on 2026-12-08; the app was not run): approve (`applyExerciseDraft`) and `userExercises:rename` wrote only the `userExercises` row. The sessions, finished and open, hold the exercise name as plain text (ADR-028). Nothing linked the two, and no app code reacted to an applied draft.

**Why this is allowed (ADR-002):** the AI does not write facts. Here the person approves his own edit of his own exercise. The edit renames the exercise; it does not replace one exercise by another. Only the `name` field changes. Sets, done flags, notes, comments, planned sets and times stay. This supersedes my first reading that finished sessions keep the name that was logged.

**Fix, server** (`lib/exerciseRenameDb.ts`, called from `renameRow`, so the approved draft and the plain rename both use it):
- Which entries: those whose name key (`nameKey`, the same as `nameKeys`) is one of the exercise's keys before the change, except the new key. Older names count, so an exercise renamed twice is found under every name it had. A name that only partly matches is not changed. A rename back works. A second approval changes nothing (the draft is `applied`; and a repeated rename finds no match).
- Touched: the `sessions` rows of this person (finished, imported and marked-for-deletion ones; `exercises[].name` and `skipped[].name`), and the `openSession` row (`rev` + 1, `updatedBy: "coach"`, as the other server edits of it). Then `markFactsChanged`, so the read models rebuild.
- Not touched: coach messages, reviews, AI call logs, goals, limits, programs, notes, and workouts already written to Health Connect (they keep their old notes).
- Batching: the open session and the first 40 sessions change in the approving mutation. A full batch schedules `jobs/userExercises:renameInLog` for the next 40, after the last `sessionId` seen. Why: one mutation has write limits, and a session holds many sets; the owner has about 170 sessions, so 4 to 5 batches. The batches are idempotent, so a repeat is safe. Until the last batch has run, the log shows both names for a short time.

**Fix, app:**
- Trigger: the chat message with the draft card turns from open to applied (`CoachStore.onExerciseApplied`). Why this one: the approval is made in that chat, so the chat is followed at that moment, also with the session screen underneath. The list of my exercises is followed only while that screen or the exercise sheet is open, so it is not reliable. A card that is already applied when first read is ignored (an old approval is not replayed).
- `ExerciseRename` and `AppStore.renameExercises` rename the open session and all finished sessions on the phone by the same key rule. The "Name" row of the card gives the old name; any other name of the open session that the server resolves to this exercise counts too.
- Open session: the server renames its copy, and the app renames its own copy at once. Decision: both. The phone wins when it holds an unsent change (ADR-028), so a server-only rename could be written back with the old name by a tick made at that moment; the app's own rename goes out with the new name and the normal `rev`, and a set ticked meanwhile is never overwritten. When the phone has no unsent change it takes the server's copy, which is the same.
- Finished sessions: the live subscription (`watchRecentSessions`, window 200) already brings the server's renamed copies into the log (`mergeRemote` replaces a session whose facts differ). The app also renames its local copies at once, because sessions beyond the window are never refreshed. It queues no outbox write for them (`onSessionEdited` is not called): the server has renamed already, and a queued write of an old session would send a copy that could undo a later change.
- Picture: see the next section. The app keeps the old picture on screen under the new name (`ExerciseArtStore.inherit`) only for the moment before the server answers.

**What matters most, the understanding and the picture.** The owner's words, 2026-12-08: "The most important understanding of the approach of the exercise, including the animation." The plan that follows from them: wherever an exercise is shown, it resolves to the person's exercise and shows its CURRENT understanding and the picture drawn from it.
- Verified by reading source (2026-12-08): the exercise sheet (from the list, from a session card by name, and from history) follows `queries/userExercises` live, by id or by logged name through `nameKeys`. It holds no copy, so it shows the current movement, muscles, equipment and the current art. The session recap shows names only, no movement and no picture. The coach's context reads the exercise by name key from the library row at its current state.
- Not so, before this fix: the session card, tab and carousel read their picture by `queries/exerciseArt:get`, which read only the name-keyed art row. The picture drawn for the exercise at its `rev` (`@exerciseId@rev`) was never shown there, so a corrected exercise showed the old picture. Fix: `get` resolves the name (any name in `nameKeys`, merges followed) to the person's exercise and returns the art of its current `rev`; while that is drawn, the newest ready art of an earlier `rev` of the same exercise; the name-keyed art row only for a name with no exercise of the person, or as the last fallback of the old way (no picture disappears).
- `commands/exerciseArt:request` for a name that belongs to an exercise the person defined (`understanding: "person"` with a library exercise) asks for the art at the exercise's `rev` and makes no name-keyed picture. So a rename draws no second picture.
- Not done: the body-load figure and the load per muscle (`model/rules/load.ts`, `musclesFor`) read a fixed table by exercise name. They do not read the muscles of the person's exercise. This is not a stale copy, but an edit of the muscles does not reach them. A decision is needed.

Tests: `backend/convex/tests/exerciseRenameLog.test.ts` (also: the movement and the art of the new `rev` are found under the old and the new name; the previous `rev` shows while the new one is drawn; no name-keyed art request for the renamed exercise), `apps/mobile/test/exercise_rename_test.dart`.

Open points:
- (Inferred) A phone that is offline with an unsent change of that exercise's old name while another device approves will send the old name back; this is the "phone wins" rule of ADR-028.
- (Inferred) An outbox write already queued for an old session before the approval would put the old name back for that session.
- The load per muscle ignores the muscles of the person's exercise (see above).
- Goals and limits that name the exercise as text keep the old name.

## Addendum 2026-12-08: the Exercise sheet is redesigned

**Review.** The owner reviewed the Exercise sheet on 2026-12-08, with mockups, and approved the result. His words, in order: "So this screen is no good." / "Instead of a huge edit with the coach button, can we have like a link, just like a small text? And I think the last screen, I don't think we need it. It should be always the same. ... edit with the coach should just open ... a chat, like a regular chat in the context of editing this exercise" / "the edit with coach ... a little bit like acidic ... soften the color" / "the coach needs your input is also a little bit too much ... like a notification icon. It is small, noticeable" / "I don't really understand what's the purpose of my note here" (he agreed to remove it) / "icons are below the line, not like a suffix" / "given that it is a bottom sheet, what is the point of cross?" / "I am also not sure about alignment and paddings." / "for the coach's guess ... let's not do kind of the completely separate window. Just highlight the description, and then put ... Yes, that's right." / "let's put yes, that's right on the right, and let's always have this card style on the left one as well." / "Let's keep orange and instead of edit with coach we need a primary action button with proper name, cause here we need not an edit, but a proper create" / "good".

**What changed because of Astra's review of the design** (the findings, as I record them):
- The confirm on a guess asks about the description, not the name. So the link "Yes, that's right" sits inside the card, under the description. It calls the same confirm command as the old "Right".
- Tap areas are 48 px. The "!" badge and the text links have a 48 px tap area, although they look small.
- The "!" matters most in places that show only a name (the My exercises list and the session card), so it shows there too, not only on the sheet.

**Layout (Verified in source and in widget tests on 2026-12-08; not run on a device).** One layout for every exercise, left-aligned on one 20 px edge: drag handle, a small label "EXERCISE", the picture (full width, 224 px high, 2 px ink border, 16 radius), the name. Then by state:
- Confirmed (`understanding: "person"`): a card with the movement text and the muscles and equipment as soft pills, and the link "Edit with the coach ›" under it.
- Guess (`understanding: "ai"` with a movement text): the same card with the label "The coach's guess" and "Yes, that's right" at the bottom right; then the same link.
- Needs input (no movement text; `MyExercise.needsInput`, the one place that decides): a small orange "!" after the last word of the name (in lists and on the session card too), the line "The coach needs your input to describe this exercise." and a blue button "Describe it to the coach". The badge and the button open the exercise chat, as the link does.
- "Archive this exercise" stays at the bottom, with its confirm sheet.
- Removed from the sheet: the note field (the data and the backend stay), the Name field and Rename button, the "Doing a different exercise" paragraph, the Right and "This is not what I do" buttons, and the close button. No bottom sheet has a close button now (see `docs/design.md`).

**Bet.**
- Metric: the owner's complaints about the Exercise sheet.
- Before: 1 (2026-12-08, "So this screen is no good.").
- Expected: 0.
- Read date: 2026-12-21.
- Status of the read: not done. The verdict is written on or after the read date.

## Addendum 2026-12-09: the badge is on the sheet only

The owner, 2026-12-09: "remove icons from chips, and let's only show them on detailed exercise page, so on bottom sheet." The orange "!" shows only on the Exercise sheet, no longer on the session cards, the exercise title or My exercises. See ADR-054.

## Addendum 2026-12-09: the coach prefills the description, and the picture follows it

**The owner's words, 2026-12-09.** On the Exercise sheet of "Glute Drive" (a correct picture of a glute-drive machine, and under it "The coach needs your input to describe this exercise."): "This is very weird. The coach has completely correct image, but doesn't have a description. Let's prefill descriptions, and yeah, it's super stupid that" Then, on the order of the work: "So it should work like this. When I add a new exercise, first and foremost, coach generates a description. They might also just ask me. Probably we need kind of to have it as a chat interface as well. And then they generate an image with that description. This shouldn't work otherwise. I mean, other way around."

**Cause (Verified in source on 2026-12-09; not run live).** The movement text lives on the library exercise (`exercises.movement`), not on the person's exercise row. No job wrote one except `match_exercise` (only when it found no catalogue hit and returned a sentence) and the chat or `correct` (the person's own words). A catalogue exercise has an empty movement (ADR-048). The picture job drew from the name and, when it matched, from the two public photos, so it needed no description. The sheet decides "needs your input" from the movement text alone. So a correct picture and "needs input" went together. Live read by the coordinator on 2026-12-09, 08:40, read only: 80 exercises of the owner, 37 with no link, 19 linked to a catalogue exercise (18 of 18 have no movement), 24 linked to a private exercise (4 of 24 have a movement). That is 76 of 80 with no description.

**The job `describe_exercise`.** New AI job, ADR-004 pipeline. Input, raw data only: the person's name, the linked library exercise (name, equipment, muscles), the equipment text of the places where he logged it, his sets of the last 90 days (date, reps, kg or minutes) and the coach's plan notes that named it. Output: `{known, movement (max 400), muscles (max 8), equipment (max 60)}`. `known: false` when the data does not tell how one repetition goes. No rules per exercise in the prompt. The plain fallback is `known: false`. A call counts in `aiCalls` and `aiUsage` like every job.

**What is written.** With `known: true` the movement, muscles and equipment go to the person's exercise with `understanding: "ai"`, so the sheet shows "The coach's guess" with "Yes, that's right". It never writes a row with `understanding: "person"`, a merged or archived row, or an exercise that has a movement text. It never writes a catalogue row: a new private exercise is made (it keeps the `sourceId` of the catalogue exercise). A private exercise that only this row uses is filled in place. With `known: false` nothing is written and the sheet keeps "needs input"; the button "Describe it to the coach" opens the exercise chat, where the coach asks (this addendum above). The change adds no message of its own.

**Order: description first, then the picture.** `commands/exerciseArt:request` (and every code path that asks for art of a name: the plan, the coach tools) no longer starts a picture for an exercise with no movement text. It schedules `describe_exercise` (once in 10 minutes per row) and the status stays "none". When a description is written (the guess, or the person's words in the chat), the picture is requested then, keyed by the exercise and its `rev`. The picture prompt now carries the movement and the equipment next to the muscles, also when photos are used. A picture that exists stays: no redraw for the guess and none for the backfill.

**How the guess avoids a new picture (Verified by tests).** A picture is asked for only by `correctRow` (the person's words) and by the new description write, and the second only when the exercise has no ready or pending picture. A private exercise is filled in place with no `rev` change, so the picture at that `rev` stays current. A new private exercise gets the old name-keyed picture attached at `rev` 1. "Yes, that's right" (`confirm`) asks for no picture.

**Triggers.** (a) A request for art of a name, which is where an exercise is created or linked. The old hook after `match_exercise` is not used: the match job now runs only for old name-keyed rows. (b) The one-time backfill `jobs/describeExercises:backfill`: pages of 5 exercises, calls 3 s apart, next page after 20 s; it skips rows that are described, decided by the person, merged, archived, or already tried; a second run schedules nothing. The row field `describeTriedAt` marks a tried row.

**Cost.** One chat call per exercise without a description: 76 calls for the owner by the live read above (the fixtures hold no count of his exercises). The pictures that follow cost image calls only for exercises that have no picture yet; the daily cap of 40 new pictures applies, and the rest follow on the next request. Not measured live.

**Consequence to know.** A picture drawn from a person's private exercise belongs to that exercise, so it is no longer one shared picture per name for all users (ADR-039). With one user this changes nothing today.

**Bet.**
- Metric: the owner's user exercises with no movement text.
- Before: 76 of 80 (live read, 2026-12-09, 08:40, by the coordinator).
- Expected: only those the coach cannot tell.
- Read date: 2026-12-16.
- Status of the read: not done. The verdict is written on or after the read date.

