import { describe, expect, it } from "vitest";
import { sessionChatOf } from "../functions/lib/sessionChatDb";
import { PROPOSAL_DONE } from "../functions/lib/proposalDb";
import { type ChatRow, SESSION_CHAT_CHARS, SESSION_CHAT_MESSAGES, sessionChat } from "../functions/model/sessionChat";
import { USER_A, USER_B, setupTwo } from "./multiUser";

const row = (n: number, role: "user" | "assistant", text: string, extra: Partial<ChatRow> = {}): ChatRow => ({ role, text, createdAt: n, ...extra });

describe("sessionChat (pure)", () => {
  it("orders by time, maps roles, and lists applied actions only (detail, else name)", () => {
    const out = sessionChat([
      row(3, "user", "knee ok"),
      row(1, "user", "Feel it on step down"),
      row(2, "assistant", "Skip leg press.", { actions: [{ name: "remove_exercise", status: "applied", detail: "Removed Leg Press" }, { name: "add_exercise", status: "applied" }, { name: "x", status: "rejected", detail: "no" }, { name: "y", status: "drafted" }] }),
    ]);
    expect(out).toEqual([{ who: "person", text: "Feel it on step down" }, { who: "coach", text: "Skip leg press.", changed: ["Removed Leg Press", "add_exercise"] }, { who: "person", text: "knee ok" }]);
  });
  it("drops pending voice, empty rows and code-written confirmations", () => {
    expect(sessionChat([row(1, "user", "", { voice: "pending" }), row(2, "assistant", "  "), row(3, "assistant", PROPOSAL_DONE), row(4, "user", "hi")], [PROPOSAL_DONE])).toEqual([{ who: "person", text: "hi" }]);
  });
  it("keeps the newest 40 messages", () => {
    const rows = Array.from({ length: 60 }, (_, i) => row(i, "user", `m${i}`));
    const out = sessionChat(rows);
    expect(out).toHaveLength(SESSION_CHAT_MESSAGES);
    expect(out[0]!.text).toBe("m20");
    expect(out.at(-1)!.text).toBe("m59");
  });
  it("cuts the oldest first past the character bound, and one long text with an ellipsis", () => {
    const rows = Array.from({ length: 10 }, (_, i) => row(i, "user", `${i}`.repeat(1000)));
    const out = sessionChat(rows);
    expect(out.reduce((n, l) => n + l.text.length, 0)).toBeLessThanOrEqual(SESSION_CHAT_CHARS);
    expect(out.at(-1)!.text[0]).toBe("9");
    expect(out[0]!.text[0]).not.toBe("0");
    const long = sessionChat([row(1, "user", "x".repeat(5000))]);
    expect(long[0]!.text.length).toBeLessThanOrEqual(1200);
    expect(long[0]!.text.endsWith("…")).toBe(true);
  });
  it("is empty with no rows", () => expect(sessionChat([])).toEqual([]));
});

describe("sessionChatOf (threads)", () => {
  it("takes all threads pinned to the session in time order, not the debrief thread, not other sessions or users", async () => {
    const t = setupTwo();
    const th = (userId: string, threadId: string, extra: object) => ({ userId, threadId, title: threadId, createdAt: 1, updatedAt: 1, summary: "", status: "idle" as const, pending: 0, ...extra });
    const msg = (userId: string, threadId: string, n: number, role: "user" | "assistant", text: string) => ({ userId, threadId, messageId: `${threadId}-${n}`, role, text, fileIds: [], sources: [], createdAt: n });
    const out = await t.run(async (c) => {
      await c.db.insert("threads", th(USER_A, "t1", { openSessionId: "s1" }));
      await c.db.insert("threads", th(USER_A, "t2", { openSessionId: "s1" }));
      await c.db.insert("threads", th(USER_A, "t3", { openSessionId: "s2" }));
      await c.db.insert("threads", th(USER_A, "debrief-s1", { debriefOf: "s1" }));
      await c.db.insert("threads", th(USER_B, "u1", { openSessionId: "s1" }));
      for (const m of [msg(USER_A, "t1", 1, "user", "first"), msg(USER_A, "t2", 2, "assistant", "second"), msg(USER_A, "t1", 3, "user", "third"), msg(USER_A, "t3", 4, "user", "other session"), msg(USER_A, "debrief-s1", 5, "assistant", "debrief"), msg(USER_B, "u1", 6, "user", "other user")]) await c.db.insert("messages", m);
      return { s1: await sessionChatOf(c, USER_A, "s1"), none: await sessionChatOf(c, USER_A, "nope") };
    });
    expect(out.s1.map((l) => l.text)).toEqual(["first", "second", "third"]);
    expect(out.none).toEqual([]);
  });
});
