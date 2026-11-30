import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { api } from "../functions/_generated/api";
import { reportDone, type OpenExercise } from "../functions/model/openSession";
import { TOKEN, setup, settle, stubOpenAi, type T } from "./helpers";

/** ADR-045: a gym log approved in a chat pinned to an open session goes into that session as done sets. */
const NOW = Date.UTC(2026, 10, 30, 16);
let t: T;
beforeEach(() => {
  vi.useFakeTimers();
  vi.setSystemTime(NOW);
  t = setup();
});
afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllEnvs();
  vi.unstubAllGlobals();
});

const ex = (id: string, name: string, sets: { reps: number; kg: number; done: boolean }[]): OpenExercise => ({ id, name, sets: sets.map((s) => ({ ...s, max: false })), fresh: false, carry: false });
const EXERCISES = [ex("e1", "Lat Pulldown", [{ reps: 10, kg: 30, done: true }, { reps: 10, kg: 30, done: false }, { reps: 10, kg: 30, done: false }]), ex("e2", "Triceps Pushdown", [{ reps: 12, kg: 20, done: false }])];
const CTX = { screen: "exercise" as const, openSessionId: "s1", exerciseId: "e1" };
const reply = (turn: () => object) => (job: string) => (job === "coach_turn" ? JSON.stringify(turn()) : job === "summarise_thread" ? JSON.stringify({ summary: "s" }) : "{}");
const gymDraft = (exercises: object[]) => ({ message: "Drafted.", actions: [{ id: "a1", name: "draft_log", arguments: { kind: "Training", summary: "Lats and triceps", session: { kind: "gym", type: "Gym", exercises } } }] });
const send = (id: string, text: string, answer?: { turnId: string; id: string }) => t.mutation(api.commands.messages.send, { token: TOKEN, threadId: "th1", messageId: id, text, context: CTX, ...(answer ? { answer } : {}) });
const open = () => t.query(api.queries.openSession.get, { token: TOKEN });
const sessions = () => t.run((c) => c.db.query("sessions").collect());
const entries = () => t.run((c) => c.db.query("entries").collect());

async function world(startedAt = NOW - 3_600_000) {
  await t.mutation(api.commands.openSession.put, { token: TOKEN, session: { id: "s1", kind: "gym", type: "Gym", startedAt, exercises: EXERCISES } });
  await t.mutation(api.commands.threads.create, { token: TOKEN, threadId: "th1", title: "Coach" });
}

describe("reportDone", () => {
  it("fills the not-done slots in order, keeps done sets, adds a new exercise with done sets", () => {
    const out = reportDone(EXERCISES, [{ name: "lat  pulldown", sets: [{ reps: 8, kg: 35 }, { reps: 6, kg: 40 }] }, { name: "Gymnast abs", sets: [{ reps: 20, kg: 0 }] }, { name: "Nothing", sets: [] }], () => "n1", 99);
    expect(out[0]!.sets).toEqual([{ reps: 10, kg: 30, max: false, done: true }, { reps: 8, kg: 35, max: false, done: true, at: 99 }, { reps: 6, kg: 40, max: false, done: true, at: 99 }]);
    expect(out[1]).toEqual(EXERCISES[1]);
    expect(out[2]).toMatchObject({ id: "n1", name: "Gymnast abs", sets: [{ reps: 20, kg: 0, done: true, at: 99 }] });
    expect(out).toHaveLength(3);
  });
  it("extra reported sets follow the last set; unreached planned slots stay", () => {
    const out = reportDone(EXERCISES, [{ name: "Lat Pulldown", sets: [{ reps: 5, kg: 50 }] }], () => "n", 1);
    expect(out[0]!.sets.map((s) => s.done)).toEqual([true, true, false]);
  });
});

describe("Done on a gym draft in a thread of an open session", () => {
  it("writes done sets into the open session, no second session, no entry", async () => {
    await world();
    stubOpenAi(reply(() => gymDraft([{ name: "Lat Pulldown", sets: [{ reps: 20, kg: 35 }] }, { name: "Warm-up abs", sets: [{ reps: 15, kg: 0 }] }])));
    await send("m1", "lats 20 reps, and warm-up abs");
    await settle(t);
    await send("m2", "Done", { turnId: "m1", id: "approve" });
    await settle(t);
    const o = await open();
    expect(o.rev).toBeGreaterThan(1);
    expect(o.updatedBy).toBe("coach");
    expect(o.session!.exercises[0]!.sets.map((s) => [s.reps, s.done])).toEqual([[10, true], [20, true], [10, false]]);
    expect(o.session!.exercises.map((e) => e.name)).toEqual(["Lat Pulldown", "Triceps Pushdown", "Warm-up abs"]);
    expect(await sessions()).toHaveLength(0);
    expect(await entries()).toHaveLength(0);
    const last = (await t.query(api.queries.messages.list, { token: TOKEN, threadId: "th1" })).at(-1)!;
    expect(last.text).toBe("Added to your open session: Lats and triceps.");
  });

  it("a draft that repeats the done sets adds them once", async () => {
    await world();
    stubOpenAi(reply(() => gymDraft([{ name: "Lat Pulldown", sets: [{ reps: 10, kg: 30 }, { reps: 8, kg: 35 }] }])));
    await send("m1", "lats again");
    await settle(t);
    await send("m2", "Done", { turnId: "m1", id: "approve" });
    await settle(t);
    expect((await open()).session!.exercises[0]!.sets.map((s) => [s.reps, s.kg, s.done])).toEqual([[10, 30, true], [8, 35, true], [10, 30, false]]);
  });

  it("an activity draft keeps today's behaviour: its own session", async () => {
    await world();
    stubOpenAi(reply(() => ({ message: "x", actions: [{ id: "a1", name: "draft_log", arguments: { kind: "Training", summary: "Ride", session: { kind: "activity", type: "Ride", minutes: 25 } } }] })));
    await send("m1", "25 min on the bike");
    await settle(t);
    await send("m2", "Done", { turnId: "m1", id: "approve" });
    await settle(t);
    expect(await sessions()).toHaveLength(1);
    expect((await open()).session!.exercises).toHaveLength(2);
  });

  it("a session that is not open any more keeps today's behaviour", async () => {
    await world();
    stubOpenAi(reply(() => gymDraft([{ name: "Lat Pulldown", sets: [{ reps: 20, kg: 35 }] }])));
    await send("m1", "lats");
    await settle(t);
    await t.mutation(api.commands.openSession.clear, { token: TOKEN, id: "s1" });
    await send("m2", "Done", { turnId: "m1", id: "approve" });
    await settle(t);
    expect(await sessions()).toHaveLength(1);
  });
});
