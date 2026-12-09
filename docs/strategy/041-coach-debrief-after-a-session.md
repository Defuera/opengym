# ADR-041: The Coach Debrief After a Session: an Evaluation That Ends With a Question

## Status

Accepted

Note: the owner asked for the change in the session of 2026-11-26 (words below). The design details (the facts block, the thresholds, the thread id, the prompt) are the builder's and are not confirmed by the owner. Where this text says "inferred", no source or live check backs it.

## Date

2026-11-26

## Context

After a finished session the app showed a "Coach review": two sentences and up to five lines, one per exercise (`review_session`). The review got no plan, and the prompt told the model to say what moved against last time, with the numbers. The recap screen then listed the same sets below it.

The owner's words (2026-11-26):

- "I'm reading summary and I don't like it. It's boring and it's kind of useless for me."
- "I know what I did during the session. What's the point of repeating it? I need an evaluation, not the summary of what I did. I know what I did, and below, immediately, I see again what I did. What's the point of AI to reiterating to me what I did? That is completely pointless."
- "I want it to be more human. It's like, imagine I would train this coach, and he was like, okay, dude, ... I see that you pushed harder. That's pretty good. I think we can keep it up. Are you sure you didn't feel any pain? How do you feel right now? Maybe we should also like open a chat and have AI ability to ask questions ... it would make sense for me more like, oh wow, dude, that's a big jump. It's pretty good, but are you sure that you feel okay? Or it's like, all right, looks like we're progressing faster than expected. Good job. I think you can be ready for your ski session"
- "what I did bad, what I did good, what I should be looking for next session, maybe some encouragement or maybe some kind of pushing, it's like, oh, you were lazy today or something like that."
- About the recap screen: "Session summary skill screen. Let's put everything upside down. First, let's have a figure go with muscles, then the summary, and then the then the log, because log is less important. I just did it, so I know what I did. Doesn't make sense to put it first. And also, maybe even let's put the AI summary first and then the figurine."

## Decision

The review becomes a debrief: an evaluation in the coach's own voice that ends with one question. The answer opens a chat about that session.

### 1. The plan stays with the finished session

A session may keep the plan it started from (all fields optional; an old session or one without a plan has none):

- `planNote` on the session: the coach's reason for the plan.
- Per exercise `planned`: the sets as the plan had them when the exercise entered the session (reps, kg, max; or minutes, distance). `planNote`: the coach's note of that exercise.
- `skipped`: planned exercises that were removed, or left with no done set (name, measure, planned sets).

Done sets are stored as before. Where the plan is captured: the app copies the plan sets into `planned` when the plan becomes session exercises (`PlanStore.exercisesOf`); the server does the same when the coach adds or replaces an exercise (`toOpenExercise`). The person edits `sets`, never `planned`. `AppStore.finish` and `AppStore.discardExercise` build `skipped`.

### 2. Facts are made by code

`model/reviewFacts.ts` (pure, unit-tested) makes the `facts` of the review input from the whole history of the user:

- per exercise: the best set today; the last earlier session with the same exercise (the same name after trim, case and space folding, no fuzzy match) with its date and best set; the signed change as text ("+5 kg", "+2 reps at the same weight", "same"); `firstTime`; `daysSinceLast`;
- against the plan: per exercise planned and done (sets and top set) with a verdict (more, less, as planned; compared by reps times kg, or minutes); skipped planned exercises; added exercises that were not planned;
- session level: duration, done sets, and the usual of the same activity and focus over 8 weeks (median minutes and sets, and "more / fewer or shorter / about the same" within 20 percent), only with at least 3 such sessions;
- program position when a live program runs on that day: week x of y, sessions done and planned this week (done = every finished session in the program week up to the reviewed day, linked to a program slot or not; changed 2026-11-27 after a live run counted 0), days to the end of the program;
- the person's comments, the session note and the body log entries of that day, word for word.

The prompt says these are the only numbers the model may use. A code check refuses a message with a number that is not in the data, and the model retries once (inferred: this keeps the model from doing arithmetic; not measured).

Not built: "days to the goal date". A goal has no date field; a date written in the goal title ("Ski on 19 December") reaches the model as text only.

### 3. The new review

`review_session` returns `{ message, question? }` instead of `{ summary, changes }`.

- `message`: 2 to 4 short sentences in a natural voice. It evaluates (good, not good, where the person stands against plan, program and goal, one thing to look for next time). It does not read the log back. Praise needs a reason in the facts; a push needs a sign in the facts.
- `question`: one question about what the coach cannot see (pain, how a limited body part took the load, effort, how the person feels, why something was skipped), with 2 to 4 short answers. The answer ids are made in code.
- Fallback: no review. The job stores nothing when the AI gave no valid answer. The old plain-code review (a count of the log) is removed: it was the thing the owner called pointless. Old stored reviews (`summary`, `changes`) are still read and shown.

### 4. The recap order and the chat

The recap screen shows, from the top: the header (date, duration, place), the debrief, the body figure, the log. While the debrief is being written a quiet line holds its place. With no review the slot is empty.

The debrief shows as a coach bubble with the question and its answers. `commands/debrief:open` makes the one chat thread of that session (the thread id comes from the session id, so a second tap finds the first thread). The first message of the thread is the debrief (`message` and `question`). A tap on an answer sends its label as the person's first message; a typed or spoken reply goes through the normal chat composer. The normal `coach_turn` replies, with its normal functions (draft a body log, a limit note, propose a program change). Reopening the recap shows "Continue in chat" once the person answered.

The next plan and the next chat read the newest debrief exchanges of the last 14 days (the question, the answer, the date) as `afterSession`, in the picture of `build_session` and in the input of `coach_turn`.

## Evidence

These findings are from a web search on 2026-11-26, not verified by us:

- A meta-analysis of coach autonomy support (131 samples, N = 38,844) links it most strongly to self-determined motivation.
- Self-efficacy is associated with exercise adherence.
- One small app study (89 active participants) found emotional messages more effective than logical ones.
- A 2020 systematic review found coach and athlete ratings of exertion agree only moderately, so the coach has to ask.
- No study tests the format of a post-session summary.

The design above is our inference from these findings and from the owner's words, not a result of them.

## Consequences

- A session finished with the AI off or failing has no review. The recap shows no debrief.
- The review costs about the same as before (a smaller prompt; no log to read back). Not measured.
- Opening the debrief chat needs a connection. Offline, the app says so and nothing is lost.
- The model may still write a number that is in the data but wrong for the sentence. The check only tests that the number exists in the data.

## Not decided

- Whether the debrief question may be skipped on days with nothing to ask (the prompt allows it; the owner expects a question most days).
- How long a debrief answer counts for the next plan (14 days now).

## Addendum 2026-12-01: the debrief reads the chat of the session

The owner read a live debrief and asked: "Please check the last summary. What do you think about it, especially given the notes that I gave during the session?" and then "improve the prompt for the summary."

Finding (read from the live trace): the review job got facts, goals, notes and limits, but not the chat of the session. The person had told the coach "Can feel it a bit on step down. Started to feel on second set of 15 reps"; the coach advised skipping the leg press and the wall sits; the person did both anyway. The debrief mentioned none of it and said "wow, that's a big jump", a phrase the prompt itself contained.

Change:

- The input of `review_session` gets `sessionChat`, right after `facts`: the messages of every thread with `openSessionId` equal to the session id (not the debrief thread), oldest first, as `{ who, text, changed? }`. Bounds: the last 40 messages, about 6000 characters, one text at most 1200 characters. Omitted when there is no chat. The number check allows the numbers of the chat.
- The prompt starts from the chat (a reported feeling, the advice, what the person then did), asks for the person's own words for a feeling, and no longer contains "wow, that's a big jump". The message is 2 to 5 short sentences, at most 600 characters (was 2 to 4, 450 in the prompt, 500 in the schema).
- Status: the prompt change was asked by the owner. The wording is by the reviewer and is Proposed. In a replay on the real session three times with the chat, all three debriefs named the knee note, the leg press against the advice and the wall sits (replay by the requester, not repeated here).

## Addendum 2026-12-09: the review has parts, and every point justifies itself

The owner read the review of his 8 December upper session and said: "Summaries are still useless. Let's divide them into 3 sections. A short summary of today's section that will notice something like positive or negative. Then, like what was good, what was bad, and then kind of an advice, what to do better next time. What do you think about it? I find it very useless." "It says, next time, keep your bench as planned. Wow, why? I did good on the bench, so I think it's a positive thing." "Yeah, exactly. That not even clear if it's so there's a problem or not, and if then why. It should justify itself."

Finding (read from the live data): the planned bench was [10x20, 6x40, 6x60, 8x70, 7x70, 6x60] and the done bench was [12x20, 6x40, 6x60, 8x70, 6x70, 12x60], with his comment "Wow". The review told him to stick to the planned bench work and gave no reason he could see. The 12x60 last set, double the planned back-off, was not named as good. Cause (inferred from the code): the facts held only a count and the top set of the planned and the done work, not the sets, and the exercise comment sat in a separate list. The model could not see the sets it was judging.

Change:

- The review has four parts: `headline` (one line, max 120, says whether the day went well), `good` and `bad` (0 to 2 points each) and `next` (one point or none). A point is `{ what (max 140, with the numbers), why (max 160) }`; a point with no `why` is refused. The question stays as it was.
- `message` is still stored. Code fills it with the headline and the points written out, so older app builds, the coach context and the debrief chat still have text. An old review has only `message` (or `summary`) and shows as before.
- `facts.exercises[]` now carries `doneSets` (every set as done), `plannedSets` (when the session had a plan) and `commentFromThePerson`. The separate `commentsFromThePerson` list is gone.
- The prompt describes the shape and what each part is for. It adds no rule about what counts as progress; the coach reads the data (raw data, not prompt rules).
- The app shows the headline in bold, then "Good", "Not so good" and "Next time", each point with its reason below it in a muted style; an empty section is hidden. The same card is used on the recap and on Home.

Bet (Proposed): metric = reviews the owner calls useless or wrong. Before = the review of 2026-12-09 and his earlier complaints. Expected = none in two weeks. Read date = 2026-12-23. Verdict to be written then.
