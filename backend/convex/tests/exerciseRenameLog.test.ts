import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { api } from "../functions/_generated/api";
import { pushSession, setup, settle, stubOpenAi, TOKEN, type T } from "./helpers";

/** ADR-051 addendum 2026-12-08: the person's approved name change reaches the open session and every logged session. */
const NOW = Date.UTC(2026, 11, 8, 9, 0);
const OLD = "Rear delts dumbell side raises";
const NEW = "Standing Dumbbell Lateral Raise";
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

const ux = api.commands.userExercises;
const sets = [{ reps: 12, kg: 8, max: false }, { reps: 10, kg: 8, max: true, failed: true }];
const session = (id: string, endedAt: number, names: string[]) => ({ ...pushSession(id, endedAt), exercises: names.map((name) => ({ name, sets })) });
const stored = () => t.run((c) => c.db.query("sessions").collect());
const namesOf = async (id: string) => (await stored()).find((s) => s.sessionId === id)!.exercises.map((e) => e.name);
const openRow = () => t.run((c) => c.db.query("openSession").first());
const openEx = (id: string, name: string) => ({ id, name, sets: [{ reps: 12, kg: 8, done: true }, { reps: 10, kg: 8, done: false }], fresh: false, carry: false, comment: "felt ok" });

async function ensure(name: string) {
  return (await t.mutation(ux.ensure, { token: TOKEN, name })).userExerciseId as string;
}

describe("rename in the log", () => {
  it("renames matching exercises in finished sessions and the open session, and only the name", async () => {
    const id = await ensure(OLD);
    await t.mutation(api.commands.sessions.save, { token: TOKEN, session: { ...session("s1", NOW - 5 * 86_400_000, [`  ${OLD.toUpperCase()}  `, "Dips"]), skipped: [{ name: OLD, planned: [] }] } });
    await t.mutation(api.commands.sessions.save, { token: TOKEN, session: session("s2", NOW - 3 * 86_400_000, ["Dips", `${OLD} extra`, "Rear delts dumbell side"]) });
    await t.mutation(api.commands.openSession.put, { token: TOKEN, session: { id: "o1", kind: "gym", type: "Gym", startedAt: 1, exercises: [openEx("e1", OLD), openEx("e2", "Squat")] } });
    await t.mutation(ux.rename, { token: TOKEN, userExerciseId: id, myName: NEW });
    await settle(t);
    expect(await namesOf("s1")).toEqual([NEW, "Dips"]);
    expect((await stored()).find((s) => s.sessionId === "s1")!.skipped![0]!.name).toBe(NEW);
    expect((await stored()).find((s) => s.sessionId === "s1")!.exercises[0]!.sets).toEqual(sets);
    expect(await namesOf("s2")).toEqual(["Dips", `${OLD} extra`, "Rear delts dumbell side"]);
    const open = (await openRow())!;
    expect(open).toMatchObject({ rev: 2, updatedBy: "coach" });
    expect(open.exercises.map((e) => e.name)).toEqual([NEW, "Squat"]);
    expect(open.exercises[0]).toMatchObject({ id: "e1", comment: "felt ok", sets: [{ done: true }, { done: false }] });
  });

  it("leaves another person's sessions alone and is idempotent", async () => {
    const id = await ensure(OLD);
    await t.mutation(api.commands.sessions.save, { token: TOKEN, session: session("s1", NOW - 86_400_000, [OLD]) });
    await t.run((c) => c.db.insert("sessions", { ...{ sessionId: "x1", kind: "gym" as const, type: "Gym", startedAt: 1, endedAt: 2, exercises: [{ name: OLD, sets: [] }], source: "app" as const }, userId: "other" }));
    await t.mutation(ux.rename, { token: TOKEN, userExerciseId: id, myName: NEW });
    await settle(t);
    const before = JSON.stringify(await stored());
    expect((await stored()).find((s) => s.userId === "other")!.exercises[0]!.name).toBe(OLD);
    await t.mutation(ux.rename, { token: TOKEN, userExerciseId: id, myName: NEW });
    await settle(t);
    expect(JSON.stringify(await stored())).toBe(before);
  });

  it("an older name of the exercise is renamed too, and a rename back works", async () => {
    const id = await ensure(OLD);
    await t.mutation(ux.rename, { token: TOKEN, userExerciseId: id, myName: "Side raise" });
    await t.mutation(api.commands.sessions.save, { token: TOKEN, session: session("s1", NOW - 86_400_000, [OLD, "Side raise"]) });
    await t.mutation(ux.rename, { token: TOKEN, userExerciseId: id, myName: NEW });
    await settle(t);
    expect(await namesOf("s1")).toEqual([NEW, NEW]);
    await t.mutation(ux.rename, { token: TOKEN, userExerciseId: id, myName: OLD });
    await settle(t);
    expect(await namesOf("s1")).toEqual([OLD, OLD]);
  });

  it("more sessions than one batch are all renamed by the scheduled follow-up", async () => {
    const id = await ensure(OLD);
    for (let i = 0; i < 95; i++) await t.mutation(api.commands.sessions.save, { token: TOKEN, session: session(`s${String(i).padStart(3, "0")}`, NOW - (i + 1) * 3_600_000, [OLD]) });
    await t.mutation(ux.rename, { token: TOKEN, userExerciseId: id, myName: NEW });
    const firstPass = (await stored()).filter((s) => s.exercises[0]!.name === NEW).length;
    expect(firstPass).toBe(40);
    await settle(t);
    expect((await stored()).every((s) => s.exercises[0]!.name === NEW)).toBe(true);
  });

  it("the approved exercise draft does the same", async () => {
    await t.mutation(api.commands.threads.create, { token: TOKEN, threadId: "th1", title: "Exercise" });
    const id = await ensure(OLD);
    await t.mutation(api.commands.sessions.save, { token: TOKEN, session: session("s1", NOW - 86_400_000, [OLD]) });
    await t.mutation(api.commands.openSession.put, { token: TOKEN, session: { id: "o1", kind: "gym", type: "Gym", startedAt: 1, exercises: [openEx("e1", OLD)] } });
    stubOpenAi((job) => (job === "coach_turn" ? JSON.stringify({ message: "Here.", actions: [{ id: "a1", name: "draft_exercise", arguments: { exerciseId: id, name: NEW } }] }) : job === "summarise_thread" ? JSON.stringify({ summary: "s" }) : "{}"));
    const send = (messageId: string, text: string, answer?: { turnId: string; id: string }) =>
      t.mutation(api.commands.messages.send, { token: TOKEN, threadId: "th1", messageId, text, context: { screen: "my_exercise", userExerciseId: id }, ...(answer ? { answer } : {}) });
    await send("m1", "call it that");
    await settle(t);
    expect(await namesOf("s1")).toEqual([OLD]); // a draft changes nothing
    await send("m2", "Approve", { turnId: "m1", id: "approve" });
    await send("m3", "Approve", { turnId: "m1", id: "approve" });
    await settle(t);
    expect(await namesOf("s1")).toEqual([NEW]);
    expect((await openRow())!).toMatchObject({ rev: 2, exercises: [{ name: NEW }] });
  });
});

describe("the picture and the understanding follow the edited exercise", () => {
  const MOVE = "Stand, raise both dumbbells to the sides to shoulder height, lower slowly.";
  const arts = () => t.run((c) => c.db.query("exerciseArt").collect());
  const artOf = (name: string) => t.query(api.queries.exerciseArt.get, { token: TOKEN, names: [name] }).then((r) => r[0]!);
  const url = (r: { url: string | null }) => r.url;

  async function approved() {
    await t.mutation(api.commands.threads.create, { token: TOKEN, threadId: "th1", title: "Exercise" });
    const id = await ensure(OLD);
    await t.mutation(api.commands.sessions.save, { token: TOKEN, session: session("past", NOW - 86_400_000, [OLD]) });
    stubOpenAi((job) => (job === "coach_turn" ? JSON.stringify({ message: "Here.", actions: [{ id: "a1", name: "draft_exercise", arguments: { exerciseId: id, name: NEW, movement: MOVE } }] }) : "{}"));
    const send = (messageId: string, text: string, answer?: { turnId: string; id: string }) =>
      t.mutation(api.commands.messages.send, { token: TOKEN, threadId: "th1", messageId, text, context: { screen: "my_exercise", userExerciseId: id }, ...(answer ? { answer } : {}) });
    await send("m1", "x");
    await settle(t);
    await send("m2", "Approve", { turnId: "m1", id: "approve" });
    const ex = (await t.run((c) => c.db.query("exercises").collect()))[0]!;
    return { id, ex };
  }
  const draw = (key: string, exerciseId: string, rev: number, status: "pending" | "ready") =>
    t.run(async (c) => {
      const storageId = status === "ready" ? await c.storage.store(new Blob([key])) : undefined;
      await c.db.insert("exerciseArt", { key, name: NEW, status, exerciseId, rev, ...(storageId ? { storageId } : {}), createdAt: 1, updatedAt: 1 });
    });

  it("a logged name, old or new (also in a past session), resolves to the new movement", async () => {
    const { id, ex } = await approved();
    expect(ex.movement).toBe(MOVE);
    for (const name of [OLD, NEW, ` ${NEW.toUpperCase()} `]) {
      expect(await t.query(api.queries.userExercises.get, { token: TOKEN, name })).toMatchObject({ userExerciseId: id, myName: NEW, exercise: { movement: MOVE } });
    }
    expect(await namesOf("past")).toEqual([NEW]);
  });

  it("the card finds the picture of the current rev under the new name, and the previous rev while the new one is drawn", async () => {
    const { ex } = await approved();
    expect(await artOf(NEW)).toMatchObject({ status: "pending", url: null }); // the picture of rev 1 is being drawn
    await t.run(async (c) => { const a = (await c.db.query("exerciseArt").collect())[0]!; await c.db.patch(a._id, { status: "ready", storageId: await c.storage.store(new Blob(["rev1"])) }); });
    const r1 = url(await artOf(NEW));
    expect(r1).toBeTruthy();
    expect(url(await artOf(OLD))).toBe(r1); // the old name is the same exercise
    // The movement changes: rev 2 is drawn. The picture of rev 1 shows until it is ready.
    await t.run(async (c) => { const e = (await c.db.query("exercises").collect())[0]!; await c.db.patch(e._id, { rev: 2 }); });
    await draw(`@${ex.exerciseId}@2`, ex.exerciseId, 2, "pending");
    expect(await artOf(NEW)).toMatchObject({ status: "pending", url: r1 });
    const rev2 = (await arts()).find((a) => a.rev === 2)!;
    await t.run(async (c) => c.db.patch(rev2._id, { status: "ready", storageId: await c.storage.store(new Blob(["rev2"])) }));
    const r2 = url(await artOf(NEW));
    expect(r2).toBeTruthy();
    expect(r2).not.toBe(r1);
  });

  it("asking for the picture of the renamed exercise makes no name-keyed picture", async () => {
    const { ex } = await approved();
    await t.mutation(api.commands.exerciseArt.request, { token: TOKEN, names: [NEW] });
    await t.mutation(api.commands.exerciseArt.request, { token: TOKEN, names: [OLD] });
    expect((await arts()).map((a) => a.key)).toEqual([`@${ex.exerciseId}@1`]);
  });
});
