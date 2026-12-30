import type { ContextItem, Goal, Session } from "../../schema";
import { fmtKg, timeText } from "../../rules/util";
import { timezoneOf } from "../../timezone";

/** Compact, factual view of the log for prompts. */
/** "HH:MM" in a time zone (default: `timezoneOf()`; the callers pass the zone of the user, ADR-039). */
export function localTime(ms: number, timeZone: string = timezoneOf()): string {
  return new Intl.DateTimeFormat("en-GB", { timeZone, hour: "2-digit", minute: "2-digit", hour12: false }).format(new Date(ms));
}

/** An instant as local ISO with the offset of the zone, "2026-12-07T16:47:00+01:00", so the coach reads and writes times with no zone guess. */
export function isoLocal(ms: number, timeZone: string = timezoneOf()): string {
  const p = Object.fromEntries(new Intl.DateTimeFormat("en-GB", { timeZone, hourCycle: "h23", year: "numeric", month: "2-digit", day: "2-digit", hour: "2-digit", minute: "2-digit", second: "2-digit", timeZoneName: "longOffset" }).formatToParts(new Date(ms)).map((x) => [x.type, x.value]));
  const off = (p.timeZoneName ?? "GMT").replace("GMT", "") || "+00:00";
  return `${p.year}-${p.month}-${p.day}T${p.hour}:${p.minute}:${p.second}${off}`;
}

/**
 * `withTimes` (the coach chat, ADR-053) adds the raw times the coach needs to see when a session was really done: the session id, the exact start and end,
 * and the time of each done set that has one. No computed fact.
 */
export function logForPrompt(sessions: Session[], limit = 12, timeZone?: string, withTimes = false) {
  return sessions.slice(-limit).map((s) => ({
    ...(withTimes ? { sessionId: s.id, startedAt: isoLocal(s.startedAt, timeZone), endedAt: isoLocal(s.endedAt, timeZone) } : {}),
    date: new Date(s.endedAt).toISOString().slice(0, 10),
    // Start time and length teach the coach the user's habits (time of day, usual length). Left out when not known:
    // an imported session with no time has the same start and end.
    // The length is given only for a session done in the app: an imported one holds message times, not the true length.
    ...(s.endedAt > s.startedAt || s.source !== "import" ? { start: localTime(s.startedAt, timeZone) } : {}),
    ...(s.endedAt > s.startedAt && s.source !== "import" ? { durationMin: Math.round((s.endedAt - s.startedAt) / 60000) } : {}),
    kind: s.kind,
    type: s.type,
    focus: s.focus,
    ...(s.dayNote?.trim() ? { noteForToday: s.dayNote.trim() } : {}),
    exercises: s.exercises.map((e) => ({ name: e.name, sets: e.sets.map((x) => ("kg" in x ? `${x.reps}x${fmtKg(x.kg)}${x.max ? " max" : ""}` : timeText(x))).join(", "), ...(withTimes && e.sets.some((x) => x.at !== undefined) ? { setTimes: e.sets.flatMap((x) => (x.at !== undefined ? [isoLocal(x.at, timeZone)] : [])) } : {}), ...(e.comment ? { commentFromThePerson: e.comment } : {}) })),
    minutes: s.minutes,
    distanceKm: s.distanceKm,
  }));
}

export const goalsForPrompt = (goals: Goal[]) =>
  goals.map((g) => ({ id: g.id, title: g.title, kind: g.kind, exercise: g.exercise, targetKg: g.targetKg, sessionsPerWeek: g.sessionsPerWeek, status: g.status }));

/** The notes about the person, each with the day it was stored: a body signal of last week weighs more than one of last year. */
export const contextForPrompt = (items: ContextItem[]) => items.filter((c) => c.active).map((c) => ({ topic: c.topic, text: c.text, stored: new Date(c.createdAt).toISOString().slice(0, 10) }));

export { limitsForPrompt } from "../../rules/limits";

/** An activity of the log with its kind and foci, as a prompt carries it. */
export interface KnownActivity {
  type: string;
  kind: "gym" | "activity";
  foci: string[];
}

/** One sentence for every plan-writing prompt: work measured in time uses minutes, not reps. */
export const TIME_RULE = "For work that is measured in time (for example a bike or a hold), use measure time with minutes, not reps.";
