import type { ImageInput } from "./ai/provider";
import { contextForPrompt, goalsForPrompt, limitsForPrompt, logForPrompt } from "./ai/jobs/shared";
import { CHUNK_CHARS } from "./fileText";
import { entriesForPrompt } from "./entryContext";
import { NO_TRACKER_DATA_FACT, type TrackerForCoach, trackerForPrompt } from "./trackerForCoach";
import type { ContextItem, Entry, FileMeta, Goal, LimitForAi, Session } from "./schema";

export interface CoachContext {
  contextBlock: string;
  sources: string[];
  images: ImageInput[];
}

/** One attached file after the action has read it. `image` is set only when the provider takes images. */
export interface AttachedFile {
  meta: Pick<FileMeta, "name" | "kind">;
  text?: string;
  note?: string;
  image?: ImageInput;
}

/** What the coach may read. The caller bounds every list (ADR-012); `sessions` is oldest first. */
export interface CoachData {
  /** The time zone of the user (ADR-039). Absent: the deployment's zone. */
  timeZone?: string;
  otherThreads: { title: string; summary: string }[];
  sessions: Session[];
  goals: Goal[];
  context: ContextItem[];
  /** The limits with their records, cleared ones too (ADR-033). Optional so old callers keep working. */
  limits?: LimitForAi[];
  /** Log entries of the last week, oldest first. Optional so old callers keep working. */
  entries?: Entry[];
  /** Tracker readings from the phone, newest rows (ADR-036). Optional so old callers keep working. */
  tracker?: TrackerForCoach;
  /** The moment the data was read. Defaults to now. */
  now?: number;
}

/** Port of services/coach-context.ts. Pure. Records what the coach actually read in `sources`. */
export function assembleCoachContext(data: CoachData, files: AttachedFile[], supportsImages: boolean, entryImages: ImageInput[] = []): CoachContext {
  const sources: string[] = [];
  const parts: string[] = [];
  const images: ImageInput[] = [];

  const others = data.otherThreads.filter((t) => t.summary.trim()).slice(0, 8);
  if (others.length) {
    parts.push(`Other threads (summaries):\n${others.map((t) => `- ${t.title}: ${t.summary}`).join("\n")}`);
    for (const t of others) sources.push(`${t.title} thread`);
  }
  if (data.sessions.length) {
    parts.push(`Recent log (oldest first; sessionId, startedAt, endedAt and setTimes are the exact times in the person's zone):\n${JSON.stringify(logForPrompt(data.sessions, 10, data.timeZone, true))}`);
    sources.push("gym log");
  }
  const goals = data.goals.filter((g) => g.status === "active");
  if (goals.length) {
    parts.push(`Active goals:\n${JSON.stringify(goalsForPrompt(goals))}`);
    sources.push("goals");
  }
  const ctx = contextForPrompt(data.context);
  if (ctx.length) {
    parts.push(`Active context notes from the user:\n${JSON.stringify(ctx)}`);
    sources.push("context notes");
  }
  const limits = limitsForPrompt(data.limits ?? []);
  if (limits.length) {
    parts.push(`Limits the user trains around (with the records of the person, when there are any):\n${JSON.stringify(limits)}`);
    sources.push("limits");
  }
  if (data.entries?.length) {
    parts.push(`Log entries from the user, free notes (oldest first):\n${JSON.stringify(entriesForPrompt(data.entries, data.timeZone))}`);
    sources.push("log entries");
  }
  const phone = trackerForPrompt(data.tracker, data.sessions, data.now ?? Date.now(), data.timeZone);
  if (phone) {
    parts.push(`Tracker data from the phone (trackerFromThePhone):\n${JSON.stringify(phone)}`);
    sources.push("tracker");
  } else {
    parts.push(NO_TRACKER_DATA_FACT);
  }
  if (supportsImages && entryImages.length) {
    images.push(...entryImages);
    parts.push("Photos of the log entry or of the exercise comment the person has open are shown to you.");
  }

  for (const f of files) {
    if (f.meta.kind === "image") {
      if (supportsImages && f.image) {
        images.push(f.image);
        parts.push(`Attached image: ${f.meta.name} (shown to you).`);
        sources.push(`file: ${f.meta.name}`);
      } else {
        parts.push(`Attached image: ${f.meta.name} (this AI provider cannot read images; tell the user so).`);
      }
      continue;
    }
    if (f.text) {
      const clipped = f.text.length > CHUNK_CHARS;
      parts.push(`Attached file ${f.meta.name}${clipped ? ` (first ${CHUNK_CHARS} characters)` : ""}:\n${f.text.slice(0, CHUNK_CHARS)}`);
      sources.push(`file: ${f.meta.name}`);
    } else if (f.note) {
      parts.push(`Attached file note: ${f.note}`);
    }
  }
  return { contextBlock: parts.join("\n\n") || "(no other data yet)", sources, images };
}
