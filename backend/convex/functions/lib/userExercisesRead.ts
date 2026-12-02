import type { Doc } from "../_generated/dataModel";
import type { QueryCtx } from "../_generated/server";
import { liveSessionDocs } from "./db";
import { artState, type ExerciseArtState } from "./exerciseArtDb";
import { readableExercise, readableLibrary } from "./exercisesDb";
import { userRows } from "./userExercisesDb";
import { type KnownInfo, knownLookup, possiblySame, usageOf } from "../model/userExercises";

/** What the app reads of one exercise of the person: the person's side, the understanding from the library, the use in sessions, the picture. No user id. */
export interface MyExercise {
  userExerciseId: string;
  myName: string;
  myNote: string | null;
  /** Who set the understanding: "ai" is shown as "The coach understands this as", "person" is the person's own choice. */
  understanding: "ai" | "person";
  exercise: { exerciseId: string; name: string; movement: string; muscles: string[]; equipment: string | null; measure: "time" | null; private: boolean; rev: number } | null;
  timesLogged: number;
  /** The day (YYYY-MM-DD, UTC) of the last session with sets, or null. */
  lastDone: string | null;
  art: ExerciseArtState;
  possiblySameAs: { userExerciseId: string; myName: string }[];
  /** The exercises merged into this one (for an undo). */
  merged: { userExerciseId: string; myName: string }[];
  mergedInto: string | null;
  archived: boolean;
}

const day = (ms: number) => new Date(ms).toISOString().slice(0, 10);

/** The items of the given rows of one person, read in one query. `rows` are the person's rows already read. */
export async function myExercises(ctx: Pick<QueryCtx, "db" | "storage">, userId: string, rows: Doc<"userExercises">[], pick: (r: Doc<"userExercises">) => boolean): Promise<MyExercise[]> {
  const sessions = (await liveSessionDocs(ctx, userId, { order: "asc" })).map((s) => ({ endedAt: s.endedAt, exercises: s.exercises.map((e) => ({ name: e.name, sets: e.sets as unknown[] })) }));
  const use = usageOf(rows, sessions);
  const same = possiblySame(rows);
  const name = new Map(rows.map((r) => [r.userExerciseId, r.myName]));
  const out: MyExercise[] = [];
  for (const r of rows.filter(pick)) {
    const ex = r.exerciseId ? await readableExercise(ctx, userId, r.exerciseId) : null;
    const u = use.get(r.userExerciseId);
    out.push({
      userExerciseId: r.userExerciseId,
      myName: r.myName,
      myNote: r.myNote ?? null,
      understanding: r.understanding,
      exercise: ex ? { exerciseId: ex.exerciseId, name: ex.name, movement: ex.movement, muscles: ex.muscles, equipment: ex.equipment ?? null, measure: ex.measure ?? null, private: ex.ownerUserId !== undefined, rev: ex.rev } : null,
      timesLogged: u?.times ?? 0,
      lastDone: u ? day(u.last) : null,
      art: await artState(ctx, ex, r.nameKeys),
      possiblySameAs: (same.get(r.userExerciseId) ?? []).map((id) => ({ userExerciseId: id, myName: name.get(id)! })),
      merged: rows.filter((m) => m.mergedInto === r.userExerciseId).map((m) => ({ userExerciseId: m.userExerciseId, myName: m.myName })),
      mergedInto: r.mergedInto ?? null,
      archived: r.archivedAt !== undefined,
    });
  }
  return out;
}


/** The coach's facts per logged name key (see `knownLookup`), read for one person. */
export async function knownExercises(ctx: Pick<QueryCtx, "db">, userId: string): Promise<Map<string, KnownInfo>> {
  const rows = await userRows(ctx, userId);
  return knownLookup(rows, await readableLibrary(ctx, userId, rows.map((r) => r.exerciseId)), userId);
}
