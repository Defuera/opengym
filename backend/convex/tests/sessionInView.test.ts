import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { api } from "../functions/_generated/api";
import { setup, settle, stubOpenAi, TOKEN, type T } from "./helpers";

/** "Edit with the coach" (ADR-053): a chat about a finished session carries that session as raw data, with the time of each set. */
const NOW = Date.UTC(2026, 11, 8, 8, 0);
const at = (h: number, m: number, d = 7) => Date.UTC(2026, 11, d, h, m);
let t: T;
beforeEach(() => {
  vi.useFakeTimers();
  vi.setSystemTime(NOW);
  vi.stubEnv("APP_TIMEZONE", "Europe/Amsterdam");
  t = setup();
});
afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllEnvs();
  vi.unstubAllGlobals();
});

const reply = (job: string) => (job === "coach_turn" ? JSON.stringify({ message: "ok", actions: [] }) : job === "summarise_thread" ? JSON.stringify({ summary: "s" }) : "{}");
const send = (messageId: string, sessionId: string) =>
  t.mutation(api.commands.messages.send, { token: TOKEN, threadId: "th1", messageId, text: "The end time is wrong", context: { screen: "session", openSessionId: sessionId } });

async function world() {
  await t.mutation(api.commands.threads.create, { token: TOKEN, threadId: "th1", title: "Session" });
  await t.mutation(api.commands.sessions.save, {
    token: TOKEN,
    session: {
      sessionId: "s1",
      kind: "gym",
      type: "Gym",
      focus: "Legs",
      startedAt: at(15, 47),
      endedAt: at(6, 46, 8),
      exercises: [{ name: "Hip clamp", sets: [{ reps: 12, kg: 20, max: false, at: at(17, 6) }, { reps: 12, kg: 20, max: false, at: at(17, 7) }] }],
      note: "Felt heavy",
      source: "app",
    },
  });
}

describe("sessionInView reaches coach_turn", () => {
  it("carries the session with its start, end, set times and note", async () => {
    await world();
    const calls = stubOpenAi((job) => reply(job));
    await send("m1", "s1");
    await settle(t);
    const turn = calls.find((c) => c.job === "coach_turn")!.input;
    expect(turn.sessionInView).toMatchObject({
      sessionId: "s1",
      type: "Gym",
      focus: "Legs",
      startedAt: "2026-12-07T16:47:00+01:00",
      endedAt: "2026-12-08T07:46:00+01:00",
      note: "Felt heavy",
      exercises: [{ name: "Hip clamp", setTimes: ["2026-12-07T18:06:00+01:00", "2026-12-07T18:07:00+01:00"] }],
    });
  });

  it("adds nothing for another person's session or an unknown id", async () => {
    await world();
    await t.run((c) =>
      c.db.insert("sessions", { userId: "someone-else", sessionId: "s9", kind: "gym", type: "Gym", startedAt: at(10, 0), endedAt: at(11, 0), exercises: [], source: "app" }),
    );
    const calls = stubOpenAi((job) => reply(job));
    await send("m1", "s9");
    await settle(t);
    await send("m2", "nope");
    await settle(t);
    const turns = calls.filter((c) => c.job === "coach_turn");
    expect(turns.length).toBeGreaterThan(0);
    for (const c of turns) expect(c.input.sessionInView).toBeUndefined();
  });
});
