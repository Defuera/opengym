import { ConvexError } from "convex/values";
import type { Doc } from "../_generated/dataModel";
import type { MutationCtx } from "../_generated/server";
import { requestArtForExercise } from "./exerciseArtDb";
import { renameInLog } from "./exerciseRenameDb";
import { editPrivate, exerciseForPick, makePrivate, readableExercise } from "./exercisesDb";
import { cleanName, pointAt, sharedByAnother, userRows } from "./userExercisesDb";
import { ART_NAME_MAX } from "../model/exerciseArt";
import { MadeExerciseSchema } from "../model/schema";
import { followMerge, nameKey } from "../model/userExercises";

/** Why the name cannot be the name of this exercise, or null: empty or too long, or another live exercise of the person holds it. */
export async function nameProblem(ctx: MutationCtx, userId: string, row: Doc<"userExercises">, myName: string): Promise<string | null> {
  const name = cleanName(myName);
  if (!name) return `myName: must be 1 to ${ART_NAME_MAX} characters`;
  const rows = await userRows(ctx, userId);
  const holder = rows.find((r) => r.archivedAt === undefined && r.nameKeys.includes(nameKey(name)));
  const viaMerge = holder !== undefined && followMerge(new Map(rows.map((r) => [r.userExerciseId, r])), holder.userExerciseId)?.userExerciseId === row.userExerciseId;
  return holder && holder._id !== row._id && !viaMerge ? "myName: another exercise of yours already has this name; merge them instead" : null;
}

/** Sets what the person calls the exercise (the new name becomes a key; old keys stay). Every logged exercise of an old name takes the new name (`renameInLog`). Call `nameProblem` first. */
export async function renameRow(ctx: MutationCtx, userId: string, row: Doc<"userExercises">, myName: string): Promise<void> {
  const name = cleanName(myName)!;
  const key = nameKey(name);
  const holder = (await userRows(ctx, userId)).find((r) => r.archivedAt === undefined && r.nameKeys.includes(key));
  await ctx.db.patch(row._id, { myName: name, nameKeys: holder ? row.nameKeys : [...row.nameKeys, key], updatedAt: Date.now() });
  // The exercise changes everywhere it was logged, not only in the list (ADR-051 addendum 2026-12-08).
  await renameInLog(ctx, userId, row.nameKeys.filter((k) => k !== key), name);
}

/**
 * Corrects the understanding of the person's exercise: `pick` a library exercise, or `make` a private one from words (edited in place when only this row
 * uses it, `rev` + 1 when it changed). `understanding` becomes "person" and a picture is asked for at the exercise's `rev` (a new `rev` is a new art key,
 * so a changed movement never shows the cached old picture as the current one). Shared by `commands/userExercises:correct` and the approved exercise draft.
 */
export async function correctRow(
  ctx: MutationCtx,
  userId: string,
  row: Doc<"userExercises">,
  how: { pick: string } | { make: { name?: string; movement: string; muscles?: string[]; equipment?: string } },
): Promise<{ exerciseId: string; rev: number }> {
  let ex: Doc<"exercises">;
  if ("pick" in how) {
    const found = await exerciseForPick(ctx, userId, how.pick);
    if (!found) throw new ConvexError("pick.exerciseId: not found");
    ex = found;
  } else {
    const make = how.make;
    const parsed = MadeExerciseSchema.safeParse({ name: make.name ?? row.myName, movement: make.movement, muscles: make.muscles ?? [], ...(make.equipment ? { equipment: make.equipment } : {}) });
    if (!parsed.success) throw new ConvexError(`make: ${parsed.error.issues[0]?.path.join(".") ?? "value"}: ${parsed.error.issues[0]?.message ?? "invalid"}`);
    const own = row.exerciseId ? await readableExercise(ctx, userId, row.exerciseId) : null;
    ex = own && own.ownerUserId === userId && !(await sharedByAnother(ctx, userId, row, own.exerciseId)) ? await editPrivate(ctx, own, parsed.data) : await makePrivate(ctx, userId, parsed.data);
  }
  await pointAt(ctx, row, ex.exerciseId, "person");
  await requestArtForExercise(ctx, userId, ex);
  return { exerciseId: ex.exerciseId, rev: ex.rev };
}
