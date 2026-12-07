import { ConvexError, v } from "convex/values";
import { internal } from "../_generated/api";
import { action } from "../_generated/server";
import { providerFor, runAiJob } from "../lib/ai";
import { requireUser } from "../lib/auth";
import { loadEntryImages } from "../lib/entriesDb";
import type { DefinedLibrary } from "../jobs/userExercises";
import { defineExerciseJob } from "../model/ai/jobs/defineExercise";
import type { MadeExercise } from "../model/schema";

/** The words of "This is not what I do" and the time the job may take. */
const WORDS_MAX = 2000;
const DEFINE_BUDGET_MS = 45_000;

export interface DefineProposal {
  /** Up to 3 library exercises that fit the person's words, best first. Each has what the app needs to show and to send to `correct`. */
  candidates: (DefinedLibrary & { why: string })[];
  /** One new (private) exercise written from the person's words. Send it to `correct` as `make`. */
  make: MadeExercise;
  /** "ai": the provider answered; "fallback": no candidates, `make.movement` is the person's text. */
  path: "ai" | "fallback";
}

/**
 * KEPT FOR OLD APP BUILDS (ADR-051): the current app no longer calls it. "This is not what I do" opens the coach chat, which drafts the change (`draft_exercise`).
 * "This is not what I do" (ADR-048): the person describes in their own words (text, a voice transcript, up to 4 photos of their files) what they do.
 * Runs the job define_exercise and RETURNS a proposal: up to 3 library candidates and one new exercise. NOTHING is saved here (ADR-002): the app shows the
 * proposal, the person picks, and `commands/userExercises:correct` saves. Only the words, the person's name for the exercise, what is understood now, a shortlist
 * of exercises and the photos go to the provider (ADR-015); no session, limit or record. `words` 1..2000 after trim; else a `ConvexError`.
 */
export const define = action({
  args: { token: v.string(), userExerciseId: v.string(), words: v.string(), fileIds: v.optional(v.array(v.string())) },
  handler: async (ctx, { token, userExerciseId, words, fileIds }): Promise<DefineProposal> => {
    const userId = await requireUser(ctx, token);
    const text = words.trim();
    if (text.length < 1 || text.length > WORDS_MAX) throw new ConvexError(`words: must be 1 to ${WORDS_MAX} characters`);
    const got = await ctx.runQuery(internal.jobs.userExercises.defineInput, { userId, userExerciseId, words: text, ...(fileIds ? { fileIds } : {}) });
    if (!got) throw new ConvexError("userExerciseId: not found");
    const images = got.files.length > 0 ? await loadEntryImages(ctx, got.files, !!(await providerFor(ctx, userId))?.supportsImages) : [];
    const r = await runAiJob(ctx, userId, defineExerciseJob, { ...got.input, ...(images.length > 0 ? { images } : {}) }, { timeoutMs: images.length > 0 ? 75_000 : DEFINE_BUDGET_MS, ref: userExerciseId });
    return { candidates: r.value.candidates.map((c) => ({ ...got.library[c.exerciseId]!, why: c.why })), make: r.value.make, path: r.path };
  },
});
