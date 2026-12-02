# ADR-049: Hints in the App

## Status

Accepted for the hint system and the first hint (the owner's words below). The details the owner did not state are Proposed.

## Date

2026-12-02

## Context

The owner said on 2026-12-02: "Also, I want to build any hints in the app. For example, if we notice that user clicks a lot increasing reps or weight, we want to give him a hint that he can do a long tap to increase by 10."

Press and hold on + and − already steps by 10 on reps and kilograms, and by 5 on minutes. Nothing on the screen says so.

## Decision

1. Accepted (owner): the app shows a short hint when it notices the person does something the slow way. The first hint tells about press and hold on + and −.
2. Accepted (owner's request, agent design): a small general hint system. A hint is one registry entry and one trigger call.
   - `HintStore` (`lib/stores/hint_store.dart`) keeps the registry (`hintRegistry`) and one current hint. `offer(id)`, `dismiss()`, `learned(id)`, `hide()`.
   - State per hint (times shown, dismissed, learned) stays on the phone through `HintRepository` (`lib/data/hint_prefs.dart`: shared_preferences and in-memory).
   - `HintCard` (`lib/widgets/hint_card.dart`) is a quiet card with a light bulb, the text and a close button. It is not a dialog and never blocks a tap.
   - It shows right under the open set editor (`belowEditor` of `SetList` and `TimeList`), so the + and − buttons do not move.
3. Proposed (agent details):
   - Trigger: 5 taps on the same + or − button (same direction) within 6 seconds (`TapCounter`, `lib/stores/tap_counter.dart`).
   - A hint shows at most 3 times. One hint shows at a time.
   - Close means never again. Leaving the exercise or the session only hides the hint; it still counts as one show.
   - Press and hold on a stepper marks the hint as learned.
   - The minutes hint `hold_to_step_5min` ("Tip: press and hold + or − to change by 5 minutes.") with the same trigger and rule. The first hint is `hold_to_step_10`.

## Practice

The owner said on 2026-12-02: "Let's also add it as a practice".

Reading of the planner (not the owner's words): this means a rule for future features. When you add a gesture or a shortcut that the screen does not show (press and hold, swipe, double tap), add a hint for it in the same change. The rule is also in the root `CLAUDE.md`.

How to add a hint:
1. Add a `Hint(id, text)` entry to `hintRegistry` in `lib/stores/hint_store.dart`.
2. Call `hints.tapped(key, id)` (counts quick repeats) or `hints.offer(id)` where the app sees the slow way. The session panel does this in `lib/screens/session_parts.dart` (`SessionPanel`).
3. Call `hints.learned(id)` when the person uses the gesture. A widget only exposes a callback (for steppers: `onHoldUsed`).
4. Show `HintCard` where it does not move the controls.

## Bet

- Metric: whether the owner uses press and hold after the hint showed.
- Value before: he did not know about it. This is not proven. His message of 2026-12-02 asks for a hint, which suggests it.
- Expected: he uses it.
- Read date: 2026-12-15. Read by asking the owner, because the app has no usage telemetry.

## Consequences

- Not run: a build on a phone. Tested with unit and widget tests and a fake clock.
- The shown count is kept per phone, not per account.
