import { v } from "convex/values";
import { internal } from "../_generated/api";
import { internalAction, internalMutation, internalQuery } from "../_generated/server";
import { providerFor, runAiJob } from "../lib/ai";
import { countedCall } from "../lib/countedCall";
import { matchExerciseJob } from "../model/ai/jobs/matchExercise";
import sources from "../model/data/exerciseSources.json";
import { type SourceExercise, artPrompt, shortlist } from "../model/exerciseArt";
import { type Shift, jumps, shiftOfPng, shiftSize } from "../model/poseShift";
import { musclesFor } from "../model/rules/muscles";

const COMMIT = sources.commit;
const EXERCISES = sources.exercises as SourceExercise[];
const MATCH_BUDGET_MS = 30_000;
/** The most pictures drawn for one exercise in one run. */
const ART_TRIES = 3;
const photoUrl = (id: string, n: 0 | 1) => `https://raw.githubusercontent.com/yuhonas/free-exercise-db/${COMMIT}/exercises/${id}/${n}.jpg`;

/** The row of a key, or null. */
export const row = internalQuery({
  args: { key: v.string() },
  handler: async (ctx, { key }) => {
    const r = await ctx.db.query("exerciseArt").withIndex("by_key", (q) => q.eq("key", key)).first();
    return r ? { name: r.name, status: r.status, ...(r.exerciseId !== undefined ? { exerciseId: r.exerciseId } : {}) } : null;
  },
});

/** Sets `ready`. Only a pending row is changed. */
export const saveReady = internalMutation({
  args: {
    key: v.string(),
    storageId: v.id("_storage"),
    sourceId: v.optional(v.string()),
    model: v.optional(v.string()),
    shift: v.optional(v.object({ dx: v.number(), dy: v.number() })),
    tries: v.optional(v.number()),
    // The library exercise the picture shows and its `rev` (ADR-048); set for a name-keyed row when the match was saved.
    exerciseId: v.optional(v.string()),
    rev: v.optional(v.number()),
  },
  handler: async (ctx, { key, storageId, sourceId, model, shift, tries, exerciseId, rev }) => {
    const r = await ctx.db.query("exerciseArt").withIndex("by_key", (q) => q.eq("key", key)).first();
    if (!r || r.status !== "pending") return;
    await ctx.db.patch(r._id, { status: "ready", storageId, ...(sourceId ? { sourceId } : {}), ...(model ? { model } : {}), ...(shift ? { shift } : {}), ...(tries ? { tries } : {}), ...(exerciseId !== undefined && r.exerciseId === undefined ? { exerciseId, ...(rev !== undefined ? { rev } : {}) } : {}), error: undefined, updatedAt: Date.now() });
  },
});

/** Sets `failed` with a short error (max 300). Only a pending row is changed. */
export const saveFailed = internalMutation({
  args: { key: v.string(), error: v.string() },
  handler: async (ctx, { key, error }) => {
    const r = await ctx.db.query("exerciseArt").withIndex("by_key", (q) => q.eq("key", key)).first();
    if (!r || r.status !== "pending") return;
    await ctx.db.patch(r._id, { status: "failed", error: error.slice(0, 300), updatedAt: Date.now() });
  },
});

/** Removes the art of one exercise (the row and the stored image), so the next request makes it again. For the operator. */
export const remove = internalMutation({
  args: { key: v.string() },
  handler: async (ctx, { key }): Promise<boolean> => {
    const r = await ctx.db.query("exerciseArt").withIndex("by_key", (q) => q.eq("key", key)).first();
    if (!r) return false;
    if (r.storageId) await ctx.storage.delete(r.storageId);
    await ctx.db.delete(r._id);
    return true;
  },
});

async function fetchPhoto(id: string, n: 0 | 1): Promise<{ bytes: Uint8Array; mime: string } | null> {
  try {
    const res = await fetch(photoUrl(id, n));
    if (!res.ok) return null;
    return { bytes: new Uint8Array(await res.arrayBuffer()), mime: "image/jpeg" };
  } catch {
    return null;
  }
}

/**
 * Makes the art of one exercise: shortlist from the public list, match_exercise (skipped on an empty shortlist), the two public photos
 * when matched (a failed photo fetch means: no photos), the image call, store the PNG, set `ready`. Any error sets `failed`. Never throws.
 * Only the exercise name and the public photos go to the provider. The art is shared (ADR-039); `userId` is the user the calls are counted for.
 */
export const make = internalAction({
  args: { userId: v.string(), key: v.string() },
  handler: async (ctx, { userId, key }): Promise<void> => {
    try {
      const art = await ctx.runQuery(internal.jobs.exerciseArt.row, { key });
      if (!art || art.status !== "pending") return;
      const fail = async (why: string): Promise<void> => {
        await ctx.runMutation(internal.jobs.exerciseArt.saveFailed, { key, error: why });
      };
      try {
        const provider = await providerFor(ctx, userId);
        if (!provider?.image) return await fail("the AI provider cannot draw images");
        // A row of a library exercise (ADR-048) knows what it shows: no match call, the photos and the movement come from the library row.
        const lib = art.exerciseId ? await ctx.runQuery(internal.jobs.userExercises.libraryRow, { userId, exerciseId: art.exerciseId }) : null;
        if (art.exerciseId && !lib) return await fail("the exercise is gone");
        let match: SourceExercise | undefined;
        let movement: string | undefined;
        let attach: { exerciseId: string; rev: number } | undefined;
        if (lib) {
          match = lib.sourceId ? EXERCISES.find((e) => e.id === lib.sourceId) : undefined;
          movement = lib.movement || undefined;
        } else {
          const list = shortlist(art.name, EXERCISES);
          // The match job runs also with an empty shortlist: its one-sentence description of the movement guides a drawing made without photos.
          const matched = (await runAiJob(ctx, userId, matchExerciseJob, { exercise: art.name, candidates: list.map((e) => ({ id: e.id, name: e.name, equipment: e.equipment })) }, { timeoutMs: MATCH_BUDGET_MS })).value;
          match = list.find((e) => e.id === matched.id);
          movement = matched.movement;
          // What the match understood is saved as the AI's understanding of the person's exercise (never over the person's own choice).
          attach = (await ctx.runMutation(internal.jobs.userExercises.applyMatch, { userId, key, sourceId: match?.id ?? null, ...(matched.movement ? { movement: matched.movement } : {}) })) ?? undefined;
        }
        const photos: { bytes: Uint8Array; mime: string }[] = [];
        if (match) {
          const [a, b] = await Promise.all([fetchPhoto(match.id, 0), fetchPhoto(match.id, 1)]);
          if (a && b) photos.push(a, b);
        }
        const muscles = lib ? lib.muscles : match ? match.muscles : musclesFor(art.name).primary.map((m) => m.replace(/_/g, " "));
        const prompt = artPrompt({ name: art.name, muscles, hasPhotos: photos.length > 0, ...(movement ? { movement } : {}), ...(lib?.equipment ? { equipment: lib.equipment } : {}) });
        // The check: the figure must stay on the same place in both poses. A picture that fails is drawn again, up to ART_TRIES
        // pictures; the steadiest one is kept. A picture the check cannot read (shift null) is taken as it is.
        const draw = () => countedCall(ctx, { userId, job: "exercise_art", kind: "image", provider: provider.name, model: provider.imageModel ?? "unknown", ref: key }, (onUsage) => provider.image!(prompt, photos, { onUsage }));
        let bytes = await draw();
        let shift: Shift | null = shiftOfPng(bytes);
        let tries = 1;
        while (shift && jumps(shift) && tries < ART_TRIES) {
          tries++;
          console.log(`[art] the figure jumps (dx ${shift.dx.toFixed(3)}, dy ${shift.dy.toFixed(3)}); drawing again`);
          const next = await draw();
          const nextShift = shiftOfPng(next);
          if (!nextShift || shiftSize(nextShift) < shiftSize(shift)) [bytes, shift] = [next, nextShift];
        }
        const storageId = await ctx.storage.store(new Blob([bytes as BlobPart], { type: "image/png" }));
        await ctx.runMutation(internal.jobs.exerciseArt.saveReady, { key, storageId, ...(match ? { sourceId: match.id } : {}), ...(attach ?? {}), ...(provider.imageModel ? { model: provider.imageModel } : {}), ...(shift ? { shift } : {}), tries });
      } catch (e) {
        console.error(`[art] failed: ${(e as Error).message.slice(0, 200)}`);
        await fail((e as Error).message || "failed");
      }
    } catch (e) {
      console.error(`[art] failed: ${(e as Error).message.slice(0, 200)}`);
    }
  },
});
