import type { QueryCtx } from "../_generated/server";
import { sessionBySessionId, toSession } from "./db";
import { logForPrompt } from "../model/ai/jobs/shared";

/**
 * The finished session the chat is about ("Edit with the coach", ADR-053), as raw data: the id, the type, the focus, the exact start and end,
 * each exercise with its sets and the time of each set, and the note. Null when it is not a live session of this person (the open session is not
 * one). Computes nothing.
 */
export async function sessionInView(ctx: QueryCtx, userId: string, sessionId: string, timeZone?: string) {
  const d = await sessionBySessionId(ctx, userId, sessionId);
  if (!d) return null;
  const s = toSession(d);
  const l = logForPrompt([s], 1, timeZone, true)[0]!;
  return { ...l, ...(d.note ? { note: d.note } : {}) };
}
