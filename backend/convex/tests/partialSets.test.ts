import { describe, expect, it } from "vitest";
import { DraftLogArgs } from "../functions/model/logDraft";
import { reportDone, type OpenExercise } from "../functions/model/openSession";
import { fillPartialSets } from "../functions/model/ai/jobs/parseLog";
import type { Session } from "../functions/model/schema";

/** ADR-045 addendum: a drafted set may give only reps or only kg; a reported list that repeats done sets is not added twice. */
const gym = (id: string, at: number, name: string, sets: [number, number][]): Session => ({ id, kind: "gym", type: "Gym", startedAt: at, endedAt: at + 1000, exercises: [{ name, sets: sets.map(([reps, kg]) => ({ reps, kg, max: false })) }], source: "app" }) as Session;
const HISTORY = [gym("a", 1, "Lat Pulldown", [[10, 30], [10, 30], [8, 30]]), gym("b", 2, "Lat Pulldown", [[12, 32], [10, 34], [10, 36]]), gym("c", 3, "Squat", [[5, 100]])];

describe("fillPartialSets", () => {
  it("missing reps: reps of the same position in the latest session with the exercise", () => {
    const out = fillPartialSets("lat  pulldown", [{ kg: 35 }, { kg: 40 }, { kg: 45 }], HISTORY);
    expect(out.filled).toBe(true);
    expect(out.sets.map((s) => [s.reps, s.kg])).toEqual([[12, 35], [10, 40], [10, 45]]);
  });
  it("missing reps beyond the latest session: the most common reps over the history", () => {
    const out = fillPartialSets("Lat Pulldown", [{ kg: 1 }, { kg: 1 }, { kg: 1 }, { kg: 1 }], HISTORY);
    expect(out.sets[3]!.reps).toBe(10);
  });
  it("no history of the exercise: 12 reps, 0 kg", () => {
    expect(fillPartialSets("Rope pushdown", [{ kg: 20 }, { reps: 15 }], HISTORY).sets.map((s) => [s.reps, s.kg])).toEqual([[12, 20], [15, 0]]);
  });
  it("missing kg: the kg of the last set of the latest session", () => {
    expect(fillPartialSets("Lat Pulldown", [{ reps: 20 }], HISTORY).sets).toEqual([{ reps: 20, kg: 36, max: false }]);
  });
  it("a complete set is left as it is and nothing counts as filled", () => {
    const out = fillPartialSets("Lat Pulldown", [{ reps: 5, kg: 50 }], HISTORY);
    expect(out).toEqual({ sets: [{ reps: 5, kg: 50, max: false }], filled: false });
  });
});

describe("draft_log schema", () => {
  const args = (sets: object[]) => ({ kind: "Training", summary: "x", session: { kind: "gym", type: "Gym", exercises: [{ name: "Lat", sets }] } });
  it("accepts a set with only kg or only reps, rejects a set with neither", () => {
    expect(DraftLogArgs.safeParse(args([{ kg: 35 }, { reps: 20 }])).success).toBe(true);
    expect(DraftLogArgs.safeParse(args([{ max: true }])).success).toBe(false);
  });
});

const ex = (name: string, sets: { reps: number; kg: number; done: boolean; at?: number }[]): OpenExercise => ({ id: "e", name, sets: sets.map((s) => ({ ...s, max: false })), fresh: false, carry: false });
const set = (reps: number, kg: number) => ({ reps, kg });

describe("reportDone repeat rule", () => {
  it("every done set is in the report: the report replaces the done sets in reported order, the old set keeps its stamp", () => {
    const out = reportDone([ex("Lat", [{ reps: 20, kg: 45, done: true, at: 7 }])], [{ name: "Lat", sets: [set(12, 35), set(12, 40), set(20, 45)] }], () => "n", 99);
    expect(out[0]!.sets).toEqual([{ reps: 12, kg: 35, max: false, done: true, at: 99 }, { reps: 12, kg: 40, max: false, done: true, at: 99 }, { reps: 20, kg: 45, max: false, done: true, at: 7 }]);
  });
  it("a plain repeat adds nothing", () => {
    const cur = [ex("Lat", [{ reps: 10, kg: 30, done: true, at: 5 }, { reps: 10, kg: 30, done: true, at: 6 }])];
    expect(reportDone(cur, [{ name: "Lat", sets: [set(10, 30), set(10, 30)] }], () => "n", 99)[0]!.sets).toEqual(cur[0]!.sets);
  });
  it("equal sets are matched once each (multiset): one done set and two reported equal sets add one", () => {
    const out = reportDone([ex("Lat", [{ reps: 10, kg: 30, done: true, at: 5 }])], [{ name: "Lat", sets: [set(10, 30), set(10, 30)] }], () => "n", 99);
    expect(out[0]!.sets.map((s) => s.at)).toEqual([5, 99]);
  });
  it("a new set consumes a not-done planned slot; the rest stay planned", () => {
    const out = reportDone([ex("Lat", [{ reps: 10, kg: 30, done: true, at: 5 }, { reps: 10, kg: 30, done: false }, { reps: 10, kg: 30, done: false }])], [{ name: "Lat", sets: [set(10, 30), set(8, 35)] }], () => "n", 99);
    expect(out[0]!.sets.map((s) => [s.reps, s.done])).toEqual([[10, true], [8, true], [10, false]]);
  });
  it("a done set missing from the report: the old rule, the reported sets are appended", () => {
    const out = reportDone([ex("Lat", [{ reps: 10, kg: 30, done: true, at: 5 }])], [{ name: "Lat", sets: [set(8, 35)] }], () => "n", 99);
    expect(out[0]!.sets.map((s) => [s.reps, s.kg])).toEqual([[10, 30], [8, 35]]);
  });
  it("time exercise: same minutes is the same set", () => {
    const cur: OpenExercise[] = [{ id: "t", name: "Bike", measure: "time", sets: [{ minutes: 10, done: true, at: 5 }], fresh: false, carry: false }];
    const out = reportDone(cur, [{ name: "Bike", measure: "time", sets: [{ minutes: 10 }, { minutes: 5 }] }], () => "n", 99);
    expect(out[0]!.sets).toEqual([{ minutes: 10, done: true, at: 5 }, { minutes: 5, done: true, at: 99 }]);
  });
});
