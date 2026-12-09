# ADR-043: The Comment on an Exercise Uses the Same Composer as the Chat, With Photos

## Status

Accepted. Builds step 2 of ADR-029 (photos on the comment) and applies the "one interface" rule to the comment sheet.

Note: the owner asked for this on 2026-11-27, with a screenshot of the exercise "Comment" sheet, which was a plain text field with Save: "As I said before, I want like interfaces to be the same. Here I want to be able for comment also to input a photo, a voice message, like all the same things. We should use same interface everywhere, please." He had said earlier (2026-11-24, in `docs/requirements.md`): "chat must be always the same interface. Always text, image, and photo. It should use the same UI always."

## Date

2026-11-27

## Context

The comment on an exercise (ADR-029) was written in `showTextSheet`: one text field and a Save button. It could not take a photo or a voice note, and it looked different from the chat composer, the note edit form and the import screen, which all use `ComposerBar` (ADR-032, ADR-034, ADR-037).

## Decision

- **One composer.** The comment sheet (title "Comment", question "How did it go?") holds the shared `ComposerBar` with the same controls as the chat: text, camera, the "+" menu (several photos from the library), and voice with the live wave. The voice controller is the same one (`VoiceController`, ADR-034): the transcript goes into the text field and nothing is saved until the person presses the send button, which here has the label "Save". No second composer was built. The wiring is in `lib/screens/comment_sheet.dart`; `lib/widgets` stays standalone.
- **What a comment is.** Text plus zero or more photos. Voice is input only: it becomes text and the audio is not stored on the comment. A comment with photos and no text is a comment.
- **Data.** An optional `commentFileIds` (at most 10 file ids) next to `comment` on an exercise, in the open session and in the finished one, both exercise shapes. The files are the person's own, uploaded with the existing path (`commands/files:generateUploadUrl`, `register`). Every read goes through the user's own file rows (`requireUser`, ADR-039). See `docs/api-contract.md`.
- **Offline (ADR-003).** Saving text never waits for the network: the sheet closes at once and the change goes into the open session and its sync, like every other tap. New photos need a connection, as photos of a note do (the note form says "Offline. Notes need a connection to save."): they upload when the person presses Save. Offline, the "+" and the camera stay on screen but do not work, and a quiet line says so ("Offline. The text is saved now. Photos need a connection."). If an upload fails, the sheet stays open with everything typed and says so. No new queue was made: a photo that is not uploaded is not on the comment. (Inferred: this matches the note form, not the chat, whose outbox keeps files by path; a photo outbox for comments was left out to avoid a second sync path.)
- **Show.** The exercise card shows the comment text and small thumbnails of its photos; a tap on a thumbnail opens the photo large in a sheet (there was no photo viewer in the app, so this is the same sheet the exercise picture uses). The session recap shows the same thumbnails under the comment.
- **Deleting.** Removing a photo from an unsent draft asks nothing. Removing a saved photo asks first (`confirmDelete`). Saving an empty text with no photos removes the saved comment, after `confirmDelete`. A removed saved photo is deleted on the server after the comment is saved (best effort; a failure leaves an unused file).
- **Coach.** The comment text is read as before (ADR-029). The photos of the comment on the exercise in view go to the coach with the request, the same way the photos of the entry in view do, at most 4 images in all and only when the provider takes images. The exercise line carries `commentPhotos: n`. An exercise with photos and no text counts as the person's work, so an outside writer keeps it. No prompt rule was added; one context sentence now says "Photos of the log entry or of the exercise comment the person has open are shown to you."
- **Purge.** The purge of a deleted session (ADR-020) erases the files of its comments.

## Not changed

- The session edit screen still keeps a comment and its photos but does not let the person change them.
- The comment is not shown when the exercise comes again (ADR-029).

## Consequences and limits

- Not verified on a device: the camera and library on a phone, a large photo on a slow link, and the sheet with the keyboard open on a small screen. The tests use fake pickers and a fake client.
- A photo picked while online and saved after the link drops fails the upload and stays in the sheet; the person can save the text by removing the photo.
- Other free-text fields that are not the composer are listed in the report of this change, not here.

## Addendum 2026-12-09: every free-words field has voice, photos and files, from one configurable component

The owner wrote on 2026-12-09, with a screenshot of the Start sheet ("Gym", "Anything for today? (optional)") that showed a plain text box with no mic and no attach button: "I want to be able to have normal input here, voice, files, everything. I told you 10 times already." His rule of 2026-11-27 (`docs/requirements.md`) was already: every place where the person writes free words uses the same input as the chat. Only some screens followed it.

On how to build it he said the same day: "Don't need to check all the text fields, just you need to use storybook and components and reuse those storybook components and make them configurable."

### One component, configured

- `ComposerBar` (`lib/widgets/composer_bar.dart`) is the look. It got `minLines` and `maxLines`. A part is on when its callback is given.
- `ComposerOptions` (`lib/widgets/composer_options.dart`) is the configuration: voice, camera, "+", images only, send button, countdown, send label, file limit, text limit, hint, lines. Presets: `chat`, `field` (a screen with its own button), `textAndVoice`.
- `ComposerField` (`lib/screens/composer_field.dart`) is the one connected wrapper. It wires `VoiceController`, the pickers and the strip once. `ComposerController` (`lib/stores/composer_controller.dart`) holds the text, the focus and the files, and uploads them (`uploadAll`; the ids stay the same on a retry, so a file goes up once). No screen makes its own recorder or picker code now: the chat (through `CoachComposerFiles`, which keeps its files in the message store), the comment sheet, the note edit form, and every screen below use it.
- The gallery has the configurations in one list ("Composer configurations") and a story with one switch per part ("Composer knobs"). Test: `test/gallery_composer_test.dart`.

### Audit

"Free words" means the person writes what he wants, in his own words, to the app or the coach. A number, a name or title, a search, or a setting (URL, token, model id) is not.

| Place | Free words | Before | After |
|---|---|---|---|
| Chat (`chat_screen.dart`), exercise chat, log chat | yes | text, voice, camera, "+", countdown | same; now through `ComposerField` (`ComposerOptions.chat`) |
| Comment on an exercise (`comment_sheet.dart`) | yes | text, voice, camera, "+" (photos only) | same, through `ComposerField`; the countdown still saves (ADR-050, kept) |
| Start: note under a type (`start_details.dart`) | yes | text only | text, voice, camera, "+"; photos and files go with the request |
| Start: "Other" (`start_other.dart`) | yes | plain field | same as the note |
| Log by text (`activity_log_form.dart`) | yes | plain field | text, voice, camera, "+"; files go with the log |
| Plan feedback (`proposal_feedback.dart`, in `ProposalCard`) | yes | plain field | takes the composer as `input`. No screen shows it today (checked by search: no caller passes `feedback` to `ProposalCard`), so it is ready for the day one does |
| Note edit form (`entry_form_screen.dart`) | yes | text, camera, "+", no voice | now with voice; the transcript only lands (no countdown), the button saves |
| Session note in the edit screen (`session_edit_screen.dart`) | yes | plain field | text and voice; no files (a session has no file list) |
| Limit rule (`limit_sheets.dart`) | yes | plain field | text and voice; no files (a rule is 120 characters for the coach) |
| Record, "Text, pasted" (`record_sheets.dart`) | no | plain field | unchanged. A record is pasted text kept word for word, and it never goes to an AI provider (ADR-015). A transcript could change the words. Open point for the owner |
| Record title and date, session focus, minutes, kilometres | no | plain | unchanged (names, numbers) |
| Text sheet (`text_sheet.dart`): rename a chat, set reps, kilograms, time | no | plain | unchanged (a title and numbers). All callers checked |
| Search my exercises, exercise picker | no | plain | unchanged (search) |
| Server URL, token, model id (`coach_model_section.dart`, settings) | no | plain | unchanged (settings) |
| Import of files (`import_screen.dart`) | no text | files only | unchanged |

### What each screen does with voice and files

- **Chat, comment:** the transcript lands in the field and the 2-second countdown starts (ADR-050). Send is safe to repeat there.
- **Start note, Start "Other", log by text, plan feedback, note edit form:** "send" would mean "start", "log", "rebuild" or "save", so the countdown is off. The transcript only lands in the field and the person presses the screen's own button. `ComposerOptions.field` has no send button and no countdown. (The note edit form keeps its send button, which saves, with the countdown off.)
- **Session note, limit rule:** text and voice. The camera and "+" are off because the thing has no place for a file. This is the one reason a part may be off.
- **Files that need a connection:** the files upload before the request goes. On Start the loader shows meanwhile; a failed upload makes no request, says "Could not upload the files. No session was made.", and keeps the files. On log by text a failed upload logs nothing and keeps everything typed. The text alone never waits (log by text) as before. Offline, the log form shows "Offline. The text is saved now. Photos and files need a connection." and the "+" and camera do not work.

### Backend: new optional `fileIds`

- `commands/start:request`: `fileIds?: string[]`, at most 10, the person's own files (not voice recordings). Unknown or another user's id is an error. Stored as `startRequests.fileIds`; a rebuild keeps the files of the request it rebuilds and adds the new ones. `jobs/startRequest:build` sends the images (when the provider takes images) and the text of documents (`filesFromThePerson`) to `build_session`, with the photos of the last day's entries.
- `commands/sessions:logText`: `fileIds?: string[]`, same rules. The files go to the `parse_log` job (images and document text). They are not stored on the session.
- Shared checks and loading are in `functions/lib/requestFiles.ts`. Old app builds keep working: the arg is optional.

### Bet

- Metric: the owner's reports of a free-words field without voice or files.
- Before: this report (2026-12-09) and the one of 2026-11-27.
- Expected: 0.
- Read date: 2026-12-23. Write the verdict here.

### Not verified

Verified by tests with fake pickers, a fake recorder and a fake client: the buttons are on each screen, a picked photo uploads once and its id reaches the command, a transcript lands without starting or saving. Not verified on a phone or against the live backend: the real camera, library and microphone, and what the coach does with the photos of a start request or a log text.
