import type { Doc } from "../_generated/dataModel";
import type { MutationCtx } from "../_generated/server";
import { sessionBySessionId } from "./db";
import { markFactsChanged } from "./factsChanged";
import { staleReason } from "./exerciseDraftDb";
import { type DraftSessionTimesArgs, SESSION_TIMES_DONE, type StoredSessionTimesDraft, sessionTimesProblem, setTimesOf, snapToSets } from "../model/sessionTimesDraft";

/**
 * Makes the stored draft of one `draft_session_times` action (ADR-053), or says why not. The session must be a finished, live session of this person
 * (the open session is not in `sessions`, so it is "unknown"). The new times are checked by `sessionTimesProblem`: end after start, 1 minute to 12 hours,
 * no logged set (`at`) outside the window. A draft that changes nothing is rejected. Writes nothing.
 */
export async function buildSessionTimesDraft(ctx: MutationCtx, userId: string, a: DraftSessionTimesArgs): Promise<{ draft: StoredSessionTimesDraft } | { reject: string }> {
  const s = await sessionBySessionId(ctx, userId, a.sessionId);
  if (!s) return { reject: "no such finished session" };
  const sets = setTimesOf(s.exercises);
  const { start: startedAt, end: endedAt } = snapToSets(
    a.startedAt !== undefined ? Date.parse(a.startedAt) : s.startedAt,
    a.endedAt !== undefined ? Date.parse(a.endedAt) : s.endedAt,
    sets,
  );
  if (startedAt === s.startedAt && endedAt === s.endedAt) return { reject: "nothing would change" };
  const problem = sessionTimesProblem(startedAt, endedAt, sets);
  if (problem) return { reject: problem };
  const title = `${s.type}${s.focus ? ` ${s.focus}` : ""}`.slice(0, 80);
  return { draft: { type: "session_times", sessionId: s.sessionId, startedAt, endedAt, why: a.why, before: { startedAt: s.startedAt, endedAt: s.endedAt, title } } };
}

export type SessionTimesOutcome = { status: "applied" | "already" | "refused"; text: string; reason?: string };

/**
 * "Approve" on a session times draft, plain code with no AI call, in one transaction, once (ADR-053). The person's approval is the write: the session row
 * gets the new `startedAt` and `endedAt` and nothing else changes (sets, notes, place and the rest stay). The checks run again on the stored session now:
 * it must still be live, still have the times it had when the draft was made (else the person or another device changed it: refuse), and the new times
 * must still pass. A session that already has the new times is marked applied and left alone. A second approve changes nothing. No outbox on the phone is
 * involved: the phone takes the new times from this row (live subscription) and from the applied card.
 */
export async function applySessionTimesDraft(ctx: MutationCtx, userId: string, message: Doc<"messages">): Promise<SessionTimesOutcome> {
  const d = message.proposal;
  if (!d || d.type !== "session_times") return { status: "refused", text: "There is nothing to change.", reason: "there is no session times draft" };
  if (d.appliedAt !== undefined) return { status: "already", text: "This was changed already. Nothing more changed." };
  const refuse = (reason: string): SessionTimesOutcome => ({ status: "refused", text: `I could not change the session times: ${reason}. Nothing was changed. Say it again if you still want it.`, reason });
  const stale = await staleReason(ctx, userId, message);
  if (stale) return refuse(stale);
  const s = await sessionBySessionId(ctx, userId, d.sessionId);
  if (!s) return refuse("the session is gone");
  const already = s.startedAt === d.startedAt && s.endedAt === d.endedAt;
  if (!already) {
    if (s.startedAt !== d.before.startedAt || s.endedAt !== d.before.endedAt) return refuse("the session times changed after the draft was made");
    const problem = sessionTimesProblem(d.startedAt, d.endedAt, setTimesOf(s.exercises));
    if (problem) return refuse(problem);
    await ctx.db.patch(s._id, { startedAt: d.startedAt, endedAt: d.endedAt });
    await markFactsChanged(ctx, userId);
  }
  await ctx.db.patch(message._id, { proposal: { ...d, appliedAt: Date.now() } });
  return { status: "applied", text: SESSION_TIMES_DONE };
}
