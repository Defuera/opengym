import { internal } from "../_generated/api";
import type { MutationCtx } from "../_generated/server";
import { renameEntries } from "../model/exerciseRename";
import { markFactsChanged } from "./factsChanged";

/** Sessions changed per call. A session holds its sets; this keeps one mutation far below the limits. A person with more sessions gets the rest from the job that schedules itself. */
export const RENAME_BATCH = 40;

/**
 * The person's own edit of an exercise name reaches their log (ADR-051 addendum 2026-12-08, the owner's words: "all my previous history needs to be changed").
 * It is not an AI writing facts: the person approved this edit (ADR-002). Only the `name` of an exercise changes (also in `skipped`); sets, notes, comments and plans stay.
 * Touched: the `sessions` rows of the person (finished, imported and marked-deleted ones) and the `openSession` row (`rev` + 1, `updatedBy: "coach"`).
 * Not touched: coach messages, reviews, AI call logs, goals, limits, programs, notes, and the workouts already written to the health store.
 * The open session and the first batch of sessions change in the caller's mutation; the rest follows in `jobs/userExercises:renameInLog`. Idempotent.
 */
export async function renameInLog(ctx: MutationCtx, userId: string, oldKeys: string[], newName: string): Promise<void> {
  if (oldKeys.length === 0) return;
  const keys = new Set(oldKeys);
  const open = await ctx.db.query("openSession").withIndex("by_user", (q) => q.eq("userId", userId)).unique();
  if (open) {
    const ex = renameEntries(open.exercises, keys, newName);
    const sk = open.skipped ? renameEntries(open.skipped, keys, newName) : undefined;
    if (ex.changed || sk?.changed) {
      await ctx.db.patch(open._id, { exercises: ex.list, ...(sk?.changed ? { skipped: sk.list } : {}), rev: open.rev + 1, updatedAt: Date.now(), updatedBy: "coach" });
    }
  }
  await renameSessionsBatch(ctx, userId, keys, newName, undefined);
}

/** One batch of sessions after `after` (a `sessionId`), in the order of the index; schedules the next batch when this one was full. */
export async function renameSessionsBatch(ctx: MutationCtx, userId: string, keys: Set<string>, newName: string, after: string | undefined): Promise<number> {
  const batch =
    after === undefined
      ? await ctx.db.query("sessions").withIndex("by_user_and_sessionId", (q) => q.eq("userId", userId)).take(RENAME_BATCH)
      : await ctx.db.query("sessions").withIndex("by_user_and_sessionId", (q) => q.eq("userId", userId).gt("sessionId", after)).take(RENAME_BATCH);
  let changed = 0;
  for (const s of batch) {
    const ex = renameEntries(s.exercises, keys, newName);
    const sk = s.skipped ? renameEntries(s.skipped, keys, newName) : undefined;
    if (!ex.changed && !sk?.changed) continue;
    await ctx.db.patch(s._id, { exercises: ex.list, ...(sk?.changed ? { skipped: sk.list } : {}) });
    changed++;
  }
  if (batch.length === RENAME_BATCH) await ctx.scheduler.runAfter(0, internal.jobs.userExercises.renameInLog, { userId, keys: [...keys], newName, after: batch[batch.length - 1]!.sessionId });
  else await markFactsChanged(ctx, userId);
  return changed;
}
