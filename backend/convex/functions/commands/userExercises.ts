import { ConvexError, v } from "convex/values";
import { mutation } from "../_generated/server";
import { requireUser } from "../lib/auth";
import { requestArtForExercise } from "../lib/exerciseArtDb";
import { editPrivate, exerciseForPick, makePrivate, readableExercise } from "../lib/exercisesDb";
import { cleanName, ensureUserExercise, linkFromArt, ownedRow, pointAt, sharedByAnother, userRows } from "../lib/userExercisesDb";
import { ART_NAME_MAX } from "../model/exerciseArt";
import { MadeExerciseSchema, NOTE_MAX } from "../model/schema";
import { followMerge, nameKey } from "../model/userExercises";

/**
 * The commands of "my exercises" (ADR-048). Every one takes the exercise by `userExerciseId` and checks that the row is the caller's:
 * a row of another user is "not found". A merged row takes no change but `unmerge` and `archive`.
 */

const notMerged = (row: { mergedInto?: string }): void => {
  if (row.mergedInto !== undefined) throw new ConvexError("userExerciseId: this exercise is merged into another; unmerge it first");
};

/**
 * Makes sure the person has an exercise for a name (1..80 after trim). Idempotent; the id of a new row follows from the name, so two phones that type the same
 * new name make ONE row. Called by the app when a new name is typed. An art row of that name already linked to a shared exercise gives the new row the same
 * understanding (`understanding: "ai"`). Returns the row's id, its name, and whether this call made it.
 */
export const ensure = mutation({
  args: { token: v.string(), name: v.string() },
  handler: async (ctx, { token, name }): Promise<{ userExerciseId: string; myName: string; created: boolean }> => {
    const userId = await requireUser(ctx, token);
    const made = await ensureUserExercise(ctx, userId, name);
    if (!made) throw new ConvexError(`name: must be 1 to ${ART_NAME_MAX} characters`);
    await linkFromArt(ctx, userId, made.row, false);
    return { userExerciseId: made.row.userExerciseId, myName: made.row.myName, created: made.created };
  },
});

/**
 * Sets what the person calls the exercise. The new name becomes a key of the row and the old keys stay, so the logged history still resolves.
 * A name that another live exercise of the person already holds is refused (merge them instead). The exercise is still the same exercise.
 */
export const rename = mutation({
  args: { token: v.string(), userExerciseId: v.string(), myName: v.string() },
  handler: async (ctx, { token, userExerciseId, myName }): Promise<null> => {
    const userId = await requireUser(ctx, token);
    const row = await ownedRow(ctx, userId, userExerciseId);
    notMerged(row);
    const name = cleanName(myName);
    if (!name) throw new ConvexError(`myName: must be 1 to ${ART_NAME_MAX} characters`);
    const key = nameKey(name);
    const rows = await userRows(ctx, userId);
    const holder = rows.find((r) => r.archivedAt === undefined && r.nameKeys.includes(key));
    const viaMerge = holder !== undefined && followMerge(new Map(rows.map((r) => [r.userExerciseId, r])), holder.userExerciseId)?.userExerciseId === row.userExerciseId;
    if (holder && holder._id !== row._id && !viaMerge) throw new ConvexError("myName: another exercise of yours already has this name; merge them instead");
    await ctx.db.patch(row._id, { myName: name, nameKeys: holder ? row.nameKeys : [...row.nameKeys, key], updatedAt: Date.now() });
    return null;
  },
});

/** Sets or clears (empty text) the person's own words on how they do the exercise (at most 600 characters). Only the person writes it. */
export const setNote = mutation({
  args: { token: v.string(), userExerciseId: v.string(), note: v.string() },
  handler: async (ctx, { token, userExerciseId, note }): Promise<null> => {
    const userId = await requireUser(ctx, token);
    const row = await ownedRow(ctx, userId, userExerciseId);
    notMerged(row);
    const text = note.trim();
    if (text.length > NOTE_MAX) throw new ConvexError(`note: at most ${NOTE_MAX} characters`);
    await ctx.db.patch(row._id, { myNote: text || undefined, updatedAt: Date.now() });
    return null;
  },
});

/** "Right": the person agrees with what the app understands. `understanding` becomes "person"; no job may change it after this. Needs an exercise to confirm. */
export const confirm = mutation({
  args: { token: v.string(), userExerciseId: v.string() },
  handler: async (ctx, { token, userExerciseId }): Promise<null> => {
    const userId = await requireUser(ctx, token);
    const row = await ownedRow(ctx, userId, userExerciseId);
    notMerged(row);
    if (row.exerciseId === undefined) throw new ConvexError("userExerciseId: nothing is understood yet; pick or make an exercise with `correct`");
    await ctx.db.patch(row._id, { understanding: "person", updatedAt: Date.now() });
    return null;
  },
});

/**
 * "This is not what I do": CORRECTS THE UNDERSTANDING of the person's exercise (what the app thought it was). It is not a switch to another exercise,
 * so all history follows and weights stay comparable. Exactly one of `pick` (a library exercise: a shared one, a catalogue id "cat:...", or the person's own private
 * one) or `make` (a new PRIVATE exercise written from the person's words; `name` defaults to `myName`; a private exercise only this row uses is edited in
 * place and `rev` goes up). A shared exercise is never edited. `understanding` becomes "person". A picture is asked for at the new `rev`. Returns the exercise and its `rev`.
 */
export const correct = mutation({
  args: {
    token: v.string(),
    userExerciseId: v.string(),
    pick: v.optional(v.object({ exerciseId: v.string() })),
    make: v.optional(v.object({ name: v.optional(v.string()), movement: v.string(), muscles: v.optional(v.array(v.string())), equipment: v.optional(v.string()) })),
  },
  handler: async (ctx, { token, userExerciseId, pick, make }): Promise<{ exerciseId: string; rev: number }> => {
    const userId = await requireUser(ctx, token);
    const row = await ownedRow(ctx, userId, userExerciseId);
    notMerged(row);
    if ((pick === undefined) === (make === undefined)) throw new ConvexError("give exactly one of pick and make");
    let ex;
    if (pick) {
      ex = await exerciseForPick(ctx, userId, pick.exerciseId);
      if (!ex) throw new ConvexError("pick.exerciseId: not found");
    } else {
      const parsed = MadeExerciseSchema.safeParse({ name: make!.name ?? row.myName, movement: make!.movement, muscles: make!.muscles ?? [], ...(make!.equipment ? { equipment: make!.equipment } : {}) });
      if (!parsed.success) throw new ConvexError(`make: ${parsed.error.issues[0]?.path.join(".") ?? "value"}: ${parsed.error.issues[0]?.message ?? "invalid"}`);
      const own = row.exerciseId ? await readableExercise(ctx, userId, row.exerciseId) : null;
      ex = own && own.ownerUserId === userId && !(await sharedByAnother(ctx, userId, row, own.exerciseId)) ? await editPrivate(ctx, own, parsed.data) : await makePrivate(ctx, userId, parsed.data);
    }
    await pointAt(ctx, row, ex.exerciseId, "person");
    await requestArtForExercise(ctx, userId, ex);
    return { exerciseId: ex.exerciseId, rev: ex.rev };
  },
});

/**
 * "It is the same as my other one": merges this exercise (`userExerciseId`) into another of the person (`into`). Keys are not moved; a name of the merged row
 * still resolves, now to the other one. If `into` is itself merged, the target is its final row; rows merged into this one are re-pointed to the target (and
 * remembered, so `unmerge` can restore them). Nothing in a session is rewritten. A merge into itself, or a merge that would make a cycle, is refused.
 */
export const merge = mutation({
  args: { token: v.string(), userExerciseId: v.string(), into: v.string() },
  handler: async (ctx, { token, userExerciseId, into }): Promise<null> => {
    const userId = await requireUser(ctx, token);
    const a = await ownedRow(ctx, userId, userExerciseId);
    const b = await ownedRow(ctx, userId, into);
    if (a.archivedAt !== undefined || b.archivedAt !== undefined) throw new ConvexError("an archived exercise cannot be merged");
    notMerged(a);
    const rows = await userRows(ctx, userId);
    const target = followMerge(new Map(rows.map((r) => [r.userExerciseId, r])), b.userExerciseId)!;
    if (target.userExerciseId === a.userExerciseId) throw new ConvexError("into: an exercise cannot be merged into itself");
    if (target.archivedAt !== undefined) throw new ConvexError("into: the target is archived");
    const adopted = rows.filter((r) => r.mergedInto === a.userExerciseId);
    for (const r of adopted) await ctx.db.patch(r._id, { mergedInto: target.userExerciseId, updatedAt: Date.now() });
    await ctx.db.patch(a._id, { mergedInto: target.userExerciseId, ...(adopted.length > 0 ? { adopted: adopted.map((r) => r.userExerciseId) } : {}), updatedAt: Date.now() });
    return null;
  },
});

/** Undoes `merge`: clears `mergedInto` and puts the rows it re-pointed back. Keys never moved, so nothing else is restored or needed. */
export const unmerge = mutation({
  args: { token: v.string(), userExerciseId: v.string() },
  handler: async (ctx, { token, userExerciseId }): Promise<null> => {
    const userId = await requireUser(ctx, token);
    const a = await ownedRow(ctx, userId, userExerciseId);
    if (a.mergedInto === undefined) throw new ConvexError("userExerciseId: this exercise is not merged");
    const rows = await userRows(ctx, userId);
    for (const id of a.adopted ?? []) {
      const r = rows.find((x) => x.userExerciseId === id);
      if (r && r.mergedInto === a.mergedInto) await ctx.db.patch(r._id, { mergedInto: a.userExerciseId, updatedAt: Date.now() });
    }
    await ctx.db.patch(a._id, { mergedInto: undefined, adopted: undefined, updatedAt: Date.now() });
    return null;
  },
});

/** Hides an exercise from "my exercises" (`archived` false brings it back). Nothing is deleted. Refused while another exercise is merged into it. */
export const archive = mutation({
  args: { token: v.string(), userExerciseId: v.string(), archived: v.optional(v.boolean()) },
  handler: async (ctx, { token, userExerciseId, archived }): Promise<null> => {
    const userId = await requireUser(ctx, token);
    const row = await ownedRow(ctx, userId, userExerciseId);
    if (archived === false) {
      const taken = new Set((await userRows(ctx, userId)).filter((r) => r.archivedAt === undefined && r._id !== row._id).flatMap((r) => r.nameKeys));
      await ctx.db.patch(row._id, { archivedAt: undefined, nameKeys: row.nameKeys.filter((k) => !taken.has(k)), updatedAt: Date.now() });
      return null;
    }
    if ((await userRows(ctx, userId)).some((r) => r.mergedInto === row.userExerciseId)) throw new ConvexError("userExerciseId: other exercises are merged into this one; unmerge them first");
    await ctx.db.patch(row._id, { archivedAt: Date.now(), updatedAt: Date.now() });
    return null;
  },
});
