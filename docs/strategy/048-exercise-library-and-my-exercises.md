# ADR-048: An Exercise Library, and My Exercises With the Person's Own Names and Words

## Status

Accepted for the five requirement lines (the owner's words below). The design details are Proposed: the reviewer decided them with an outside model review. The owner has not confirmed them.

Built so far: slice 1, the server (`backend/convex`), and slice 2, the app (the exercise sheet and the "My exercises" screen, see the addendum below). Not built: slice 3 (ids written on new session rows, limits by id).

Labels used below: **Verified** means read in source or run in a test. **Inferred** means reasoned, not checked. Nothing here was run against live data, a deployed backend or a real AI model.

## Date

2026-12-02

## Context

The owner said, on 2026-12-02 (also in `docs/requirements.md`, section "Exercises"):

1. "what I meant by flat abs is not what AI understood. So we need a system to change it."
2. "we will be needing a central library of exercises, and then we might want to allow user to name them differently for themselves, but it should be still the same ID".
3. "they should be [able to] adjust exercise and change it to another, and it should be adjusted across all their sessions".
4. "I want to be able to click on the image ... and then I want to be able to edit the exercise and give it a different explanation of what I'm doing."
5. "a central place with all my exercises that I added in the library, so I can go through them and adjust."

Today (Verified, `schema.ts`, `model/exerciseArt.ts`, before this change): an exercise is only a name string in a session row. Art is one shared table keyed by the lower-cased name. The AI guesses a one-sentence movement from the name, draws from it, and does not store the sentence. The person cannot see or correct the guess. Limits name exercises by name.

## Decision

### Accepted (the owner's words)

The five lines above are the requirement. The rest of this section is the design that answers them. It is Proposed.

### Proposed: the model (Verified in code and tests unless marked)

1. **`exercises`**: the central library. Shared, with no personal data, unless `ownerUserId` is set: then the row is private to that person and no other user reads it. Fields: `exerciseId`, `name`, `movement` (one or two sentences), `muscles[]`, `equipment?`, `measure?`, `sourceId?`, `origin` ("catalogue" or "made"), `ownerUserId?`, `rev`, `createdAt`, `updatedAt`. `rev` goes up by one when name, movement, muscles or equipment change. A catalogue exercise has `exerciseId = "cat:" + sourceId` and is inserted the first time something links to it. A made exercise is always private, with an id `my:` and a random id. Promotion to the shared library is not built.
2. **`userExercises`**: the exercise one person does. Fields: `userExerciseId`, `userId`, `myName`, `nameKeys[]`, `exerciseId?` (the understanding), `understanding` ("ai" or "person"), `myNote?` (at most 600), `mergedInto?`, `adopted?`, `archivedAt?`, times. A name key is exactly `artKey` (lower case, single spaces): nothing merges by itself. A key belongs to at most one live row per person; each command that adds a key checks it.
3. **Resolution** (`model/userExercises.ts:resolveName`): logged name, then key, then the live row that holds it, then `mergedInto` (one hop), then `exerciseId`, then the library row. A private library row of another user is never returned. Sessions are not rewritten, and `exercises[].userExerciseId` is not written (slice 3).
4. **Two different actions, never mixed.** "This is not what I do" is `correct`: it changes what the app understood, so all history follows and weights stay comparable. "From now on I do something else" is a different exercise: the existing swap in a session, which makes or uses another `userExercise`. The server cannot tell the two apart. The app sheet must word them so (slice 2).
5. **Art per library exercise**: `exerciseArt` gains `exerciseId` and `rev`. A picture row of a library exercise has the key `@<exerciseId>@<rev>` and is drawn from the library row (its photos by `sourceId`, its `movement`, its muscles) with no match call. A change of `rev` asks for a new picture through the same daily cap. The older picture shows until the new one is ready. Name-keyed rows stay readable: the old app path `commands/exerciseArt:request` and `queries/exerciseArt:get` is unchanged, and `queries/userExercises` falls back to the name-keyed row.
6. **The AI line** (ADR-002): the AI may set `exerciseId` only with `understanding: "ai"`. Any choice of the person (`confirm`, `correct`) sets `"person"`. After that no job changes it. `myNote` and `myName` are written only by the person.
7. **Limits** keep matching by name (unchanged code path). See finding 6.

### Proposed: details decided in the build (deviations or additions to the design; all Verified in code)

- `userExerciseId` is `"ux:"` and 16 hex characters of two FNV-1a hashes of the name key. The same key always gives the same id. Ids are unique per person, not across people.
- `userExercises.adopted?` is added: the ids of rows that a merge re-pointed from A to the target, so `unmerge` can put them back exactly. The design had only `mergedInto`.
- A catalogue exercise has an empty `movement` until someone writes one. The public list has no movement sentence, and the AI sentence is about the person's name, not about the catalogue entry, so it is not copied there.
- `commands/userExercises:archive` takes `archived?: false` to bring a row back. Typing an archived name again brings its row back too (`ensure`).
- `list` leaves out merged rows; each item shows what was merged into it (`merged`) for an undo.
- `define_exercise` is called through the public action `commands/defineExercise:define`, which returns the proposal and saves nothing. The design named only the job.
- The art row key `@<exerciseId>@<rev>` could collide with a person's logged name that starts with `@` and has exactly that shape. Inferred: not a practical risk. Not guarded.
- Backfill links a name only through its art row. A name with no art row stays unlinked.
- Older-rev art rows and their images are kept (no clean-up).

### Privacy (ADR-039, ADR-015)

- A private exercise and `myNote` are personal data. `userExercises` is in `PER_USER_TABLES` (`lib/userTables.ts`), so the user-id report and the isolation tests cover it. `exercises` is not a per-user table; `PRIVATE_ROWS` in the same file names its owner field and index for any purge or export of one person's data. Verified: today no purge or export helper reads `PER_USER_TABLES` (only the migration report and tests do; `jobs/purge` only erases soft-deleted rows), so nothing else needed a change. A future purge or export must use `PRIVATE_ROWS`.
- `define_exercise` sends only the person's words, the name they use, the current understanding (library name and movement) and a shortlist of catalogue and own private exercises. Verified by a test that seeds a limit, a record, a session note and a `myNote` and checks that none reaches the provider. `myNote` stays out of that job. The coach input (`exercisesTheUserKnows`) carries `myName`, `movement` and `myNote` as facts, with no prompt rule (owner, 2026-11-27: "AI can solve this").

## Findings of the outside review, and the answer

The outside review (`ANSWER-astra.md`, a model, not the owner) named concrete wrong-result states. Its findings are inferences, as are the answers marked Open.

| # | Finding | Answer |
|---|---|---|
| 1 | Two phones offline type the same new name and make two identities. | Answered. The id follows from the name key, so both phones make the same row, and `ensure` is idempotent. A key is in one live row per person. Verified in tests. Two different names for one movement stay two rows; they are suggested as "possibly the same" (folded name) and the person merges them. |
| 2 | A name is reused later for a different movement; the old row keeps the name as an alias. | Open, known gap. Resolution is by name, so every session with that name resolves to one row until session rows carry `userExerciseId` (slice 3). A rename never removes a key. A name that another live row holds is refused. A person who wants two movements must use two names for now. |
| 3 | Undo of a merge leaves the joined aliases. | Answered. A merge never moves keys; undo clears `mergedInto` and restores the rows it re-pointed. Verified in tests (state equal before and after). One limit: if B was itself merged into C before, A went straight to C, and unmerging B alone does not move A back. |
| 4 | A migrated session has only its name, so a spelling that covered two movements cannot be split. | Open. Backfill makes one row per distinct name and changes no session. The history has no data to split it. Slice 3 stops it growing. |
| 5 | Re-pointing a leg-press row to a squat makes "best ever" wrong. | Answered by design, not enforced: `correct` is only for a wrong understanding, so the weights stay the same movement. A real switch is another `userExercise`. The words on the sheet decide whether the person picks the right one (slice 2). Stats by id are not built, so no metric boundary exists yet. |
| 6 | A limit by name keeps matching after the understanding of a row changes. | Open. Concrete state (Inferred from the unchanged code path): a limit with `rules[].exercises: ["Leg Extension"]` matches the logged name "Leg Extension". After `correct` re-points that row to another movement, old sessions keep that name and the limit still matches them. A new name typed for the same movement does not match. Limits stay by name until a later step moves them to `exerciseId`. |
| 7 | A shared catalogue entry is corrected after its art was made. | Partly answered. A person's correction never edits a shared row: it re-points their own row or makes a private one. Picture rows are per (`exerciseId`, `rev`), so a changed `rev` asks for a new picture and the old one shows meanwhile. Open: the policy for a correction of a shared row itself. No code edits a shared row, and no operator tool exists. Who pays for the redraw is open: a request through `correct` counts against the daily cap and the person's usage. |
| 8 | Duplicate private exercises for one movement, or a catalogue entry that is wrong for a person's equipment. | Open. A person fixes their own case with a private exercise. Duplicates across people are accepted. Review, dedupe and promotion are out of scope. |
| 9 | `match_exercise` links a guess before the person approves it. | Answered as a proposal state: the link is a durable write with `understanding: "ai"`. The app must show it as "The coach understands this as ..." with "Right" and "This is not what I do". A choice of the person sets `"person"` and no job changes it later. A test checks that the match job never overrides it. Open for the reviewer: whether this durable AI-tagged link fits ADR-002 (Inferred: ADR-002 names sessions and sets as facts, and this is neither). |

The review also asked whether a separate `userExercises` table is needed. The reviewer kept it, because a row per person holds their name, note and understanding, and a deterministic id fixes finding 1.

## Consequences

- Verified: `npm run typecheck` and `npx vitest run` in `backend/convex` pass; new tests cover resolver, `ensure`, `rename`, `correct`, `merge`/`unmerge`, ownership, privacy, `define_exercise`, `match_exercise`, backfill and art by id.
- Not run: any `npx convex` command, a deploy, the backfill on live data, a real provider call, the app. `_generated/api.d.ts` was edited by hand to list the new modules (as earlier commits did); the reviewer regenerates it on deploy.
- The current app build keeps working unchanged: it asks for art by name, and the new tables fill alongside through `commands/exerciseArt:request`, `ensure` and the match job.
- Order of the next work: slice 2 (app: the sheet from the picture and the "My exercises" screen), then slice 3 (the app writes ids on new session rows; limits by id).

## Addendum: the app behaviour (slice 2)

Status: Proposed. The reviewer and the agent decided these details. The owner has not confirmed them. Verified means a widget test or a screenshot test passes; nothing was run on a device, against the deployed backend or with a real coach call.

- **The sheet.** A tap on the exercise picture in a session opens the exercise sheet for the logged name (`queries/userExercises:get` by `name`). The sheet shows the picture (a tap makes it big or small), the person's name, "The coach understands this as: <library name>" with the movement, or "The coach has no description of this exercise yet." when there is no exercise or no movement text. With `understanding` "ai" it has "Right" (`confirm`) and "This is not what I do". With "person" it has a quiet line "You confirmed this." and a "Change" link. It also has "My note" (`setNote`), "Rename" (`rename`, with the line that only the name changes) and the line that tells the person to swap the exercise in the session when they do something different from now on.
- **No exercise yet.** When the server has no exercise for the name, the sheet asks for one with `ensure` and shows it when the live read answers. When the row has no exercise, the button reads "Describe it" and there is no "Right" (the server refuses `confirm` without an exercise).
- **The correction.** "This is not what I do" and "Change" open one step with the chat composer (text, photos, voice). Send calls `define`; the coach loader shows while it works and waits for the link as the Start flow does. The answer shows up to 3 candidate cards and one card "A new exercise from your words" whose movement text the person can edit. A tap calls `correct` (`pick` or `make`). A failure shows "The coach did not answer." with "Try again" and "Change my words". The text the person wrote becomes `myNote` only when they pick the new exercise from their words and have no note yet (a failed note write is ignored; the correction stays).
- **The picture while it changes.** After `correct` the sheet shows the item's picture (an earlier revision until the new one is ready) with a small "Drawing a new picture" note. The session keeps the picture by name.
- **My exercises.** A row "My exercises" on About me opens the list: search, a "Not checked" filter (off at first), picture, name, library name when it differs, "n times, last <date>", a "Not checked" tag on guesses. "Possibly the same as <name>" has "Merge", which asks first and says which name stays (the one with more sessions, with a way to flip); then `merge`. A merged name shows in the kept exercise as "Also logged as", with "Separate" (`unmerge`, no question: it deletes nothing).
- **Archive** is in the sheet ("Archive this exercise") and asks first. Its text says that the history stays and that typing the name again brings it back. No list of archived exercises is built.
- **`ensure`** is called when a new name is added in a session or in the session edit screen. It never blocks the tap; a failed or offline call is kept and retried when the link comes back.
- **Not built.** The recap of a finished session shows no exercise pictures, so it has no entry to the sheet. No way to see archived exercises. A merge in the list needs the other exercise in the same list.
