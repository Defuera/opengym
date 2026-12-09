import { v } from "convex/values";
import { internal } from "../_generated/api";
import { internalAction, internalMutation, internalQuery } from "../_generated/server";
import { providerFor, runAiJob } from "../lib/ai";
import { loadRequestFiles, requestFileDocs } from "../lib/requestFiles";
import { userTimezone } from "../lib/timezoneDb";
import { allSessions, sessionBySessionId, withoutSystemFields } from "../lib/db";
import { markFactsChanged, scheduleReview } from "../lib/factsChanged";
import { exercise } from "../schema";
import { parseLogJob, structureOf } from "../model/ai/jobs/parseLog";
import { buildParseLogInput } from "../model/parseLogInput";
import { type Exercise, SessionSchema } from "../model/schema";
import { activityKey } from "../model/sessionShape";

/** The AI budget for one text. The session is already stored and shown; nothing waits for this. */
const BUDGET_MS = 25_000;

/**
 * The text, the activity and the exercises of the log, or null when the session is gone, was edited, or is not pending
 * any more (the stored note is no longer the text this job was started for).
 */
export const input = internalQuery({
  args: { userId: v.string(), sessionId: v.string(), text: v.string(), fileIds: v.optional(v.array(v.string())) },
  handler: async (ctx, { userId, sessionId, text, fileIds }) => {
    const doc = await sessionBySessionId(ctx, userId, sessionId);
    if (!doc || doc.parse !== "pending" || doc.note !== text) return null;
    return { ...buildParseLogInput(await allSessions(ctx, userId), doc, text, Date.now(), await userTimezone(ctx, userId)), files: await requestFileDocs(ctx, userId, fileIds) };
  },
});

/**
 * Writes the structure of a text-logged session and sets `parse` to done or failed. It does nothing when the session is gone,
 * is no longer pending, or its note is no longer the text that was read (the user edited it meanwhile: the user's word wins).
 * The note, the activity name and the source never change. A result that would break the session shape is not written: parse becomes failed.
 * Then the same "facts changed" and review scheduling as a save.
 */
export const save = internalMutation({
  args: {
    userId: v.string(),
    sessionId: v.string(),
    text: v.string(),
    parse: v.union(v.literal("done"), v.literal("failed")),
    startedAt: v.optional(v.number()),
    endedAt: v.optional(v.number()),
    focus: v.optional(v.string()),
    minutes: v.optional(v.number()),
    distanceKm: v.optional(v.number()),
    exercises: v.optional(v.array(exercise)),
  },
  handler: async (ctx, { userId, sessionId, text, parse, ...found }) => {
    const doc = await sessionBySessionId(ctx, userId, sessionId);
    if (!doc || doc.parse !== "pending" || doc.note !== text) return;
    const exercises = found.exercises ?? [];
    const patch = {
      ...(found.startedAt !== undefined ? { startedAt: found.startedAt, endedAt: found.endedAt ?? found.startedAt } : {}),
      ...(found.focus !== undefined ? { focus: found.focus } : {}),
      ...(found.minutes !== undefined ? { minutes: found.minutes } : {}),
      ...(found.distanceKm !== undefined ? { distanceKm: found.distanceKm } : {}),
      ...(exercises.length > 0 ? { kind: "gym" as const, exercises } : {}),
    };
    const { sessionId: id, parse: _parse, ...rest } = { ...withoutSystemFields(doc), ...patch };
    void _parse;
    const ok = parse === "done" && SessionSchema.safeParse({ id, ...rest }).success;
    await ctx.db.patch(doc._id, ok ? { ...patch, parse: "done" } : { parse: "failed" });
    await markFactsChanged(ctx, userId);
    await scheduleReview(ctx, userId, sessionId);
  },
});

/**
 * parse_log job: input query -> AI pipeline (one retry, then the regex fallback) -> save. `parse` becomes "failed" only when the
 * AI did not answer and the fallback read nothing. An unexpected error also ends in "failed", so the app never waits for ever.
 */
export const run = internalAction({
  args: { userId: v.string(), sessionId: v.string(), text: v.string(), fileIds: v.optional(v.array(v.string())) },
  handler: async (ctx, { userId, sessionId, text, fileIds }): Promise<void> => {
    try {
      const i = await ctx.runQuery(internal.jobs.parseLog.input, { userId, sessionId, text, ...(fileIds ? { fileIds } : {}) });
      if (!i) return;
      // The files the person sent with the text (ADR-043 addendum 2026-12-09): photos when the provider takes them, the text of documents.
      const sent = i.files.length > 0 ? await loadRequestFiles(ctx, i.files, !!(await providerFor(ctx, userId))?.supportsImages) : { images: [], attachedFiles: [] };
      const r = await runAiJob(ctx, userId, parseLogJob, { ...i.job, ...(sent.images.length > 0 ? { images: sent.images } : {}), ...(sent.attachedFiles.length > 0 ? { attachedFiles: sent.attachedFiles } : {}) }, { timeoutMs: BUDGET_MS });
      const usual = new Map(i.usual.map((e) => [activityKey(e.name), e as Exercise]));
      const found = structureOf(r.value, usual, i.at, i.now, i.timeZone);
      await ctx.runMutation(internal.jobs.parseLog.save, { userId, sessionId, text, parse: r.path === "ai" || Object.keys(found).length > 0 ? "done" : "failed", ...found });
    } catch (e) {
      console.error(`[log] parse failed: ${(e as Error).message}`);
      await ctx.runMutation(internal.jobs.parseLog.save, { userId, sessionId, text, parse: "failed" });
    }
  },
});
