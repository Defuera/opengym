# ADR-052: Import and Export Live in Settings; Export Makes a CSV and Opens the Share Sheet

## Status

Accepted (the owner's words below, also in `docs/requirements.md`, section "A11 Import").

## Date

2026-12-07

## Context

On 2026-12-04 the owner asked: "Give me like CSV formatted export for my exercises over last month." The app had no export, so a CSV was made by hand from the server data. On 2026-12-07 he said: "let's move import/ export to settings". Import was an icon button in the Home header.

## Decision

1. Home has no Import button. Settings has two buttons: Import (opens the import screen) and Export.
2. Export opens a sheet with two choices: "Last month" (the last 30 days) and "Everything". It builds the CSV on the phone from the finished sessions the app already has (no server call), and opens the phone's share sheet with the file `gym-days-exercises-<from>_<to>.csv` (dates YYYY-MM-DD; "Everything" starts at the first session's date). With no session in the period the sheet says "Nothing to export for this period." and shares nothing.
3. The CSV is UTF-8, one row per set, oldest session first, with this header:
   `date,start_time,session_type,focus,exercise,set_number,reps,kg,to_max,failed,minutes,distance_km,note`
   - `date` and `start_time` come from the start time in the phone's local time. `start_time` is empty for an imported session, because its times are not real.
   - A time set has empty `reps` and `kg`, and fills `minutes` and `distance_km`.
   - `to_max` and `failed` are "yes" or empty. `note` is the comment of the exercise.
   - A session with no exercises (an activity) is one row with an empty `exercise`, the minutes and distance of the session, and its note.
   - Cells with a comma, a quote or a line break are quoted.
4. Code: `lib/csv_export.dart` (pure Dart), `lib/data/file_sharer.dart` (the only file that imports `share_plus` and `path_provider`), `lib/screens/export_sheet.dart`.

## Bet

- Metric: exports the owner asks me to make by hand.
- Before: 1 (2026-12-04).
- Expected: 0.
- Read date: 2026-12-21.
- The app does not count exports. The read comes from what the owner asks for in the chat and in messages.
