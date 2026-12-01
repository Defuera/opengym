/**
 * The chat of a session for the review (ADR-041): what the person told the coach during the session and what the coach answered.
 * Pure: the caller reads the rows (lib/sessionChatDb.ts).
 */

export interface ChatLine {
  who: "person" | "coach";
  text: string;
  /** The applied actions of a coach message, as plain lines. */
  changed?: string[];
}

/** At most this many messages, newest kept. */
export const SESSION_CHAT_MESSAGES = 40;
/** About this many characters of text in total, oldest cut first. */
export const SESSION_CHAT_CHARS = 6000;
/** One text is cut to this many characters, with an ellipsis. */
export const SESSION_CHAT_ONE_TEXT = 1200;

export interface ChatRow {
  role: "user" | "assistant";
  text: string;
  createdAt: number;
  voice?: "pending" | "done" | "failed";
  actions?: { name: string; status: "applied" | "drafted" | "rejected"; detail?: string }[];
}

const cut = (s: string, n: number) => (s.length <= n ? s : `${s.slice(0, Math.max(0, n - 1)).trimEnd()}…`);

/** The rows of all threads of the session, in time order, bounded. Empty array when there is nothing to say. `skipTexts` are code-written confirmations with no information. */
export function sessionChat(rows: ChatRow[], skipTexts: string[] = []): ChatLine[] {
  const lines: { at: number; line: ChatLine }[] = [];
  for (const r of rows.slice().sort((a, b) => a.createdAt - b.createdAt)) {
    if (r.voice === "pending" || r.voice === "failed") continue;
    const text = r.text.trim();
    const changed = r.role === "assistant" ? (r.actions ?? []).filter((a) => a.status === "applied").map((a) => (a.detail?.trim() || a.name)) : [];
    if (skipTexts.includes(text) && changed.length === 0) continue;
    if (!text && changed.length === 0) continue;
    lines.push({ at: r.createdAt, line: { who: r.role === "user" ? "person" : "coach", text: cut(text, SESSION_CHAT_ONE_TEXT), ...(changed.length ? { changed } : {}) } });
  }
  // Newest kept: cut the oldest first by count, then by characters.
  const kept = lines.slice(-SESSION_CHAT_MESSAGES).map((l) => l.line);
  const size = (l: ChatLine) => l.text.length + (l.changed?.join("").length ?? 0);
  let total = kept.reduce((n, l) => n + size(l), 0);
  while (kept.length > 1 && total > SESSION_CHAT_CHARS) total -= size(kept.shift()!);
  if (kept.length === 1 && total > SESSION_CHAT_CHARS) kept[0] = { ...kept[0]!, text: cut(kept[0]!.text, SESSION_CHAT_CHARS) };
  return kept;
}
