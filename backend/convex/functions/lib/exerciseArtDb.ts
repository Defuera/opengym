import { internal } from "../_generated/api";
import type { Doc } from "../_generated/dataModel";
import type { MutationCtx, QueryCtx } from "../_generated/server";
import { EXERCISE_ART_DAILY_MAX, EXERCISE_ART_RETRY_MS } from "./constants";
import { ART_NAME_MAX, artKey } from "../model/exerciseArt";
import { readableExercise } from "./exercisesDb";
import { followMerge, nameKey } from "../model/userExercises";
import { askDescribe } from "./describeDb";
import { ensureUserExercise, linkFromArt, rowById, userRows } from "./userExercisesDb";

/**
 * Makes sure art is on its way for these exercise names (already trimmed, 1..80 characters). The PICTURE WAITS FOR THE DESCRIPTION (ADR-051 addendum 2026-12-09):
 * a name whose exercise has no movement text gets no picture request; `describe_exercise` is scheduled for it (once in 10 minutes) and asks for the picture when it
 * writes a guess. A name that has a picture, or one on its way, stays as it is (existing pictures are never redrawn). A described exercise with none gets
 * a picture drawn from its description (`requestArtForExercise`, which counts against EXERCISE_ART_DAILY_MAX; a failed row older than 24 hours is tried again).
 * Idempotent. The art is SHARED by all users (ADR-039); `userId` is the user the paid image call is counted for (`aiUsage`).
 */
export async function requestExerciseArt(ctx: MutationCtx, userId: string, names: string[]): Promise<void> {
  const seen = new Set<string>();
  for (const raw of names) {
    const name = raw.trim().replace(/\s+/g, " ");
    const key = artKey(name);
    if (!key || key.length > ART_NAME_MAX || seen.has(key)) continue;
    seen.add(key);
    // The person's exercise for this name is made alongside (ADR-048); an art row already linked to a shared exercise gives it the same understanding.
    const mine = await ensureUserExercise(ctx, userId, name);
    if (!mine) continue;
    await linkFromArt(ctx, userId, mine.row, false);
    const row = (await rowById(ctx, userId, mine.row.userExerciseId)) ?? mine.row;
    const ex = row.exerciseId ? await readableExercise(ctx, userId, row.exerciseId) : null;
    // No description: no picture. The coach describes the exercise first (a guess, or the person's words in the chat).
    if (!ex || ex.movement.trim() === "") {
      await askDescribe(ctx, userId, row);
      continue;
    }
    // An exercise the person defined himself has a picture drawn from his understanding, keyed by the exercise and its `rev` (ADR-051 addendum 2026-12-08):
    // no picture is made under the name (a rename must not draw a second picture for the same exercise).
    if (row.understanding !== "person") {
      const state = await artStateOfName(ctx, userId, name);
      if (state.status === "ready" || state.status === "pending") continue;
    }
    await requestArtForExercise(ctx, userId, ex);
  }
}

/** The key of the art row of a library exercise at one `rev`. The "@" sign cannot start a name a person logs in practice; a name-keyed row never has this form for a normal name. */
export const artKeyOfExercise = (exerciseId: string, rev: number): string => `@${exerciseId}@${rev}`;

/**
 * Asks for the picture of a library exercise at its current `rev` (ADR-048). A row at this `rev` that is not failed stays. A failed row older than 24 hours is tried again.
 * A new row counts against the same daily cap as the name-keyed rows. The picture of an earlier `rev` stays until the new one is ready. Idempotent.
 * `userId` is the person the paid image call is counted for.
 */
export async function requestArtForExercise(ctx: MutationCtx, userId: string, ex: Pick<Doc<"exercises">, "exerciseId" | "name" | "rev">): Promise<void> {
  const now = Date.now();
  const key = artKeyOfExercise(ex.exerciseId, ex.rev);
  const row = await ctx.db.query("exerciseArt").withIndex("by_key", (q) => q.eq("key", key)).first();
  if (row && !(row.status === "failed" && row.updatedAt < now - EXERCISE_ART_RETRY_MS)) return;
  const attached = (await ctx.db.query("exerciseArt").withIndex("by_exercise", (q) => q.eq("exerciseId", ex.exerciseId).eq("rev", ex.rev)).collect()).find((r) => r.status === "ready");
  if (attached) return; // a picture of this exercise at this rev exists (a name-keyed one attached by the backfill)
  const budget = EXERCISE_ART_DAILY_MAX - (await ctx.db.query("exerciseArt").withIndex("by_updatedAt", (q) => q.gte("updatedAt", now - EXERCISE_ART_RETRY_MS)).collect()).length;
  if (budget <= 0) return;
  if (row) await ctx.db.patch(row._id, { status: "pending", error: undefined, updatedAt: now });
  else await ctx.db.insert("exerciseArt", { key, name: ex.name, status: "pending", exerciseId: ex.exerciseId, rev: ex.rev, createdAt: now, updatedAt: now });
  await ctx.scheduler.runAfter(0, internal.jobs.exerciseArt.make, { userId, key });
}

export interface ExerciseArtState {
  status: "none" | "pending" | "ready" | "failed";
  url: string | null;
}

/**
 * The picture state of a library exercise for the app: the status of the row at the current `rev`; the url of a ready picture at the current `rev`, else of an
 * earlier `rev` (it shows until the new one is ready), else of the name-keyed row of one of `fallbackKeys` (the old way: no picture disappears).
 */
export async function artState(ctx: Pick<QueryCtx, "db" | "storage">, ex: Pick<Doc<"exercises">, "exerciseId" | "rev"> | null, fallbackKeys: string[]): Promise<ExerciseArtState> {
  const url = async (r: Doc<"exerciseArt"> | undefined) => (r?.status === "ready" && r.storageId ? await ctx.storage.getUrl(r.storageId) : null);
  let status: ExerciseArtState["status"] = "none";
  if (ex) {
    const rows = await ctx.db.query("exerciseArt").withIndex("by_exercise", (q) => q.eq("exerciseId", ex.exerciseId)).collect();
    const now = rows.filter((r) => r.rev === ex.rev);
    const ready = now.find((r) => r.status === "ready");
    if (ready) return { status: "ready", url: await url(ready) };
    status = (now.find((r) => r.status === "pending")?.status ?? now[0]?.status ?? "none") as ExerciseArtState["status"];
    const earlier = rows.filter((r) => r.status === "ready" && (r.rev ?? 0) < ex.rev).sort((a, b) => (b.rev ?? 0) - (a.rev ?? 0))[0];
    if (earlier) return { status: status === "none" ? "ready" : status, url: await url(earlier) };
  }
  for (const key of fallbackKeys) {
    const r = await ctx.db.query("exerciseArt").withIndex("by_key", (q) => q.eq("key", key)).first();
    if (r?.status === "ready") return { status: status === "pending" ? "pending" : "ready", url: await url(r) };
    if (r && status === "none") status = r.status;
  }
  return { status, url: null };
}

/**
 * The picture state of the exercise a logged name belongs to (any of its names, ADR-048). The name resolves to the person's exercise, and its picture is the one of the
 * exercise at its current `rev`; an earlier `rev` shows until the new one is ready. Only a name with no exercise of the person (or one with no library exercise) is read
 * by the name-keyed art row. `key` is the key of the name; a row of the person's exercise adds its other keys as fallback.
 */
export async function artStateOfName(ctx: Pick<QueryCtx, "db" | "storage">, userId: string, name: string): Promise<ExerciseArtState> {
  const key = nameKey(name);
  if (!key) return { status: "none", url: null };
  const rows = await userRows(ctx, userId);
  const holder = rows.find((r) => r.archivedAt === undefined && r.nameKeys.includes(key));
  const row = holder ? followMerge(new Map(rows.map((r) => [r.userExerciseId, r])), holder.userExerciseId) : null;
  const ex = row?.exerciseId ? await readableExercise(ctx, userId, row.exerciseId) : null;
  return artState(ctx, ex, [key, ...(row ? row.nameKeys.filter((k) => k !== key) : [])]);
}
