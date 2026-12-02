import { ConvexError, v } from "convex/values";
import { query } from "../_generated/server";
import { requireUser } from "../lib/auth";
import { userRows } from "../lib/userExercisesDb";
import { type MyExercise, myExercises } from "../lib/userExercisesRead";
import { followMerge, resolveName } from "../model/userExercises";
import { readableLibrary } from "../lib/exercisesDb";

/**
 * "My exercises" (ADR-048): the person's exercises that are not archived and not merged into another (`includeArchived` adds the archived ones), most recently
 * done first, then by name. Each item: the person's name and note, the understanding (the library exercise: name, movement, muscles; who set it), times logged,
 * the last day, the picture state, `possiblySameAs` (other exercises with a near-equal folded name: a suggestion only), and `merged` (what was merged into it).
 */
export const list = query({
  args: { token: v.string(), includeArchived: v.optional(v.boolean()) },
  handler: async (ctx, { token, includeArchived }): Promise<MyExercise[]> => {
    const userId = await requireUser(ctx, token);
    const rows = await userRows(ctx, userId);
    const items = await myExercises(ctx, userId, rows, (r) => r.mergedInto === undefined && (includeArchived === true || r.archivedAt === undefined));
    return items.sort((a, b) => (b.lastDone ?? "").localeCompare(a.lastDone ?? "") || a.myName.localeCompare(b.myName));
  },
});

/**
 * One exercise, by `userExerciseId` or by a logged `name` (exactly one). A name is resolved through the keys and a merge is followed: the item returned is the
 * exercise the name stands for. null when nothing resolves (a new name the app has not `ensure`d, or an archived one). Same item as `list`.
 */
export const get = query({
  args: { token: v.string(), userExerciseId: v.optional(v.string()), name: v.optional(v.string()) },
  handler: async (ctx, { token, userExerciseId, name }): Promise<MyExercise | null> => {
    const userId = await requireUser(ctx, token);
    if ((userExerciseId === undefined) === (name === undefined)) throw new ConvexError("give exactly one of userExerciseId and name");
    const rows = await userRows(ctx, userId);
    let id = userExerciseId;
    if (name !== undefined) id = resolveName(name, rows, await readableLibrary(ctx, userId, []), userId).row?.userExerciseId;
    else if (id !== undefined && rows.find((r) => r.userExerciseId === id)?.mergedInto !== undefined) id = followMerge(new Map(rows.map((r) => [r.userExerciseId, r])), id)?.userExerciseId;
    if (id === undefined) return null;
    return (await myExercises(ctx, userId, rows, (r) => r.userExerciseId === id))[0] ?? null;
  },
});
