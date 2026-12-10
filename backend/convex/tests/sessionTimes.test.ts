import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { api } from "../functions/_generated/api";
import { DraftSessionTimesArgs, sessionTimesProblem, snapToSets } from "../functions/model/sessionTimesDraft";
import { isoLocal } from "../functions/model/ai/jobs/shared";
import { setup, settle, stubOpenAi, TOKEN, type T } from "./helpers";

/** ADR-053: the person says he forgot to finish a session; the coach drafts new start and end times; the session changes only when he approves. */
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

const sessions = () => t.run((c) => c.db.query("sessions").collect());
const messages = () => t.query(api.queries.messages.list, { token: TOKEN, threadId: "th1" });
const lastAssistant = async () => (await messages()).filter((m) => m.role === "assistant").at(-1)!;
const send = (messageId: string, text: string, answer?: { turnId: string; id: string }) => t.mutation(api.commands.messages.send, { token: TOKEN, threadId: "th1", messageId, text, context: { screen: "chat" }, ...(answer ? { answer } : {}) });
const reply = (turn: (input: any) => object) => (job: string, input: any) => (job === "coach_turn" ? JSON.stringify(turn(input)) : job === "summarise_thread" ? JSON.stringify({ summary: "s" }) : "{}"); // eslint-disable-line @typescript-eslint/no-explicit-any
const draft = (args: object) => reply(() => ({ message: "Here are the times.", actions: [{ id: "a1", name: "draft_session_times", arguments: args }] }));

/** The measured case of 2026-12-07: started 16:47 CET, forgot to finish, ended 07:46 the next morning. */
async function world() {
  await t.mutation(api.commands.threads.create, { token: TOKEN, threadId: "th1", title: "Chat" });
  await t.mutation(api.commands.sessions.save, {
    token: TOKEN,
    session: {
      sessionId: "s1",
      kind: "gym",
      type: "Gym",
      focus: "Legs",
      startedAt: at(15, 47),
      endedAt: at(6, 46, 8),
      exercises: [
        { name: "Stationary Bike", measure: "time", sets: [{ minutes: 40, at: at(15, 55) }] },
        { name: "Hip clamp", sets: [{ reps: 12, kg: 20, max: false, at: at(17, 6) }, { reps: 12, kg: 20, max: false, at: at(17, 7) }] },
        { name: "Flat Abs", sets: [{ reps: 15, kg: 0, max: false, at: at(17, 14) }] },
      ],
      source: "app",
    },
  });
}

describe("the action schema and the checks", () => {
  const ok = { sessionId: "s1", endedAt: "2026-12-07T18:20:00+01:00", why: "last set at 18:14" };
  it("needs a time with an offset, a reason and at least one time", () => {
    expect(DraftSessionTimesArgs.safeParse(ok).success).toBe(true);
    expect(DraftSessionTimesArgs.safeParse({ ...ok, endedAt: "2026-12-07T18:20:00" }).success).toBe(false);
    expect(DraftSessionTimesArgs.safeParse({ sessionId: "s1", why: "x" }).success).toBe(false);
    expect(DraftSessionTimesArgs.safeParse({ ...ok, why: "x".repeat(201) }).success).toBe(false);
  });
  it("checks end after start, 1 minute to 12 hours, and the set times", () => {
    expect(sessionTimesProblem(100, 100, [])).toMatch(/after the start/);
    expect(sessionTimesProblem(0, 30_000, [])).toMatch(/less than 1 minute/);
    expect(sessionTimesProblem(0, 12 * 3_600_000 + 1, [])).toMatch(/more than 12 hours/);
    expect(sessionTimesProblem(0, 12 * 3_600_000, [5])).toBeNull();
    expect(sessionTimesProblem(600_000, 1_200_000, [5])).toMatch(/outside/);
    expect(sessionTimesProblem(0, 600_000, [600_001])).toMatch(/outside/);
  });
  it("moves a time up to 1 minute off a set to that set; a bigger gap is left as written", () => {
    const sets = [at(8, 23) + 16_000, at(8, 55) + 47_000];
    expect(snapToSets(at(8, 24), at(8, 55), sets)).toEqual({ start: sets[0], end: sets[1] });
    expect(snapToSets(at(8, 20), at(9, 0), sets)).toEqual({ start: at(8, 20), end: at(9, 0) });
    expect(snapToSets(at(8, 25), at(8, 53), sets)).toEqual({ start: at(8, 25), end: at(8, 53) });
    expect(snapToSets(at(8, 0), at(9, 0), [])).toEqual({ start: at(8, 0), end: at(9, 0) });
  });

  it("writes local ISO times with the offset of the zone", () => {
    expect(isoLocal(at(15, 47), "Europe/Amsterdam")).toBe("2026-12-07T16:47:00+01:00");
    expect(isoLocal(at(15, 47), "UTC")).toBe("2026-12-07T15:47:00+00:00");
  });
});

describe("the coach input carries the times", () => {
  it("has sessionId, start, end and the time of each done set", async () => {
    await world();
    const calls = stubOpenAi(reply(() => ({ message: "ok", actions: [] })));
    await send("m1", "I forgot to click the end button");
    await settle(t);
    const system = calls.find((c) => c.job === "coach_turn")!.system;
    expect(system).toContain('"sessionId":"s1"');
    expect(system).toContain('"startedAt":"2026-12-07T16:47:00+01:00"');
    expect(system).toContain('"endedAt":"2026-12-08T07:46:00+01:00"');
    expect(system).toContain('"setTimes":["2026-12-07T16:55:00+01:00"]');
    expect(system).toContain('"setTimes":["2026-12-07T18:06:00+01:00","2026-12-07T18:07:00+01:00"]');
    expect(system).toContain('"setTimes":["2026-12-07T18:14:00+01:00"]');
  });
});

describe("draft_session_times", () => {
  it("stores a draft with old and new rows and writes nothing", async () => {
    await world();
    stubOpenAi(draft({ sessionId: "s1", endedAt: "2026-12-07T18:20:00+01:00", why: "Last set at 18:14, so about 18:20." }));
    await send("m1", "I forgot to click the end button");
    await settle(t);
    const a = await lastAssistant();
    expect(a).toMatchObject({
      actions: [{ name: "draft_session_times", status: "drafted" }],
      question: { answers: [{ id: "approve", label: "Approve" }, { id: "change", label: "Change something" }] },
      proposal: {
        type: "session_times",
        state: "open",
        sessionId: "s1",
        changes: [
          { label: "Start", from: "16:47", to: "16:47" },
          { label: "End", from: "07:46 (8 Dec)", to: "18:20" },
          { label: "Duration", from: "899 min", to: "93 min" },
          { label: "Why", to: "Last set at 18:14, so about 18:20." },
        ],
      },
    });
    expect((await sessions())[0]).toMatchObject({ startedAt: at(15, 47), endedAt: at(6, 46, 8) });
  });

  it("rejects: end before start, a set outside the window, over 12 hours, an unknown session, no change", async () => {
    await world();
    const cases: [object, string][] = [
      [{ sessionId: "s1", endedAt: "2026-12-07T16:00:00+01:00" }, "the end must be after the start"],
      [{ sessionId: "s1", endedAt: "2026-12-07T18:10:00+01:00" }, "a logged set would fall outside the session"],
      [{ sessionId: "s1", startedAt: "2026-12-07T18:00:00+01:00", endedAt: "2026-12-07T18:30:00+01:00" }, "a logged set would fall outside the session"],
      [{ sessionId: "s1", endedAt: "2026-12-08T07:00:00+01:00" }, "the session would last more than 12 hours"],
      [{ sessionId: "nope", endedAt: "2026-12-07T18:20:00+01:00" }, "no such finished session"],
      [{ sessionId: "s1", startedAt: "2026-12-07T16:47:00+01:00", endedAt: "2026-12-08T07:46:00+01:00" }, "nothing would change"],
    ];
    for (const [i, [args, reason]] of cases.entries()) {
      stubOpenAi(draft({ ...args, why: "x" }));
      await send(`m${i}`, "fix it");
      await settle(t);
      expect(await lastAssistant(), reason).toMatchObject({ actions: [{ status: "rejected", reason }] });
      expect((await lastAssistant()).proposal).toBeUndefined();
    }
  });

  it("an open session is not a finished session; one draft per turn", async () => {
    await world();
    await t.mutation(api.commands.openSession.put, { token: TOKEN, session: { id: "open1", kind: "gym", type: "Gym", startedAt: at(7, 0, 8), source: "app", exercises: [] } });
    stubOpenAi(draft({ sessionId: "open1", endedAt: "2026-12-08T09:00:00+01:00", why: "x" }));
    await send("m1", "x");
    await settle(t);
    expect(await lastAssistant()).toMatchObject({ actions: [{ status: "rejected", reason: "no such finished session" }] });
    const two = { sessionId: "s1", endedAt: "2026-12-07T18:20:00+01:00", why: "x" };
    stubOpenAi(reply(() => ({ message: "m", actions: [{ id: "a1", name: "draft_session_times", arguments: two }, { id: "a2", name: "draft_session_times", arguments: { ...two, endedAt: "2026-12-07T18:30:00+01:00" } }] })));
    await send("m2", "y");
    await settle(t);
    expect((await lastAssistant()).actions).toMatchObject([{ status: "drafted" }, { status: "rejected", reason: "one proposal per turn" }]);
  });

  it("approve changes only the times, once, and a second approve changes nothing", async () => {
    await world();
    stubOpenAi(draft({ sessionId: "s1", endedAt: "2026-12-07T18:20:00+01:00", why: "x" }));
    await send("m1", "I forgot to click the end button");
    await settle(t);
    const before = (await sessions())[0]!;
    await send("m2", "Approve", { turnId: "m1", id: "approve" });
    await send("m2", "Approve", { turnId: "m1", id: "approve" }); // same client id again
    await send("m3", "Approve", { turnId: "m1", id: "approve" }); // a second tap
    await settle(t);
    const after = (await sessions())[0]!;
    expect(after).toMatchObject({ startedAt: at(15, 47), endedAt: at(17, 20) });
    expect({ ...after, endedAt: 0 }).toEqual({ ...before, endedAt: 0 });
    expect((await messages()).find((m) => m.proposal)!.proposal).toMatchObject({ type: "session_times", state: "applied", startedAt: at(15, 47), endedAt: at(17, 20) });
    const replies = (await messages()).filter((m) => m.role === "assistant" && m.actions?.[0]?.actionId === "approve");
    expect(replies.map((r) => r.actions![0]!.status)).toEqual(["applied", "applied"]);
    expect(replies[1]!.text).toMatch(/already/);
  });

  it("refuses to apply when the session times changed after the draft", async () => {
    await world();
    stubOpenAi(draft({ sessionId: "s1", endedAt: "2026-12-07T18:20:00+01:00", why: "x" }));
    await send("m1", "x");
    await settle(t);
    const s = (await sessions())[0]!;
    await t.run((c) => c.db.patch(s._id, { endedAt: at(18, 0) })); // the person edited the session by hand meanwhile
    await send("m2", "Approve", { turnId: "m1", id: "approve" });
    expect(await lastAssistant()).toMatchObject({ actions: [{ actionId: "approve", status: "rejected", reason: "the session times changed after the draft was made" }] });
    expect((await sessions())[0]!.endedAt).toBe(at(18, 0));
  });
});
