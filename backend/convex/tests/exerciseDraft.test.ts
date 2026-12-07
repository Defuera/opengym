import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { api, internal } from "../functions/_generated/api";
import { COACH_TURN_FALLBACK } from "../functions/model/ai/jobs/coachTurn";
import { pushSession, setup, settle, stubOpenAi, TOKEN, type T } from "./helpers";

/** ADR-051: the person says what an exercise really is in the coach chat; the coach drafts the change; the person approves. */
const NOW = Date.UTC(2026, 11, 7, 18, 27);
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
const rows = () => t.run((c) => c.db.query("userExercises").collect());
const exercises = () => t.run((c) => c.db.query("exercises").collect());
const arts = () => t.run((c) => c.db.query("exerciseArt").collect());
const messages = () => t.query(api.queries.messages.list, { token: TOKEN, threadId: "th1" });
const lastAssistant = async () => (await messages()).filter((m) => m.role === "assistant").at(-1)!;
const send = (messageId: string, text: string, userExerciseId: string, answer?: { turnId: string; id: string }) =>
  t.mutation(api.commands.messages.send, { token: TOKEN, threadId: "th1", messageId, text, context: { screen: "my_exercise", userExerciseId }, ...(answer ? { answer } : {}) });
const reply = (turn: (input: any) => object) => (job: string, input: any) => (job === "coach_turn" ? JSON.stringify(turn(input)) : job === "summarise_thread" ? JSON.stringify({ summary: "s" }) : "{}"); // eslint-disable-line @typescript-eslint/no-explicit-any
const MOVE = "Lie on the floor, knees bent. Curl the shoulders up, then lower.";

async function world() {
  await t.mutation(api.commands.threads.create, { token: TOKEN, threadId: "th1", title: "Exercise" });
  const a = await t.mutation(ux.ensure, { token: TOKEN, name: "Flat Abs" });
  await t.mutation(ux.setNote, { token: TOKEN, userExerciseId: a.userExerciseId, note: "On the flat floor" });
  return a.userExerciseId;
}

describe("the exercise in view reaches coach_turn", () => {
  it("carries the row, the library exercise, the sets of the last 90 days and the plan notes, as raw data", async () => {
    const id = await world();
    await t.mutation(api.commands.sessions.save, { token: TOKEN, session: { ...pushSession("s1", NOW - 5 * 86_400_000), exercises: [{ name: "flat abs", sets: [{ reps: 15, kg: 0, max: false }] }, { name: "Dips", sets: [{ reps: 8, kg: 0, max: false }] }], planNote: "Flat abs to finish" } });
    await t.mutation(api.commands.sessions.save, { token: TOKEN, session: { ...pushSession("s0", NOW - 200 * 86_400_000), exercises: [{ name: "Flat Abs", sets: [{ reps: 99, kg: 0, max: false }] }] } });
    const calls = stubOpenAi(reply(() => ({ message: "How does one repetition go?", actions: [] })));
    await send("m1", "I do it on the flat floor", id);
    await settle(t);
    const turn = calls.find((c) => c.job === "coach_turn")!.input;
    expect(turn.exerciseInView).toMatchObject({
      userExerciseId: id,
      myName: "Flat Abs",
      myNote: "On the flat floor",
      understanding: "ai",
      loggedLast90Days: [{ date: "2026-12-02", sets: [{ reps: 15, kg: 0 }] }],
      coachTextThatNamedIt: [{ date: "2026-12-02", text: "Flat abs to finish" }],
    });
    expect(JSON.stringify(turn.exerciseInView)).not.toContain("99");
  });

  it("does not carry another person's exercise id", async () => {
    await world();
    const calls = stubOpenAi(reply(() => ({ message: "ok", actions: [] })));
    await send("m1", "hello", "ux:nope");
    await settle(t);
    expect(calls.find((c) => c.job === "coach_turn")!.input.exerciseInView).toBeUndefined();
  });
});

describe("draft_exercise", () => {
  const draft = (args: object) => reply(() => ({ message: "Here it is.", actions: [{ id: "a1", name: "draft_exercise", arguments: args }] }));

  it("stores a draft with old and new values and writes nothing", async () => {
    const id = await world();
    stubOpenAi(draft({ exerciseId: id, name: "Floor crunch", movement: MOVE, muscles: ["abs"], equipment: "mat" }));
    await send("m1", "knees bent", id);
    await settle(t);
    const a = await lastAssistant();
    expect(a).toMatchObject({
      actions: [{ name: "draft_exercise", status: "drafted" }],
      question: { answers: [{ id: "approve", label: "Approve" }, { id: "change", label: "Change something" }] },
      proposal: { type: "exercise", title: "Floor crunch", state: "open", changes: [{ label: "Name", from: "Flat Abs", to: "Floor crunch" }, { label: "Movement", to: MOVE }, { label: "Equipment", to: "mat" }, { label: "Muscles", to: "abs" }] },
    });
    expect(await exercises()).toEqual([]);
    expect((await rows())[0]).toMatchObject({ myName: "Flat Abs", understanding: "ai" });
  });

  it("drops an unknown sameAs, rejects an unknown exercise and a draft that changes nothing", async () => {
    const id = await world();
    stubOpenAi(draft({ exerciseId: id, movement: MOVE, sameAs: "cat:No_Such" }));
    await send("m1", "x", id);
    await settle(t);
    expect((await lastAssistant()).proposal).toMatchObject({ type: "exercise", changes: [{ label: "Movement", to: MOVE }] });

    stubOpenAi(draft({ exerciseId: "ux:nope", movement: MOVE }));
    await send("m2", "y", id);
    await settle(t);
    expect(await lastAssistant()).toMatchObject({ actions: [{ status: "rejected", reason: "no such exercise" }] });
    expect((await lastAssistant()).proposal).toBeUndefined();

    stubOpenAi(draft({ exerciseId: id, name: "flat abs" }));
    await send("m3", "z", id);
    await settle(t);
    expect(await lastAssistant()).toMatchObject({ actions: [{ status: "rejected", reason: "nothing would change" }] });
  });

  it("rejects over-long fields and keeps one draft per turn", async () => {
    const id = await world();
    stubOpenAi(reply(() => ({ message: "m", actions: [{ id: "a1", name: "draft_exercise", arguments: { exerciseId: id, name: "x".repeat(61) } }] })));
    await send("m1", "x", id);
    await settle(t);
    // An over-long field fails the zod check of the whole turn (ADR-004): one retry, then the plain fallback with no action and no draft.
    expect(await lastAssistant()).toMatchObject({ actions: [], text: COACH_TURN_FALLBACK });
    expect((await lastAssistant()).proposal).toBeUndefined();
    stubOpenAi(reply(() => ({ message: "m", actions: [{ id: "a1", name: "draft_exercise", arguments: { exerciseId: id, movement: MOVE } }, { id: "a2", name: "draft_exercise", arguments: { exerciseId: id, movement: "Other." } }] })));
    await send("m2", "y", id);
    await settle(t);
    expect((await lastAssistant()).actions).toMatchObject([{ status: "drafted" }, { status: "rejected", reason: "one proposal per turn" }]);
  });

  it("approve writes the exercise, sets understanding person, asks a new picture, and is idempotent", async () => {
    const id = await world();
    stubOpenAi(draft({ exerciseId: id, name: "Floor crunch", movement: MOVE }));
    await send("m1", "knees bent", id);
    await settle(t);
    const turnId = "m1";
    await send("m2", "Approve", id, { turnId, id: "approve" });
    await send("m2", "Approve", id, { turnId, id: "approve" }); // the same client id again
    await send("m3", "Approve", id, { turnId, id: "approve" }); // a second tap with a new id
    await settle(t);
    const ex = await exercises();
    expect(ex).toMatchObject([{ origin: "made", ownerUserId: "owner", name: "Floor crunch", movement: MOVE, rev: 1 }]);
    expect((await rows())[0]).toMatchObject({ myName: "Floor crunch", understanding: "person", exerciseId: ex[0]!.exerciseId, nameKeys: ["flat abs", "floor crunch"] });
    expect((await messages()).find((m) => m.proposal)!.proposal).toMatchObject({ type: "exercise", state: "applied" });
    const replies = (await messages()).filter((m) => m.role === "assistant" && m.actions?.[0]?.actionId === "approve");
    expect(replies.map((r) => r.actions![0]!.status)).toEqual(["applied", "applied"]);
    expect(replies[1]!.text).toMatch(/already/);
    expect(await arts()).toMatchObject([{ key: `@${ex[0]!.exerciseId}@1`, exerciseId: ex[0]!.exerciseId, rev: 1 }]);
  });

  it("a changed movement of an exercise that has one gets a new rev and a new picture key", async () => {
    const id = await world();
    stubOpenAi(draft({ exerciseId: id, movement: MOVE }));
    await send("m1", "a", id);
    await settle(t);
    await send("m2", "Approve", id, { turnId: "m1", id: "approve" });
    await settle(t);
    stubOpenAi(draft({ exerciseId: id, movement: "Sit up with the arms crossed." }));
    await send("m3", "b", id);
    await settle(t);
    await send("m4", "Approve", id, { turnId: "m3", id: "approve" });
    await settle(t);
    const ex = (await exercises())[0]!;
    expect(ex).toMatchObject({ movement: "Sit up with the arms crossed.", rev: 2 });
    expect((await arts()).map((a) => a.key).sort()).toEqual([`@${ex.exerciseId}@1`, `@${ex.exerciseId}@2`]);
  });

  it("sameAs points at the catalogue exercise; a name-only draft renames and confirms", async () => {
    const id = await world();
    stubOpenAi(draft({ exerciseId: id, sameAs: "cat:Hanging_Leg_Raise" }));
    await send("m1", "a", id);
    await settle(t);
    expect((await lastAssistant()).proposal).toMatchObject({ changes: [{ label: "Same as" }] });
    await send("m2", "Approve", id, { turnId: "m1", id: "approve" });
    expect((await rows())[0]).toMatchObject({ exerciseId: "cat:Hanging_Leg_Raise", understanding: "person" });

    const b = await t.mutation(ux.ensure, { token: TOKEN, name: "Abs" });
    stubOpenAi(draft({ exerciseId: b.userExerciseId, name: "Core" }));
    await send("m3", "c", b.userExerciseId);
    await settle(t);
    await send("m4", "Approve", b.userExerciseId, { turnId: "m3", id: "approve" });
    expect((await rows()).find((r) => r.userExerciseId === b.userExerciseId)).toMatchObject({ myName: "Core", understanding: "person" });
  });

  it("refuses a name another exercise holds, and a later match job does not override an approved exercise", async () => {
    const id = await world();
    await t.mutation(ux.ensure, { token: TOKEN, name: "Sit-up" });
    stubOpenAi(draft({ exerciseId: id, name: "Sit-up" }));
    await send("m1", "a", id);
    await settle(t);
    await send("m2", "Approve", id, { turnId: "m1", id: "approve" });
    expect(await lastAssistant()).toMatchObject({ actions: [{ actionId: "approve", status: "rejected" }] });
    expect((await rows()).find((r) => r.userExerciseId === id)).toMatchObject({ myName: "Flat Abs", understanding: "ai" });

    stubOpenAi(draft({ exerciseId: id, movement: MOVE }));
    await send("m3", "b", id);
    await settle(t);
    await send("m4", "Approve", id, { turnId: "m3", id: "approve" });
    const own = (await rows()).find((r) => r.userExerciseId === id)!;
    await t.mutation(internal.jobs.userExercises.applyMatch, { userId: "owner", key: "flat abs", sourceId: "Hanging_Leg_Raise", movement: "x" });
    expect((await rows()).find((r) => r.userExerciseId === id)).toMatchObject({ exerciseId: own.exerciseId, understanding: "person" });
  });
});
