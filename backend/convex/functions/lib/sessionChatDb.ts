import type { QueryCtx } from "../_generated/server";
import { type ChatLine, type ChatRow, SESSION_CHAT_MESSAGES, sessionChat } from "../model/sessionChat";
import { PROPOSAL_DONE } from "./proposalDb";

/**
 * The chat of a session for the review (ADR-041): the threads pinned to the session (`openSessionId` is the session id), all of them, in time order.
 * The debrief thread (`debriefOf`) is not the session chat. Every read is by the user id. Empty when there is none.
 */
export async function sessionChatOf(ctx: Pick<QueryCtx, "db">, userId: string, sessionId: string): Promise<ChatLine[]> {
  const threads = await ctx.db.query("threads").withIndex("by_user_and_updatedAt", (q) => q.eq("userId", userId)).filter((q) => q.eq(q.field("openSessionId"), sessionId)).collect();
  const rows: ChatRow[] = [];
  for (const th of threads) {
    if (th.debriefOf !== undefined) continue;
    const recent = await ctx.db.query("messages").withIndex("by_user_and_threadId", (q) => q.eq("userId", userId).eq("threadId", th.threadId)).order("desc").take(SESSION_CHAT_MESSAGES * 2);
    for (const m of recent) rows.push({ role: m.role, text: m.text, createdAt: m.createdAt, ...(m.voice ? { voice: m.voice } : {}), ...(m.actions ? { actions: m.actions } : {}) });
  }
  return sessionChat(rows, [PROPOSAL_DONE]);
}
