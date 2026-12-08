import { v } from "convex/values";
import { query } from "../_generated/server";
import { requireUser } from "../lib/auth";
import { type StoredLogDraft, logView } from "../model/logDraft";
import { type StoredExerciseDraft, exerciseView } from "../model/exerciseDraft";
import { type StoredSessionTimesDraft, sessionTimesView } from "../model/sessionTimesDraft";
import { userTimezone } from "../lib/timezoneDb";
import { proposalView } from "../model/proposalText";

/**
 * Messages of one thread, oldest first. Subscribe to it: the assistant message arrives live.
 * A message that holds a whole-session proposal (ADR-032) returns it for the app as `{ title?, exercises: [{ name, sets: "3 × 10" }], state }`:
 * "applied" once the person approved it; "stale" when a newer proposal came after it in the thread or the open session is another one
 * (or none); else "open". The stored plan details (rev, session id) stay on the server. The view has `type: "session"`.
 * A log draft of the log chat has `type: "log"`: `{ type, kind, summary, at (ms), session?: { type, focus?, minutes?, distanceKm?, exercises: [{ name, sets }] }, goal?, limit?, note?, state, entryId? }`
 * with `state` "open", "applied" (and then `entryId`) or "stale" (a newer proposal came after it). The Done reply holds `entryId`.
 * A session times draft (ADR-053) has `type: "session_times"`: `{ type, title, sessionId, startedAt, endedAt (ms), changes: [{ label, from?, to }], state }` with the rows Start, End, Duration and Why.
 */
export const list = query({
  args: { token: v.string(), threadId: v.string() },
  handler: async (ctx, { token, threadId }) => {
    const userId = await requireUser(ctx, token);
    const rows = await ctx.db.query("messages").withIndex("by_user_and_threadId", (q) => q.eq("userId", userId).eq("threadId", threadId)).order("asc").collect();
    const lastWith = rows.reduce((at, m, i) => (m.proposal ? i : at), -1);
    const sessionId = rows.some((m) => m.proposal) ? ((await ctx.db.query("openSession").withIndex("by_user", (q) => q.eq("userId", userId)).unique())?.id ?? null) : null;
    const timeZone = rows.some((m) => m.proposal?.type === "session_times") ? await userTimezone(ctx, userId) : "UTC";
    return rows.map((m, i) => {
      const { proposal, userId: _owner, ...rest } = m;
      void _owner;
      if (!proposal) return rest;
      if (proposal.type === "log") return { ...rest, proposal: logView(proposal as StoredLogDraft, proposal.appliedAt !== undefined ? "applied" : i < lastWith ? "stale" : "open") };
      if (proposal.type === "exercise") return { ...rest, proposal: exerciseView(proposal as StoredExerciseDraft, proposal.appliedAt !== undefined ? "applied" : i < lastWith ? "stale" : "open") };
      if (proposal.type === "session_times") return { ...rest, proposal: sessionTimesView(proposal as StoredSessionTimesDraft, proposal.appliedAt !== undefined ? "applied" : i < lastWith ? "stale" : "open", timeZone) };
      const state = proposal.appliedAt !== undefined ? "applied" : i < lastWith || sessionId !== proposal.openSessionId ? "stale" : "open";
      return { ...rest, proposal: proposalView(proposal, state) };
    });
  },
});
