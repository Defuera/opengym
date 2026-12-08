import type { Doc } from "../_generated/dataModel";
import type { MutationCtx } from "../_generated/server";
import { catalogueName, isCatalogueId, readableExercise } from "./exercisesDb";
import { rowById } from "./userExercisesDb";
import { correctRow, nameProblem, renameRow } from "./userExercisesEdit";
import { type DraftExerciseArgs, EXERCISE_DONE, type ExerciseBefore, type StoredExerciseDraft, onlyChanges } from "../model/exerciseDraft";

/**
 * Makes the stored exercise draft of one `draft_exercise` action (ADR-051), or says why not. The exercise must be a live, not merged exercise of this person.
 * `sameAs` must be a library exercise the person may read, or a catalogue one; otherwise it is dropped. With `sameAs` the movement, muscles and equipment of the
 * draft are dropped (the library exercise says them). A field equal to what is stored is dropped. A draft with nothing left to change is rejected, and so is a
 * draft that changes muscles or equipment of an exercise with no movement text yet and gives none. Writes nothing.
 */
export async function buildExerciseDraft(ctx: MutationCtx, userId: string, a: DraftExerciseArgs): Promise<{ draft: StoredExerciseDraft } | { reject: string }> {
  const row = await rowById(ctx, userId, a.exerciseId);
  if (!row || row.archivedAt !== undefined || row.mergedInto !== undefined) return { reject: "no such exercise" };
  const current = row.exerciseId ? await readableExercise(ctx, userId, row.exerciseId) : null;
  const before: ExerciseBefore = { name: row.myName, movement: current?.movement ?? "", muscles: current?.muscles ?? [], ...(current?.equipment ? { equipment: current.equipment } : {}) };
  let sameAs: string | undefined;
  let sameAsName: string | undefined;
  if (a.sameAs !== undefined && a.sameAs !== row.exerciseId) {
    const lib = await readableExercise(ctx, userId, a.sameAs);
    sameAsName = lib?.name ?? catalogueName(a.sameAs) ?? undefined;
    if (sameAsName !== undefined) sameAs = a.sameAs;
  }
  const own = sameAs === undefined;
  const fields = onlyChanges(
    { ...(a.name !== undefined ? { name: a.name } : {}), ...(own && a.movement !== undefined ? { movement: a.movement } : {}), ...(own && a.muscles !== undefined ? { muscles: a.muscles } : {}), ...(own && a.equipment !== undefined ? { equipment: a.equipment } : {}), ...(sameAs !== undefined ? { sameAs } : {}) },
    before,
  );
  if (Object.keys(fields).length === 0) return { reject: "nothing would change" };
  if ((fields.muscles !== undefined || fields.equipment !== undefined) && fields.movement === undefined && before.movement === "") return { reject: "a movement is needed: ask the person how one repetition goes" };
  return { draft: { type: "exercise", exerciseId: row.userExerciseId, ...fields, ...(sameAs !== undefined ? { sameAsName: sameAsName! } : {}), before } };
}

export type ExerciseOutcome = { status: "applied" | "already" | "refused"; text: string; reason?: string };

/** Why a stored exercise draft cannot be applied: a newer draft or proposal came after it in the thread. */
export async function staleReason(ctx: MutationCtx, userId: string, message: Doc<"messages">): Promise<string | null> {
  const newer = await ctx.db.query("messages").withIndex("by_user_and_threadId", (q) => q.eq("userId", userId).eq("threadId", message.threadId).gt("_creationTime", message._creationTime)).filter((q) => q.neq(q.field("proposal"), undefined)).first();
  return newer ? "a newer draft came after it" : null;
}

/**
 * "Approve" on an exercise draft, in plain code with no AI call, in one transaction, once (ADR-051). Writes the change to the person's exercise through the same
 * code as `commands/userExercises:correct` and `rename` (lib/userExercisesEdit.ts): `sameAs` points the exercise at that library exercise; a movement, muscles
 * or equipment makes or edits the person's private exercise (`rev` + 1, so a new picture is asked for); a name renames what the person calls it. `understanding`
 * becomes "person", so no match job overrides it. The draft is marked applied; a second approve changes nothing. A refused draft changes nothing.
 */
export async function applyExerciseDraft(ctx: MutationCtx, userId: string, message: Doc<"messages">): Promise<ExerciseOutcome> {
  const d = message.proposal;
  if (!d || d.type !== "exercise") return { status: "refused", text: "There is nothing to change.", reason: "there is no exercise draft" };
  if (d.appliedAt !== undefined) return { status: "already", text: "This was changed already. Nothing more changed." };
  const refuse = (reason: string): ExerciseOutcome => ({ status: "refused", text: `I could not change the exercise: ${reason}. Nothing was changed. Say it again if you still want it.`, reason });
  const stale = await staleReason(ctx, userId, message);
  if (stale) return refuse(stale);
  const row = await rowById(ctx, userId, d.exerciseId);
  if (!row || row.archivedAt !== undefined || row.mergedInto !== undefined) return refuse("the exercise is gone or merged");
  if (d.name !== undefined) {
    const why = await nameProblem(ctx, userId, row, d.name);
    if (why) return refuse(why.replace(/^myName: /, ""));
  }
  const current = row.exerciseId ? await readableExercise(ctx, userId, row.exerciseId) : null;
  if (d.sameAs !== undefined) await correctRow(ctx, userId, row, { pick: d.sameAs });
  else if (d.movement !== undefined || d.muscles !== undefined || d.equipment !== undefined) {
    const equipment = d.equipment ?? current?.equipment;
    const made = { name: d.name ?? row.myName, movement: d.movement ?? current?.movement ?? "", ...(d.muscles ? { muscles: d.muscles } : {}), ...(equipment ? { equipment } : {}) };
    try {
      await correctRow(ctx, userId, row, { make: made });
    } catch (e) {
      return refuse(String((e as { data?: unknown }).data ?? (e as Error).message));
    }
  } else await ctx.db.patch(row._id, { understanding: "person", updatedAt: Date.now() });
  if (d.name !== undefined) await renameRow(ctx, userId, (await rowById(ctx, userId, d.exerciseId))!, d.name);
  await ctx.db.patch(message._id, { proposal: { ...d, appliedAt: Date.now() } });
  return { status: "applied", text: EXERCISE_DONE };
}
