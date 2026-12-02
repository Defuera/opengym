import { ConvexError } from "convex/values";
import type { Doc } from "../_generated/dataModel";
import type { MutationCtx, QueryCtx } from "../_generated/server";
import { ART_NAME_MAX } from "../model/exerciseArt";
import { musclesFor } from "../model/rules/muscles";
import { nameKey, userExerciseIdFor } from "../model/userExercises";
import { ensureCatalogue, makePrivate, readableExercise } from "./exercisesDb";

type Reader = Pick<QueryCtx, "db">;

/** Every row of one person's exercises (a few dozen, a few hundred at most). */
export const userRows = (ctx: Reader, userId: string): Promise<Doc<"userExercises">[]> =>
  ctx.db.query("userExercises").withIndex("by_user_and_userExerciseId", (q) => q.eq("userId", userId)).collect();

export const rowById = (ctx: Reader, userId: string, userExerciseId: string): Promise<Doc<"userExercises"> | null> =>
  ctx.db.query("userExercises").withIndex("by_user_and_userExerciseId", (q) => q.eq("userId", userId).eq("userExerciseId", userExerciseId)).unique();

/** The row of this person's id, or a ConvexError. A row of another user is "not found" (nothing says it exists). */
export async function ownedRow(ctx: Reader, userId: string, userExerciseId: string): Promise<Doc<"userExercises">> {
  const row = await rowById(ctx, userId, userExerciseId);
  if (!row) throw new ConvexError("userExerciseId: not found");
  return row;
}

/** The name as stored: trimmed, inner white space made one space. null when it is empty or over the longest name. */
export function cleanName(raw: string): string | null {
  const name = raw.trim().replace(/\s+/g, " ");
  return name.length >= 1 && name.length <= ART_NAME_MAX ? name : null;
}

/**
 * Makes sure the person has an exercise for this name. Idempotent. A live row that holds the key is returned as it is. A new row gets the id
 * `userExerciseIdFor(key)`, so two phones that make the same new name make the same row. A row archived under that id comes back (its keys that a
 * live row holds meanwhile are dropped, so a key stays in one live row). null when the name is empty or too long.
 */
export async function ensureUserExercise(ctx: MutationCtx, userId: string, rawName: string): Promise<{ row: Doc<"userExercises">; created: boolean } | null> {
  const name = cleanName(rawName);
  if (!name) return null;
  const key = nameKey(name);
  const rows = await userRows(ctx, userId);
  const live = rows.find((r) => r.archivedAt === undefined && r.nameKeys.includes(key));
  if (live) return { row: live, created: false };
  const userExerciseId = userExerciseIdFor(key);
  const old = rows.find((r) => r.userExerciseId === userExerciseId);
  const now = Date.now();
  if (old) {
    const taken = new Set(rows.filter((r) => r.archivedAt === undefined && r._id !== old._id).flatMap((r) => r.nameKeys));
    await ctx.db.patch(old._id, { archivedAt: undefined, nameKeys: [...new Set([key, ...old.nameKeys.filter((k) => !taken.has(k))])], updatedAt: now });
    return { row: (await ctx.db.get(old._id))!, created: false };
  }
  const id = await ctx.db.insert("userExercises", { userId, userExerciseId, myName: name, nameKeys: [key], understanding: "ai", createdAt: now, updatedAt: now });
  return { row: (await ctx.db.get(id))!, created: true };
}

/** Points the row at a library exercise and says who decided. */
export async function pointAt(ctx: MutationCtx, row: Doc<"userExercises">, exerciseId: string, by: "ai" | "person"): Promise<void> {
  await ctx.db.patch(row._id, { exerciseId, understanding: by, updatedAt: Date.now() });
}

/** True when another live row of this person points at this exercise. */
export async function sharedByAnother(ctx: Reader, userId: string, row: Doc<"userExercises">, exerciseId: string): Promise<boolean> {
  const others = await ctx.db.query("userExercises").withIndex("by_user_and_exerciseId", (q) => q.eq("userId", userId).eq("exerciseId", exerciseId)).collect();
  return others.some((o) => o._id !== row._id && o.archivedAt === undefined);
}

/**
 * What the AI understood for a name (the result of match_exercise), saved as `understanding: "ai"`. NEVER touches a row the person decided
 * (`understanding: "person"`) and never a merged row. A catalogue hit links the shared exercise; no hit with a movement sentence makes (or edits, when
 * it is the AI's own private one and no other row uses it) a private exercise. Returns the exercise the picture of the name belongs to, or null.
 */
export async function saveMatch(ctx: MutationCtx, userId: string, key: string, hit: { sourceId: string | null; movement?: string }): Promise<{ exerciseId: string; rev: number } | null> {
  const row = (await userRows(ctx, userId)).find((r) => r.archivedAt === undefined && r.nameKeys.includes(key));
  if (!row || row.understanding === "person" || row.mergedInto !== undefined) return null;
  if (hit.sourceId) {
    const cat = await ensureCatalogue(ctx, hit.sourceId);
    if (!cat) return null;
    if (row.exerciseId !== cat.exerciseId) await pointAt(ctx, row, cat.exerciseId, "ai");
    return { exerciseId: cat.exerciseId, rev: cat.rev };
  }
  const movement = hit.movement?.trim().slice(0, 400);
  if (!movement) return null;
  const own = row.exerciseId ? await readableExercise(ctx, userId, row.exerciseId) : null;
  if (own && own.ownerUserId === userId && !(await sharedByAnother(ctx, userId, row, own.exerciseId))) {
    if (own.movement !== movement) await ctx.db.patch(own._id, { movement, rev: own.rev + 1, updatedAt: Date.now() });
    return { exerciseId: own.exerciseId, rev: own.movement !== movement ? own.rev + 1 : own.rev };
  }
  const made = await makePrivate(ctx, userId, { name: row.myName, movement, muscles: [] });
  await pointAt(ctx, row, made.exerciseId, "ai");
  return { exerciseId: made.exerciseId, rev: made.rev };
}

/**
 * Links a row from the art row of its name, with `understanding: "ai"` (used by the request of art and by the backfill). Never touches a row that has an exercise
 * or that the person decided. A shared exercise on the art row, or its `sourceId`, is linked. With `madePrivate` an art row with neither gets a private exercise
 * with an empty movement (the backfill: the old picture stays attached to it). The art row is attached to the exercise when it was not. Returns true when it linked.
 */
export async function linkFromArt(ctx: MutationCtx, userId: string, row: Doc<"userExercises">, madePrivate: boolean): Promise<boolean> {
  if (row.exerciseId !== undefined || row.understanding === "person" || row.mergedInto !== undefined) return false;
  const key = nameKey(row.myName);
  const art = await ctx.db.query("exerciseArt").withIndex("by_key", (q) => q.eq("key", key)).first();
  if (!art) return false;
  let ex = art.exerciseId ? await readableExercise(ctx, userId, art.exerciseId) : null;
  if (ex && ex.ownerUserId !== undefined && ex.ownerUserId !== userId) ex = null; // never another person's private exercise (readableExercise already refuses it)
  if (!ex && art.sourceId) ex = await ensureCatalogue(ctx, art.sourceId);
  if (!ex && madePrivate && art.exerciseId === undefined) ex = await makePrivate(ctx, userId, { name: row.myName, movement: "", muscles: musclesFor(row.myName).primary.map((m) => m.replace(/_/g, " ")) });
  if (!ex) return false;
  await pointAt(ctx, row, ex.exerciseId, "ai");
  if (art.exerciseId === undefined) await ctx.db.patch(art._id, { exerciseId: ex.exerciseId, rev: ex.rev });
  return true;
}
