import { v } from "convex/values";
import { internal } from "../_generated/api";
import { internalMutation, internalQuery } from "../_generated/server";
import { renameSessionsBatch } from "../lib/exerciseRenameDb";
import { readableExercise, toLibrary } from "../lib/exercisesDb";
import { ensureUserExercise, linkFromArt, saveMatch } from "../lib/userExercisesDb";
import sources from "../model/data/exerciseSources.json";
import { type SourceExercise, shortlist } from "../model/exerciseArt";
import { catalogueId } from "../lib/exercisesDb";
import type { DefineExerciseInput } from "../model/ai/jobs/defineExercise";
import { nameKey } from "../model/userExercises";

import { type FileDoc, fileByFileId } from "../lib/files";

/** A shortlist entry as the app sees it. */
export interface DefinedLibrary { exerciseId: string; name: string; movement: string; muscles: string[]; equipment: string | null; private: boolean }

const CATALOGUE = sources.exercises as SourceExercise[];
/** Sessions per backfill call (a session holds its sets: keep it well below the limits of one mutation). */
const BACKFILL_BATCH = 50;

/**
 * ADR-048 migration. Run by the operator, one person at a time:
 *   npx convex run jobs/userExercises:backfill '{"userId":"<the user id>"}'
 * Pages through the person's sessions (oldest first). For every distinct exercise name it makes the person's exercise (`ensure`), and links it to the library
 * through the art row of that name: the `sourceId` gives the catalogue exercise; an art row with none gives a PRIVATE made exercise with an empty `movement`;
 * the old picture is attached to the exercise at its current `rev`. A name with no art row stays unlinked. A row that has an exercise, or that the person
 * decided, is not touched. NO session row is read for writing or changed. Idempotent: a second run changes nothing. Schedules itself for the next page.
 * Returns what this call did; `done` is false while more pages are scheduled.
 */
export const backfill = internalMutation({
  args: { userId: v.string(), cursor: v.optional(v.union(v.string(), v.null())), batch: v.optional(v.number()) },
  handler: async (ctx, { userId, cursor, batch }): Promise<{ names: number; made: number; linked: number; done: boolean }> => {
    const page = await ctx.db.query("sessions").withIndex("by_user_and_endedAt", (q) => q.eq("userId", userId)).paginate({ cursor: cursor ?? null, numItems: Math.max(1, Math.floor(batch ?? BACKFILL_BATCH)) });
    const seen = new Set<string>();
    let made = 0;
    let linked = 0;
    for (const s of page.page) {
      if (s.deletedAt !== undefined) continue;
      for (const e of s.exercises) {
        const key = nameKey(e.name);
        if (!key || seen.has(key)) continue;
        seen.add(key);
        const mine = await ensureUserExercise(ctx, userId, e.name);
        if (!mine) continue;
        if (mine.created) made++;
        if (await linkFromArt(ctx, userId, mine.row, true)) linked++;
      }
    }
    if (!page.isDone) {
      await ctx.scheduler.runAfter(0, internal.jobs.userExercises.backfill, { userId, cursor: page.continueCursor, ...(batch !== undefined ? { batch } : {}) });
      return { names: seen.size, made, linked, done: false };
    }
    return { names: seen.size, made, linked, done: true };
  },
});

/** Saves what match_exercise understood for a name (`understanding: "ai"`; never over a person's choice). Returns the exercise and `rev` the picture belongs to, or null. */
export const applyMatch = internalMutation({
  args: { userId: v.string(), key: v.string(), sourceId: v.union(v.string(), v.null()), movement: v.optional(v.string()) },
  handler: async (ctx, { userId, key, sourceId, movement }): Promise<{ exerciseId: string; rev: number } | null> => saveMatch(ctx, userId, key, { sourceId, ...(movement !== undefined ? { movement } : {}) }),
});

/** The library exercise an art row stands for, for the job that draws it; null when this user may not read it. */
export const libraryRow = internalQuery({
  args: { userId: v.string(), exerciseId: v.string() },
  handler: async (ctx, { userId, exerciseId }) => {
    const row = await readableExercise(ctx, userId, exerciseId);
    return row ? toLibrary(row) : null;
  },
});

/**
 * The input of define_exercise for one exercise of the person: the name, what is understood now, and the shortlist (public catalogue + the person's own private
 * exercises) searched by the name AND the person's words. Reads the person's own rows only; no session, no limit, no record.
 */
export const defineInput = internalQuery({
  args: { userId: v.string(), userExerciseId: v.string(), words: v.string(), fileIds: v.optional(v.array(v.string())) },
  handler: async (ctx, { userId, userExerciseId, words, fileIds }): Promise<{ input: Omit<DefineExerciseInput, "images">; library: Record<string, DefinedLibrary>; files: FileDoc[] } | null> => {
    const row = await ctx.db.query("userExercises").withIndex("by_user_and_userExerciseId", (q) => q.eq("userId", userId).eq("userExerciseId", userExerciseId)).unique();
    if (!row) return null;
    const current = row.exerciseId ? await readableExercise(ctx, userId, row.exerciseId) : null;
    const mine = await ctx.db.query("exercises").withIndex("by_owner", (q) => q.eq("ownerUserId", userId)).collect();
    const pool: SourceExercise[] = [...mine.map((e) => ({ id: e.exerciseId, name: e.name, equipment: e.equipment ?? "", muscles: e.muscles })), ...CATALOGUE.map((e) => ({ ...e, id: catalogueId(e.id) }))];
    const list = shortlist(row.myName, pool, 12, words);
    const library: Record<string, DefinedLibrary> = {};
    const candidates: DefineExerciseInput["candidates"] = [];
    for (const c of list) {
      const own = mine.find((e) => e.exerciseId === c.id);
      const shared = own ? null : await ctx.db.query("exercises").withIndex("by_exerciseId", (q) => q.eq("exerciseId", c.id)).first();
      const movement = own?.movement ?? shared?.movement ?? "";
      library[c.id] = { exerciseId: c.id, name: c.name, movement, muscles: c.muscles, equipment: c.equipment || null, private: own !== undefined };
      candidates.push({ exerciseId: c.id, name: c.name, equipment: c.equipment, ...(movement ? { movement } : {}) });
    }
    const files: FileDoc[] = [];
    for (const id of (fileIds ?? []).slice(0, 4)) {
      const f = await fileByFileId(ctx, userId, id);
      if (f && f.kind === "image") files.push({ fileId: f.fileId, storageId: f.storageId, name: f.name, mime: f.mime, size: f.size, kind: f.kind, createdAt: f.createdAt });
    }
    return { input: { words, myName: row.myName, current: current ? { name: current.name, movement: current.movement } : null, candidates }, library, files };
  },
});

/** The next batch of a rename in the log (`lib/exerciseRenameDb:renameInLog` schedules it). Idempotent: an entry that has the new name is not a match. */
export const renameInLog = internalMutation({
  args: { userId: v.string(), keys: v.array(v.string()), newName: v.string(), after: v.string() },
  handler: async (ctx, { userId, keys, newName, after }): Promise<number> => renameSessionsBatch(ctx, userId, new Set(keys), newName, after),
});
