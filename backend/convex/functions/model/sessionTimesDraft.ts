import { z } from "zod";
import { localTime } from "./ai/jobs/shared";

/**
 * The session times draft of the coach (ADR-053): `draft_session_times` makes a DRAFT of new start and end times for a finished session of the person
 * (he forgot to tap Finish). Nothing is written until the person approves it on the card (lib/sessionTimesDraftDb.ts). Pure code: the schema, the checks,
 * the stored shape and the card view.
 */

export const MIN_SESSION_MS = 60_000;
export const MAX_SESSION_MS = 12 * 3_600_000;

/** An ISO date-time WITH an offset or Z, so a time the model writes is never read in the zone of the server. */
const IsoWithOffset = z
  .string()
  .trim()
  .regex(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2}(\.\d+)?)?(Z|[+-]\d{2}:?\d{2})$/, { message: "an ISO date-time with an offset, e.g. 2026-12-07T18:20:00+01:00" })
  .refine((s) => !Number.isNaN(Date.parse(s)), { message: "not a date-time" });

export const DraftSessionTimesArgs = z
  .object({
    sessionId: z.string().trim().min(1).max(100),
    startedAt: IsoWithOffset.optional(),
    endedAt: IsoWithOffset.optional(),
    why: z.string().trim().min(1).max(200),
  })
  .refine((a) => a.startedAt !== undefined || a.endedAt !== undefined, { message: "startedAt or endedAt is needed" });
export type DraftSessionTimesArgs = z.infer<typeof DraftSessionTimesArgs>;

/** The draft held on the assistant message. Times are ms; `before` is what the session had, for the old -> new rows. */
export interface StoredSessionTimesDraft {
  type: "session_times";
  sessionId: string;
  startedAt: number;
  endedAt: number;
  why: string;
  before: { startedAt: number; endedAt: number; title: string };
  appliedAt?: number;
}

/** The coach reads set times to the minute, so a time it writes can be up to a minute off a set. A start up to 1 minute after the first set moves to
 * that set; an end up to 1 minute before the last set moves to that set. A bigger gap is left for `sessionTimesProblem`. Pure. */
export const SNAP_MS = 60_000;
export function snapToSets(start: number, end: number, setTimes: number[]): { start: number; end: number } {
  if (setTimes.length === 0) return { start, end };
  const first = Math.min(...setTimes);
  const last = Math.max(...setTimes);
  return {
    start: start > first && start - first <= SNAP_MS ? first : start,
    end: end < last && last - end <= SNAP_MS ? last : end,
  };
}

/** Why the new times are not allowed, or null. `setTimes` are the `at` of the done sets of the session. Pure. */
export function sessionTimesProblem(start: number, end: number, setTimes: number[]): string | null {
  if (end <= start) return "the end must be after the start";
  if (end - start < MIN_SESSION_MS) return "the session would last less than 1 minute";
  if (end - start > MAX_SESSION_MS) return "the session would last more than 12 hours";
  if (setTimes.some((t) => t < start || t > end)) return "a logged set would fall outside the session";
  return null;
}

export interface SessionTimesView {
  type: "session_times";
  title: string;
  sessionId: string;
  startedAt: number;
  endedAt: number;
  changes: { label: string; from?: string; to: string }[];
  state: "open" | "applied" | "stale";
}

const dayFmt = (ms: number, timeZone: string) => new Intl.DateTimeFormat("en-GB", { timeZone, day: "numeric", month: "short" }).format(new Date(ms));
const minutes = (a: number, b: number) => `${Math.round((b - a) / 60_000)} min`;

/** "07:46" or "07:46 (8 Dec)" when the day is not the day of `ref`. */
function clock(ms: number, ref: number, timeZone: string): string {
  const day = dayFmt(ms, timeZone);
  return day === dayFmt(ref, timeZone) ? localTime(ms, timeZone) : `${localTime(ms, timeZone)} (${day})`;
}

/** The rows of the card: Start, End, Duration (old -> new) and the reason. Days are shown only when they differ from the old start day. Pure. */
export function sessionTimesView(d: StoredSessionTimesDraft, state: SessionTimesView["state"], timeZone: string): SessionTimesView {
  const ref = d.before.startedAt;
  const changes = [
    { label: "Start", from: clock(d.before.startedAt, ref, timeZone), to: clock(d.startedAt, ref, timeZone) },
    { label: "End", from: clock(d.before.endedAt, ref, timeZone), to: clock(d.endedAt, ref, timeZone) },
    { label: "Duration", from: minutes(d.before.startedAt, d.before.endedAt), to: minutes(d.startedAt, d.endedAt) },
    { label: "Why", to: d.why },
  ];
  return { type: "session_times", title: d.before.title, sessionId: d.sessionId, startedAt: d.startedAt, endedAt: d.endedAt, changes, state };
}

export const sessionTimesDetail = (d: StoredSessionTimesDraft): string => `Session times draft: ${minutes(d.before.startedAt, d.before.endedAt)} -> ${minutes(d.startedAt, d.endedAt)}`;

export const SESSION_TIMES_DONE = "Done. The session times are changed.";
export const SESSION_TIMES_DEFAULT_QUESTION = "Are these the right times?";

/** The `at` of every done set of a session, as raw data for the coach and for the check. */
export function setTimesOf(exercises: { sets: object[] }[]): number[] {
  const out: number[] = [];
  for (const e of exercises) for (const s of e.sets) if (typeof (s as { at?: unknown }).at === "number") out.push((s as { at: number }).at);
  return out;
}
