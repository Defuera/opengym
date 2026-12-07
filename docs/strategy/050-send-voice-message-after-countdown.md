# ADR-050: A Voice Message Sends Itself After a 2-Second Countdown

## Status

Accepted

Note: the owner asked for this on 2026-12-07: "I want to propose an updated way of sending a voice message. So when I input a voice message, when I click a button, I want kind of a timer to start countdown and give it like 1 or 2 seconds before sending it to give a user like an edit button as an ability to edit this message. So I'm recording a message. I'm pressing a button, then I should be able to see the text and kind of a countdown button that either will allow me to edit it or will send it automatically right away. And for the interface, I want just kind of like a progress bar around the edit button to showcase the countdown."

Correction by the owner the same day (2026-12-07): "not a ring inside edit button, it should be buttons border that is a countdown"

## Date

2026-12-07

## Context

ADR-034 put the transcript in the text field and left the send to the person. Every voice message needed a tap on Send. The owner wants the message to go by itself, with a short moment to stop it and change the text.

## Decision

- **A countdown of 2 seconds** (`autoSendDelay` in `lib/stores/auto_send.dart`) starts when a transcript lands in the field. The text goes in as before (after a space when the field holds text).
- **One mark: the Edit button's border.** While it counts, the composer shows an Edit button (pencil, same size, shape and border width as the other composer icon buttons) left of Send. Its own border fills with the accent colour, clockwise from the top centre, from 0 to full over the 2 seconds. The part not yet filled keeps the normal border colour. There is no ring outside the button and no number.
- **Edit** stops the countdown. The mark goes away, the field takes focus, the keyboard opens, the cursor is at the end. From then on the person sends by hand.
- **Send** during the countdown sends at once. The countdown stops, so it sends once.
- **When it ends** the app calls the same send path as the Send button (the chat send, the comment Save, the describe send). Text, photos and the screen context go as for a typed message. The outbox, "Sending…" and "Not sent" behave as before. If that path does not take the message (nothing to send, a screen that is busy), nothing is sent and the text stays.
- **What stops the countdown without sending** (the text stays in the field):
  - the person types in the field or taps into it (a change of the text, its cursor or its focus);
  - a new recording starts;
  - the person opens the attach sheet or the camera, adds a photo, or removes one (the message would change under him);
  - the screen or sheet closes (dispose);
  - the app leaves the foreground (any state but resumed). A phone in a pocket must not send on resume. A stopped countdown does not start again by itself.
- **No countdown on a failed transcript.** The note and "Try again" stay as in ADR-034. When "Try again" gives a text, the countdown starts.
- **Where the timer lives.** `AutoSend` (`lib/stores/auto_send.dart`) owns the timer and the progress (0..1, ticks of 50 ms). The three screens that use the composer (`chat_screen.dart`, `comment_sheet.dart`, `exercise_describe.dart`) start it from their voice callback and pass `countdown` and `onEdit` to `ComposerBar`. `VoiceController` only calls an `onStart` callback when a recording is asked for. The widgets in `lib/widgets` get plain values (`EditRing` takes a progress and a callback).

## Consequences

- This replaces "the transcript lands in the text field to be checked before sending" (requirements R34, 2026-11-25) with the owner's request of 2026-12-07. The text still shows in the field during the countdown.
- A wrong transcript can now go out if the person does not look. The 2 seconds are the only guard; Edit is the way to stop it.
- Countdown ticks rebuild only the composer in the chat.
- The countdown is not tested on a real phone here; the tests use a fake clock.

## Bet

- Metric 1: voice messages sent without a tap on Send (auto-sent), out of all voice messages. Before = 0 (every voice message needed a tap). Expected = most of them.
- Metric 2: reports from the owner of a voice message sent with a wrong text that he could not stop. Before = none (not possible before). Expected = 0.
- Read date: 2026-12-21.
- The app does not count these today and no analytics are added here. The read is therefore the owner's report, unless a counter is added later.

## Addendum 2026-12-07: one button only

The owner's words: "And for the sending button with countdown, it looks good, but no need for two buttons. At this moment, just one button should be displayed, which is first kind of loading because it's transcribing, and then it is edit because you can. So because you will allow user to edit the text"

- The action slot (where Send and the mic sit) holds one button through the whole voice flow. While the recording is read it is a loading button (a spinner in the standard composer button frame). Tapping it cancels the transcription; the separate cancel button is gone. When the text lands it becomes the Edit button with the filling border.
- During the countdown there is no Send button and no mic. Sending at once is no longer possible: waiting 2 seconds sends. This replaces the "Send during the countdown sends at once" line above and the Edit button "left of Send".
- Tap on Edit: the countdown stops, the field takes focus, and the slot shows the normal state (Send when there is text). Every other cancel reason and the failed-transcript note with "Try again" stay as above.
- The exercise describe screen no longer exists; the chat and the comment sheet are the two places that use the composer.
