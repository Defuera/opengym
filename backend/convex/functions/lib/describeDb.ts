import type { Doc } from "../_generated/dataModel";
import { internal } from "../_generated/api";
import type { MutationCtx, QueryCtx } from "../_generated/server";
import { MadeExerciseSchema } from "../model/schema";
import { nameKey } from "../model/userExercises";
import { makePrivate, readableExercise } from "./exercisesDb";
import { pointAt, rowById, sharedByAnother } from "./userExercisesDb";

/** Tries before this time used the first prompt, which said "not known" for common exercises (2026-12-09); they are tried once more. */
const FIRST_PROMPT_UNTIL = Date.parse("2026-12-09T08:00:00Z");

/** True when describe_exercise may still describe this row: live, not merged, the AI's own understanding, never tried, and no movement text on its exercise. */
export async function needsDescription(ctx: Pick<QueryCtx, "db">, userId: string, row: Doc<"userExercises">): Promise<boolean> {
  if (row.archivedAt !== undefined || row.mergedInto !== undefined || row.understanding === "person" || (row.describeTriedAt !== undefined && row.describeTriedAt >= FIRST_PROMPT_UNTIL)) return false;
  const ex = row.exerciseId ? await readableExercise(ctx, userId, row.exerciseId) : null;
  return !ex || ex.movement.trim() === "";
}

const ASK_GAP_MS = 10 * 60_000;

/** True when the row's exercise has a movement text (a description): the picture may be drawn from it. */
export async function isDescribed(ctx: Pick<QueryCtx, "db">, userId: string, row: Doc<"userExercises">): Promise<boolean> {
  const ex = row.exerciseId ? await readableExercise(ctx, userId, row.exerciseId) : null;
  return ex !== null && ex.movement.trim() !== "";
}

/** Schedules describe_exercise for a row that needs it, at most once in 10 minutes. The picture waits for the description (ADR-051 addendum 2026-12-09). Returns true when it scheduled. */
export async function askDescribe(ctx: MutationCtx, userId: string, row: Doc<"userExercises">): Promise<boolean> {
  if (!(await needsDescription(ctx, userId, row))) return false;
  const now = Date.now();
  if (row.describeAskedAt !== undefined && row.describeAskedAt > now - ASK_GAP_MS) return false;
  await ctx.db.patch(row._id, { describeAskedAt: now });
  await ctx.scheduler.runAfter(0, internal.jobs.describeExercises.run, { userId, userExerciseId: row.userExerciseId });
  return true;
}

/**
 * Saves the guess of describe_exercise (ADR-051 addendum 2026-12-09) for a row, as `understanding: "ai"`. NEVER touches a row the person decided, a merged or
 * archived row, or one whose exercise already has a movement text. A private exercise only this row uses is filled IN PLACE with NO `rev` change, so the picture it
 * has stays current (a picture is asked for only by `correctRow` and by the caller of this function, and only when none exists). Any other row (no exercise, a catalogue or shared one) gets a NEW private
 * exercise at `rev` 1 (a catalogue row is never written); the old picture is attached to it when the art row of the name has none. Returns true when it wrote.
 */
export async function saveGuess(ctx: MutationCtx, userId: string, userExerciseId: string, g: { movement: string; muscles: string[]; equipment?: string }): Promise<boolean> {
  const row = await rowById(ctx, userId, userExerciseId);
  if (!row || row.archivedAt !== undefined || row.mergedInto !== undefined || row.understanding === "person") return false;
  const current = row.exerciseId ? await readableExercise(ctx, userId, row.exerciseId) : null;
  if (current && current.movement.trim() !== "") return false;
  const parsed = MadeExerciseSchema.safeParse({ name: row.myName, movement: g.movement, muscles: g.muscles, ...(g.equipment ? { equipment: g.equipment } : {}) });
  if (!parsed.success) return false;
  const made = parsed.data;
  if (current && current.ownerUserId === userId && !(await sharedByAnother(ctx, userId, row, current.exerciseId))) {
    await ctx.db.patch(current._id, { movement: made.movement, ...(made.muscles.length > 0 ? { muscles: made.muscles } : {}), ...(made.equipment && !current.equipment ? { equipment: made.equipment } : {}), updatedAt: Date.now() });
    return true;
  }
  const equipment = made.equipment ?? current?.equipment;
  const ex = await makePrivate(ctx, userId, { ...made, ...(equipment ? { equipment } : {}), muscles: made.muscles.length > 0 ? made.muscles : current?.muscles ?? [] });
  if (current?.sourceId) await ctx.db.patch(ex._id, { sourceId: current.sourceId });
  await pointAt(ctx, row, ex.exerciseId, "ai");
  const art = await ctx.db.query("exerciseArt").withIndex("by_key", (q) => q.eq("key", nameKey(row.myName))).first();
  if (art && art.exerciseId === undefined) await ctx.db.patch(art._id, { exerciseId: ex.exerciseId, rev: ex.rev });
  return true;
}
