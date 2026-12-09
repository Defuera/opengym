import { v } from "convex/values";
import { internal } from "../_generated/api";
import { internalAction, internalMutation, internalQuery } from "../_generated/server";
import { needsDescription, saveGuess } from "../lib/describeDb";
import { artStateOfName, requestArtForExercise } from "../lib/exerciseArtDb";
import { runAiJob } from "../lib/ai";
import { readableExercise } from "../lib/exercisesDb";
import { rowById } from "../lib/userExercisesDb";
import { type DescribeExerciseInput, describeExerciseJob } from "../model/ai/jobs/describeExercise";
import { nameKey } from "../model/userExercises";

const DAY = 86_400_000;
const WINDOW_DAYS = 90;
const SETS_MAX = 40;
const PLACES_MAX = 3;
const PLACE_CHARS = 600;
const NOTES_MAX = 5;
const NOTE_CHARS = 300;
/** Rows per backfill batch, and the pause between two calls inside a batch and between two batches (rate limit friendly). */
const BACKFILL_BATCH = 5;
const CALL_GAP_MS = 3_000;
const BATCH_GAP_MS = 20_000;

const day = (ms: number) => new Date(ms).toISOString().slice(0, 10);

/**
 * The input of describe_exercise for one row: raw data only. Null when the row needs no description (see `needsDescription`). Reads this person's rows only:
 * the row, its library exercise, the sessions of the last 90 days that hold one of its names, and the places of those sessions.
 */
export const input = internalQuery({
  args: { userId: v.string(), userExerciseId: v.string() },
  handler: async (ctx, { userId, userExerciseId }): Promise<DescribeExerciseInput | null> => {
    const row = await rowById(ctx, userId, userExerciseId);
    if (!row || !(await needsDescription(ctx, userId, row))) return null;
    const lib = row.exerciseId ? await readableExercise(ctx, userId, row.exerciseId) : null;
    const keys = new Set(row.nameKeys);
    const sessions = await ctx.db.query("sessions").withIndex("by_user_and_endedAt", (q) => q.eq("userId", userId).gte("endedAt", Date.now() - WINDOW_DAYS * DAY)).collect();
    const sets: DescribeExerciseInput["sets"] = [];
    const planNotes: string[] = [];
    const placeIds: string[] = [];
    for (const s of sessions) {
      if (s.deletedAt !== undefined) continue;
      let used = false;
      for (const e of s.exercises) {
        if (!keys.has(nameKey(e.name))) continue;
        used = true;
        const date = day(s.endedAt);
        for (const x of e.sets) sets.push("kg" in x ? { date, reps: x.reps, kg: x.kg } : { date, minutes: x.minutes, ...(x.distanceKm !== undefined ? { distanceKm: x.distanceKm } : {}) });
        if (e.planNote && !planNotes.includes(e.planNote)) planNotes.push(e.planNote.slice(0, NOTE_CHARS));
      }
      if (used && s.placeId && !placeIds.includes(s.placeId)) placeIds.push(s.placeId);
    }
    const places: string[] = [];
    for (const placeId of placeIds.slice(-PLACES_MAX)) {
      const p = await ctx.db.query("places").withIndex("by_user_and_placeId", (q) => q.eq("userId", userId).eq("placeId", placeId)).unique();
      if (p && p.text.trim()) places.push(p.text.slice(0, PLACE_CHARS));
    }
    return {
      myName: row.myName,
      library: lib ? { name: lib.name, ...(lib.equipment ? { equipment: lib.equipment } : {}), muscles: lib.muscles } : null,
      places,
      sets: sets.slice(-SETS_MAX),
      planNotes: planNotes.slice(-NOTES_MAX),
    };
  },
});

/** Saves the answer: the guess when `guess` is given (see `saveGuess`), and marks the row as tried either way. After a guess it asks for the picture when the exercise has none. Returns true when a guess was written. */
export const apply = internalMutation({
  args: { userId: v.string(), userExerciseId: v.string(), guess: v.optional(v.object({ movement: v.string(), muscles: v.array(v.string()), equipment: v.optional(v.string()) })) },
  handler: async (ctx, { userId, userExerciseId, guess }): Promise<boolean> => {
    const wrote = guess ? await saveGuess(ctx, userId, userExerciseId, guess) : false;
    const row = await rowById(ctx, userId, userExerciseId);
    if (row) await ctx.db.patch(row._id, { describeTriedAt: Date.now() });
    // The picture is drawn from the description, so it is asked for now, unless the exercise has a picture (or one is on its way): existing pictures stay.
    if (wrote && row) {
      const art = await artStateOfName(ctx, userId, row.myName);
      const exerciseId = (await rowById(ctx, userId, userExerciseId))?.exerciseId;
      const lib = exerciseId ? await readableExercise(ctx, userId, exerciseId) : null;
      if (lib && art.status !== "ready" && art.status !== "pending") await requestArtForExercise(ctx, userId, lib);
    }
    return wrote;
  },
});

/**
 * Describes one exercise of the person (job `describe_exercise`). Does nothing when the row needs no description. A `known: false` answer, or the plain
 * fallback, writes nothing; an answer of the model marks the row as tried, a fallback (provider off or failed) does not, so it can be tried again.
 * Never throws. The call is stored and counted like every AI job (`aiCalls`, `aiUsage`; `ref` = the exercise id).
 */
export const run = internalAction({
  args: { userId: v.string(), userExerciseId: v.string() },
  handler: async (ctx, { userId, userExerciseId }): Promise<void> => {
    try {
      const data = await ctx.runQuery(internal.jobs.describeExercises.input, { userId, userExerciseId });
      if (!data) return;
      const r = await runAiJob(ctx, userId, describeExerciseJob, data, { ref: userExerciseId, timeoutMs: 30_000 });
      if (r.path !== "ai") return;
      const o = r.value;
      await ctx.runMutation(internal.jobs.describeExercises.apply, { userId, userExerciseId, ...(o.known && o.movement ? { guess: { movement: o.movement, muscles: o.muscles, ...(o.equipment ? { equipment: o.equipment } : {}) } } : {}) });
    } catch (e) {
      console.error(`[describe] failed: ${(e as Error).message.slice(0, 200)}`);
    }
  },
});

/**
 * One-time backfill, run by the operator after the deploy, one person at a time:
 *   npx convex run jobs/describeExercises:backfill '{"userId":"<the user id>"}'
 * Walks the person's exercises in pages of 5. A row that needs a description (see `needsDescription`) gets a `run`, spaced 3 s apart; the next page is scheduled
 * 20 s later. Idempotent: a described or tried row is skipped, so a second run schedules nothing. Returns what this call scheduled; `done` is false while more pages follow.
 */
export const backfill = internalMutation({
  args: { userId: v.string(), cursor: v.optional(v.union(v.string(), v.null())), batch: v.optional(v.number()) },
  handler: async (ctx, { userId, cursor, batch }): Promise<{ scheduled: number; done: boolean }> => {
    const page = await ctx.db.query("userExercises").withIndex("by_user_and_userExerciseId", (q) => q.eq("userId", userId)).paginate({ cursor: cursor ?? null, numItems: Math.max(1, Math.floor(batch ?? BACKFILL_BATCH)) });
    let scheduled = 0;
    for (const row of page.page) {
      if (!(await needsDescription(ctx, userId, row))) continue;
      await ctx.scheduler.runAfter(scheduled * CALL_GAP_MS, internal.jobs.describeExercises.run, { userId, userExerciseId: row.userExerciseId });
      scheduled++;
    }
    if (!page.isDone) await ctx.scheduler.runAfter(BATCH_GAP_MS, internal.jobs.describeExercises.backfill, { userId, cursor: page.continueCursor, ...(batch !== undefined ? { batch } : {}) });
    return { scheduled, done: page.isDone };
  },
});
