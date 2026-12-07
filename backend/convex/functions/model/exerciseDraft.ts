import { z } from "zod";
import { MOVEMENT_MAX, MUSCLES_MAX } from "./schema/exercise";
import { type LibraryExercise, type UserExerciseRow, followMerge, nameKey } from "./userExercises";

/**
 * The exercise draft of the coach (ADR-051): `draft_exercise` makes a DRAFT of what an exercise of the person really is. Nothing is written until
 * the person approves it on the card (lib/exerciseDraftDb.ts). Pure code: the schema, the stored shape, the card view and the context the coach reads.
 */

/** The arguments of the action. A field over its limit makes the whole action invalid (house style). At least one field besides the id is needed. */
export const DraftExerciseArgs = z
  .object({
    exerciseId: z.string().trim().min(1).max(100),
    name: z.string().trim().min(1).max(60).optional(),
    movement: z.string().trim().min(1).max(MOVEMENT_MAX).optional(),
    muscles: z.array(z.string().trim().min(1).max(40)).max(MUSCLES_MAX).optional(),
    equipment: z.string().trim().min(1).max(60).optional(),
    sameAs: z.string().trim().min(1).max(100).optional(),
  })
  .refine((a) => a.name !== undefined || a.movement !== undefined || a.muscles !== undefined || a.equipment !== undefined || a.sameAs !== undefined, { message: "a change is needed" });
export type DraftExerciseArgs = z.infer<typeof DraftExerciseArgs>;

/** What the exercise was when the draft was made, so the card can show old -> new. */
export interface ExerciseBefore {
  name: string;
  movement: string;
  muscles: string[];
  equipment?: string;
}

/** The draft held on the assistant message. `exerciseId` is the person's exercise id (`userExerciseId`). `sameAsName` is the name of the shared exercise `sameAs`. */
export interface StoredExerciseDraft {
  type: "exercise";
  exerciseId: string;
  name?: string;
  movement?: string;
  muscles?: string[];
  equipment?: string;
  sameAs?: string;
  sameAsName?: string;
  before: ExerciseBefore;
  appliedAt?: number;
}

export interface ExerciseChange {
  label: string;
  from?: string;
  to: string;
}

export interface ExerciseView {
  type: "exercise";
  title: string;
  changes: ExerciseChange[];
  state: "open" | "applied" | "stale";
}

const list = (m: string[]) => m.join(", ");

/** The rows of the card: only the fields that change, with the old value where there was one. Pure. */
export function exerciseChanges(d: StoredExerciseDraft): ExerciseChange[] {
  const out: ExerciseChange[] = [];
  const row = (label: string, from: string | undefined, to: string) => out.push({ label, ...(from ? { from } : {}), to });
  if (d.name !== undefined) row("Name", d.before.name, d.name);
  if (d.sameAs !== undefined) row("Same as", undefined, d.sameAsName ?? d.sameAs);
  if (d.movement !== undefined) row("Movement", d.before.movement, d.movement);
  if (d.equipment !== undefined) row("Equipment", d.before.equipment, d.equipment);
  if (d.muscles !== undefined) row("Muscles", list(d.before.muscles), list(d.muscles));
  return out;
}

export function exerciseView(d: StoredExerciseDraft, state: ExerciseView["state"]): ExerciseView {
  return { type: "exercise", title: d.name ?? d.before.name, changes: exerciseChanges(d), state };
}

export const exerciseDetail = (d: StoredExerciseDraft): string => {
  const parts = exerciseChanges(d).map((c) => c.label.toLowerCase());
  const s = `Exercise draft: ${parts.join(", ")}`;
  return s.length <= 120 ? s : `${s.slice(0, 119)}…`;
};

export const EXERCISE_DONE = "Done. The exercise is changed.";
export const EXERCISE_DEFAULT_QUESTION = "Is this what you do?";

/** The fields of a draft that differ from what the exercise is now: a field equal to the old value is dropped. Pure. */
export function onlyChanges<T extends Pick<StoredExerciseDraft, "name" | "movement" | "muscles" | "equipment" | "sameAs">>(a: T, before: ExerciseBefore): T {
  const same = (x: string | undefined, y: string | undefined) => (x ?? "").trim().toLowerCase() === (y ?? "").trim().toLowerCase();
  const out = { ...a };
  if (out.name !== undefined && same(out.name, before.name)) delete out.name;
  if (out.movement !== undefined && same(out.movement, before.movement)) delete out.movement;
  if (out.equipment !== undefined && same(out.equipment, before.equipment)) delete out.equipment;
  if (out.muscles !== undefined && list(out.muscles).toLowerCase() === list(before.muscles).toLowerCase()) delete out.muscles;
  return out;
}

/** The days the coach reads back for an exercise in view. */
export const EXERCISE_DAYS = 90;
const DAY = 86_400_000;

interface SessionLike {
  endedAt: number;
  planNote?: string;
  exercises: { name: string; sets: object[]; planNote?: string; comment?: string }[];
}

/**
 * The exercise in view for the coach turn, as raw data (ADR-051, "raw data, not prompt rules"): the person's row, the library exercise it points at,
 * every logged set of the exercise in the last 90 days (date, reps, kg, minutes; names that resolve to the row, merged rows included) and the coach text
 * that named it (the plan note of those sessions and of the exercise). No computed summary. Pure.
 */
export function exerciseInView(row: UserExerciseRow, rows: UserExerciseRow[], library: LibraryExercise | null, sessions: SessionLike[], now: number) {
  const byId = new Map(rows.map((r) => [r.userExerciseId, r]));
  const byKey = new Map<string, string>();
  for (const r of rows) if (r.archivedAt === undefined) for (const k of r.nameKeys) if (!byKey.has(k)) byKey.set(k, r.userExerciseId);
  const logged: { date: string; sets: { reps?: number; kg?: number; minutes?: number; distanceKm?: number }[] }[] = [];
  const coachSaid: { date: string; text: string }[] = [];
  for (const s of sessions) {
    if (s.endedAt < now - EXERCISE_DAYS * DAY) continue;
    for (const e of s.exercises) {
      const holder = byKey.get(nameKey(e.name));
      if ((holder ? followMerge(byId, holder) : null)?.userExerciseId !== row.userExerciseId) continue;
      const date = new Date(s.endedAt).toISOString().slice(0, 10);
      if (e.sets.length > 0) logged.push({ date, sets: e.sets.map((x) => pickSet(x as Record<string, unknown>)) });
      for (const text of [s.planNote, e.planNote]) if (text?.trim()) coachSaid.push({ date, text: text.trim() });
    }
  }
  return {
    userExerciseId: row.userExerciseId,
    myName: row.myName,
    ...(row.myNote ? { myNote: row.myNote } : {}),
    understanding: row.understanding,
    ...(library ? { libraryExercise: { exerciseId: library.exerciseId, name: library.name, movement: library.movement, muscles: library.muscles, ...(library.equipment ? { equipment: library.equipment } : {}) } } : {}),
    loggedLast90Days: logged,
    coachTextThatNamedIt: coachSaid,
  };
}

function pickSet(x: Record<string, unknown>) {
  const n = (k: string) => (typeof x[k] === "number" ? (x[k] as number) : undefined);
  return { ...(n("reps") !== undefined ? { reps: n("reps") } : {}), ...(n("kg") !== undefined ? { kg: n("kg") } : {}), ...(n("minutes") !== undefined ? { minutes: n("minutes") } : {}), ...(n("distanceKm") !== undefined ? { distanceKm: n("distanceKm") } : {}) };
}
