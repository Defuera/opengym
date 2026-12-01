# ADR-047: A 3-Second Get-Ready Countdown Before a Timed Set

## Status

Accepted for the countdown itself (the owner's words below). The design details are Proposed, decided by the agent.

## Date

2026-12-01

## Context

The owner said on 2026-12-01, about the Start button of a timed round such as a wall sit: "Let's add a 3 seconds countdown."

## Decision

1. Accepted (owner): when the person taps Start on a timed set, 3 seconds count down first (3, 2, 1). Then the timer runs as before.
2. Proposed (agent details):
   - The number is the constant `getReadySeconds` in `lib/stores/countdown_store.dart`.
   - The big digits show in the card where the running time shows, with the label "Get ready". The button is "Cancel".
   - Cancel stops the lead-in, returns to the idle card and records nothing.
   - The set time, the end sound and notification, and the start tone begin at the go, not at the tap. The entry keeps its planned time, so the 3 seconds are never in it.
   - A light haptic on each number, a stronger one at the go (`HapticFeedback`, no new sound, no new package).
   - The lead-in is cancelled when the person picks another exercise or entry, leaves the session screen, or the app leaves the foreground. A running timer is not changed by this.
   - It applies to every timed set. The app has no separate rest timer.

## Consequences

- Not run: a build on a phone. Tested with widget tests and a fake clock.
