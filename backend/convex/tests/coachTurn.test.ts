import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { api, internal } from "../functions/_generated/api";
import { COACH_TURN_FALLBACK, coachTurnJob } from "../functions/model/ai/jobs/coachTurn";
import { learnPlaceJob } from "../functions/model/ai/jobs/learnPlace";
import { exerciseStamp, type OpenExercise } from "../functions/model/openSession";
import { TOKEN, setup, settle, stubOpenAi, type T } from "./helpers";

/** ADR-032 step A: one chat turn with functions, sent from the session or an exercise. */
let t: T;
beforeEach(() => {
  vi.useFakeTimers();
  vi.setSystemTime(Date.UTC(2026, 10, 24, 10));
  t = setup();
});
afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllEnvs();
  vi.unstubAllGlobals();
});

const set = (done: boolean) => ({ reps: 10, kg: 40, max: false, done });
const EXERCISES: OpenExercise[] = [
  { id: "e1", name: "Squat", sets: [set(true), set(false)], fresh: false, carry: false },
  { id: "e2", name: "Single-leg stand", measure: "time", sets: [{ minutes: 1, done: false }], fresh: false, carry: false, note: "No balance board at the gym" },
  { id: "e3", name: "Leg press", sets: [set(false), set(false)], fresh: false, carry: false },
];
const BALANCE = { name: "Balance board stand", measure: "time", sets: [{ minutes: 1 }], note: "On the balance board" };
const CONTEXT = { screen: "exercise" as const, openSessionId: "s1", exerciseId: "e2" };

async function world() {
  await t.mutation(api.commands.places.save, { token: TOKEN, placeId: "p-gym", name: "Gym", text: "Rack, barbell, leg press" });
  await t.mutation(api.commands.places.save, { token: TOKEN, placeId: "p-home", name: "Home", text: "Balance board, dumbbells" });
  await t.mutation(api.commands.openSession.put, { token: TOKEN, session: { id: "s1", kind: "gym", type: "Gym", focus: "Legs", startedAt: 1000, placeId: "p-gym", exercises: EXERCISES } });
  await t.mutation(api.commands.threads.create, { token: TOKEN, threadId: "th1", title: "Coach" });
}
const send = (messageId: string, text: string, context?: object) => t.mutation(api.commands.messages.send, { token: TOKEN, threadId: "th1", messageId, text, ...(context ? { context } : {}) });
const open = () => t.query(api.queries.openSession.get, { token: TOKEN });
const messages = () => t.query(api.queries.messages.list, { token: TOKEN, threadId: "th1" });
const gym = async () => (await t.query(api.queries.places.list, { token: TOKEN })).find((p) => p.placeId === "p-gym")!;
const changes = () => t.run((c) => c.db.query("placeChanges").collect());
const turns = (calls: { job: string }[]) => calls.filter((c) => c.job === "coach_turn");
/** The coach answers coach_turn with `turn` and any other job with a valid small answer. */
const coach = (turn: (input: any) => object | string) => (job: string, input: any) => (job === "coach_turn" ? (typeof turn(input) === "string" ? (turn(input) as string) : JSON.stringify(turn(input))) : job === "summarise_thread" ? JSON.stringify({ summary: "s" }) : "{}"); // eslint-disable-line @typescript-eslint/no-explicit-any

const balanceTurn = (input: any) => // eslint-disable-line @typescript-eslint/no-explicit-any
  input.currentExercise
    ? {
        message: "Swapped the stand for the balance board, and noted the board at the Gym.",
        actions: [
          { id: "a1", name: "update_place", arguments: { placeId: input.sessionPlace.placeId, add: "Balance board", evidence: "person_said" } },
          { id: "a2", name: "replace_open_exercise", arguments: { exerciseId: input.currentExercise.id, exercise: BALANCE } },
        ],
      }
    : { message: "?", actions: [] };

describe("the balance-board case (owner, 2026-11-24)", () => {
  it("replaces one exercise, keeps the place, updates the Gym text and logs the evidence, in one turn", async () => {
    await world();
    const before = (await open()).session!;
    const calls = stubOpenAi(coach(balanceTurn));
    await send("m1", "I do have a balance board", CONTEXT);
    await settle(t);

    // The model saw the server's session with ids and the place facts.
    const input = turns(calls)[0]!.input;
    expect(input).toMatchObject({ screen: "exercise", currentExercise: { id: "e2" }, sessionPlace: { placeId: "p-gym", name: "Gym" }, openSession: { id: "s1", place: "Gym" } });
    expect(input.openSession.exercises.map((e: { personsWork: boolean }) => e.personsWork)).toEqual([true, false, false]);
    expect(input.places).toContainEqual({ placeId: "p-gym", name: "Gym", equipment: "Rack, barbell, leg press", knowledge: "partial", isSessionPlace: true });

    const r = await open();
    expect(r).toMatchObject({ rev: 2, updatedBy: "coach" });
    const s = r.session!;
    expect(s.placeId).toBe("p-gym");
    expect(s.exercises).toHaveLength(3);
    expect(s.exercises[0]).toEqual(before.exercises[0]);
    expect(s.exercises[2]).toEqual(before.exercises[2]);
    expect(s.exercises[1]).toMatchObject({ name: "Balance board stand", measure: "time", sets: [{ minutes: 1, done: false }], note: "On the balance board" });
    expect(s.exercises[1]!.id).not.toBe("e2");

    expect((await gym()).text).toBe("Rack, barbell, leg press\nBalance board");
    expect(await changes()).toMatchObject([
      { placeId: "p-gym", source: "user" },
      { placeId: "p-home", source: "user" },
      { placeId: "p-gym", source: "chat", evidence: "person_said", quote: "I do have a balance board", before: "Rack, barbell, leg press", after: "Rack, barbell, leg press\nBalance board" },
    ]);
    const ms = await messages();
    expect(ms[0]).toMatchObject({ role: "user", context: CONTEXT });
    expect(ms[1]).toMatchObject({
      role: "assistant",
      turnId: "m1",
      text: "Swapped the stand for the balance board, and noted the board at the Gym.",
      actions: [
        { actionId: "a1", name: "update_place", status: "applied", detail: "Gym: added Balance board" },
        { actionId: "a2", name: "replace_open_exercise", status: "applied", detail: "Single-leg stand → Balance board stand" },
      ],
    });
    expect(await t.run((c) => c.db.query("aiCalls").withIndex("by_user_and_job", (q) => q.eq("userId", "owner").eq("job", "coach_turn")).collect())).toHaveLength(1);
  });

  it("a repeated turn changes nothing more", async () => {
    await world();
    const calls = stubOpenAi(coach(balanceTurn));
    await send("m1", "I do have a balance board", CONTEXT);
    await settle(t);
    const after = await open();
    await t.action(internal.jobs.coachTurn.run, { userId: "owner", threadId: "th1", messageId: "m1" });
    await settle(t);
    expect(turns(calls)).toHaveLength(2);
    expect(await open()).toEqual(after);
    expect((await gym()).text).toBe("Rack, barbell, leg press\nBalance board");
    expect((await changes()).filter((c) => c.source === "chat")).toHaveLength(1);
    expect((await messages()).filter((m) => m.role === "assistant")).toHaveLength(1);
    const th = (await t.query(api.queries.threads.list, { token: TOKEN }))[0]!;
    expect(th).toMatchObject({ status: "idle", pending: 0 });
  });

  it("the mock provider plays the same case", async () => {
    vi.stubEnv("AI_PROVIDER", "mock");
    await world();
    await send("m1", "I do have a balance board", CONTEXT);
    await settle(t);
    const s = (await open()).session!;
    expect(s.exercises.map((e) => e.name)).toEqual(["Squat", "Balance board stand", "Leg press"]);
    expect(s.placeId).toBe("p-gym");
    expect((await gym()).text).toContain("Balance board");
  });
});

describe("the coach turn refuses what it may not do", () => {
  it("an exercise with a done set is not renamed or changed in kind", async () => {
    await world();
    stubOpenAi(coach(() => ({ message: "Changed squat.", actions: [{ id: "a1", name: "replace_open_exercise", arguments: { exerciseId: "e1", exercise: BALANCE } }] })));
    await send("m1", "change the squat", { ...CONTEXT, exerciseId: "e1" });
    await settle(t);
    expect(await open()).toMatchObject({ rev: 1, updatedBy: "app" });
    const a = (await messages())[1]!;
    expect(a.actions).toEqual([{ actionId: "a1", name: "replace_open_exercise", status: "rejected", reason: "the person has done a set of it or commented on it: only its not-done sets can change, not its name or kind" }]);
  });

  it("an exercise with a done set gets new not-done sets and keeps the done set as logged (Glute Drive, 2026-11-27)", async () => {
    await world();
    stubOpenAi(coach(() => ({ message: "Set 2 is now 12 x 20 kg.", actions: [{ id: "a1", name: "replace_open_exercise", arguments: { exerciseId: "e1", exercise: { name: "Squat", sets: [{ reps: 12, kg: 20 }] } } }] })));
    await send("m1", "I try 20 kg", { ...CONTEXT, exerciseId: "e1" });
    await settle(t);
    const sets = (await open()).session!.exercises.find((e) => e.id === "e1")!.sets;
    expect(sets).toEqual([set(true), { reps: 12, kg: 20, max: false, done: false }]);
    expect((await messages())[1]!.actions).toMatchObject([{ actionId: "a1", status: "applied" }]);
  });

  it("the trace of the turn in aiCalls holds the result of each action, the rejected ones with the reason", async () => {
    await world();
    stubOpenAi(coach(() => ({ message: "Done.", actions: [{ id: "a1", name: "replace_open_exercise", arguments: { exerciseId: "e1", exercise: BALANCE } }, { id: "a2", name: "remove_open_exercise", arguments: { exerciseId: "e3" } }] })));
    await send("m1", "change the squat and drop the leg press", { ...CONTEXT, exerciseId: "e1" });
    await settle(t);
    const [call] = await t.run((c) => c.db.query("aiCalls").withIndex("by_user_and_job", (q) => q.eq("userId", "owner").eq("job", "coach_turn")).collect());
    expect(call).toMatchObject({
      ref: "m1",
      path: "ai",
      actions: [
        { actionId: "a1", name: "replace_open_exercise", status: "rejected", reason: "the person has done a set of it or commented on it: only its not-done sets can change, not its name or kind" },
        { actionId: "a2", name: "remove_open_exercise", status: "applied" },
      ],
    });
    // The same results are on the message the person reads.
    expect((await messages())[1]!.actions).toMatchObject([{ status: "rejected" }, { status: "applied" }]);
  });

  for (const [label, action] of [
    ["an unknown tool name", { id: "a1", name: "set_open_session_place", arguments: { placeId: "p-home" } }],
    ["bad arguments", { id: "a1", name: "replace_open_exercise", arguments: { exerciseId: "e2" } }],
  ] as const) {
    it(`${label}: one retry, then the fallback with no writes`, async () => {
      await world();
      const calls = stubOpenAi(coach(() => ({ message: "Moved you home.", actions: [action] })));
      await send("m1", "I do have a balance board", CONTEXT);
      await settle(t);
      expect(turns(calls)).toHaveLength(2);
      expect(await open()).toMatchObject({ rev: 1, updatedBy: "app", session: { placeId: "p-gym" } });
      expect((await gym()).text).toBe("Rack, barbell, leg press");
      expect((await changes()).filter((c) => c.source === "chat")).toHaveLength(0);
      expect((await messages())[1]).toMatchObject({ role: "assistant", text: COACH_TURN_FALLBACK, actions: [], turnId: "m1" });
    });
  }

  it("a stale rev or another session id is rejected", async () => {
    await world();
    await send("m1", "swap it", CONTEXT);
    await t.mutation(api.commands.openSession.put, { token: TOKEN, session: { id: "s1", kind: "gym", type: "Gym", startedAt: 1000, placeId: "p-gym", exercises: EXERCISES } }); // rev 2: the phone changed it
    const replace = { id: "a1", name: "replace_open_exercise", arguments: { exerciseId: "e2", exercise: BALANCE } };
    const stale = await t.mutation(internal.jobs.coachTurn.save, { userId: "owner", threadId: "th1", turnId: "m1", openSessionId: "s1", rev: 1, message: "x", actions: [replace], sources: [] });
    expect(stale).toEqual([{ actionId: "a1", name: "replace_open_exercise", status: "rejected", reason: "the session changed since the coach read it" }]);
    const other = await t.mutation(internal.jobs.coachTurn.save, { userId: "owner", threadId: "th1", turnId: "m2", openSessionId: "s0", rev: 2, message: "x", actions: [replace], sources: [] });
    expect(other[0]).toMatchObject({ status: "rejected", reason: "another session is open now" });
    expect((await open()).rev).toBe(2);
  });

  it("the app wrote to the session while the coach thought: removes of untouched exercises still apply together (ADR-045)", async () => {
    await world();
    await send("m1", "remove the rest", CONTEXT);
    const seen = { exercises: EXERCISES.map((e) => ({ id: e.id, stamp: exerciseStamp(e) })), placeId: "p-gym" };
    // The phone saves again (rev 2) and the person ticks a set of Squat; Single-leg stand and Leg press are as the coach read them.
    const ticked = EXERCISES.map((e) => (e.id === "e1" ? { ...e, sets: [set(true), set(true)] } : e));
    await t.mutation(api.commands.openSession.put, { token: TOKEN, session: { id: "s1", kind: "gym", type: "Gym", startedAt: 1000, placeId: "p-gym", exercises: ticked } });
    const rm = (id: string, ex: string) => ({ id, name: "remove_open_exercise", arguments: { exerciseId: ex } });
    const r = await t.mutation(internal.jobs.coachTurn.save, { userId: "owner", threadId: "th1", turnId: "m1", openSessionId: "s1", rev: 1, seen, message: "I removed the other planned exercises.", actions: [rm("a1", "e2"), rm("a2", "e3"), rm("a3", "e1")], sources: [] });
    expect(r.map((x) => x.status)).toEqual(["applied", "applied", "rejected"]);
    expect((await open()).session!.exercises.map((e) => e.id)).toEqual(["e1"]);
    expect((await open()).rev).toBe(3);
  });

  it("an exercise that changed since the coach read it is refused; the others apply; the text says what was not done", async () => {
    await world();
    await send("m1", "remove the rest", CONTEXT);
    const seen = { exercises: EXERCISES.map((e) => ({ id: e.id, stamp: exerciseStamp(e) })), placeId: "p-gym" };
    const changed = EXERCISES.map((e) => (e.id === "e3" ? { ...e, comment: "knee hurt" } : e));
    await t.mutation(api.commands.openSession.put, { token: TOKEN, session: { id: "s1", kind: "gym", type: "Gym", startedAt: 1000, placeId: "p-gym", exercises: changed } });
    const rm = (id: string, ex: string) => ({ id, name: "remove_open_exercise", arguments: { exerciseId: ex } });
    const r = await t.mutation(internal.jobs.coachTurn.save, { userId: "owner", threadId: "th1", turnId: "m1", openSessionId: "s1", rev: 1, seen, message: "I removed the other planned exercises.", actions: [rm("a1", "e2"), rm("a2", "e3")], sources: [] });
    expect(r).toMatchObject([{ status: "applied" }, { status: "rejected", reason: "the session changed since the coach read it" }]);
    const text = (await messages()).find((m) => m.role === "assistant")!.text;
    expect(text).toBe("I removed the other planned exercises.\n\nNot done: remove Leg press (the session changed since the coach read it). Ask me again if you still want it.");
  });

  it("every rejected action is named in the text", async () => {
    await world();
    await send("m1", "swap it", CONTEXT);
    await t.mutation(api.commands.openSession.put, { token: TOKEN, session: { id: "s1", kind: "gym", type: "Gym", startedAt: 1000, placeId: "p-gym", exercises: EXERCISES } });
    await t.mutation(internal.jobs.coachTurn.save, { userId: "owner", threadId: "th1", turnId: "m1", openSessionId: "s1", rev: 1, message: "Swapped.", actions: [{ id: "a1", name: "replace_open_exercise", arguments: { exerciseId: "e2", exercise: BALANCE } }], sources: [] });
    expect((await messages()).find((m) => m.role === "assistant")!.text).toContain("Not done: change Single-leg stand to Balance board stand (the session changed since the coach read it).");
  });

  it("a place change needs the person's own words or photo; an avoided exercise is refused; ids are used once", async () => {
    await world();
    await t.run((c) => c.db.insert("limits", { userId: "owner", limitId: "l1", part: "left_knee", title: "Knee", status: "active", rules: [{ kind: "avoid", text: "no stands", exercises: ["Balance board stand"] }] }));
    await send("m1", "hi", CONTEXT);
    const r = await t.mutation(internal.jobs.coachTurn.save, { userId: "owner", 
      threadId: "th1",
      turnId: "m1",
      openSessionId: "s1",
      rev: 1,
      message: "x",
      actions: [
        { id: "a1", name: "update_place", arguments: { placeId: "p-gym", add: "Bike", evidence: "seen_in_photo" } },
        { id: "a2", name: "replace_open_exercise", arguments: { exerciseId: "e2", exercise: BALANCE } },
        { id: "a3", name: "remove_open_exercise", arguments: { exerciseId: "e3" } },
        { id: "a3", name: "remove_open_exercise", arguments: { exerciseId: "e2" } },
      ],
      sources: [],
    });
    expect(r.map((x) => [x.actionId, x.status, x.reason])).toEqual([
      ["a1", "rejected", "no photo in this turn"],
      ["a2", "rejected", "a limit marks this exercise avoid"],
      ["a3", "applied", undefined],
      ["a3", "rejected", "the action id is used twice"],
    ]);
    expect((await open()).session!.exercises.map((e) => e.id)).toEqual(["e1", "e2"]);
  });

  it("a rebuild is a proposal: the open session is not changed (see coachProposal.test.ts)", async () => {
    await world();
    stubOpenAi(coach(() => ({ message: "New session.", actions: [{ id: "a1", name: "rebuild_open_session", arguments: { exercises: [BALANCE, { name: "Squat", sets: [{ reps: 5, kg: 60, max: false }] }], focus: "Balance" } }] })));
    await send("m1", "make the whole session about balance", { screen: "session", openSessionId: "s1" });
    await settle(t);
    expect(await open()).toMatchObject({ rev: 1, updatedBy: "app", session: { placeId: "p-gym", exercises: EXERCISES } });
    expect((await messages())[1]!.actions).toEqual([{ actionId: "a1", name: "rebuild_open_session", status: "drafted", detail: "Proposed: 2 exercises" }]);
  });
});

describe("question, context and the old path", () => {
  it("a question with quick answers is stored and returned by the messages query; nothing else is written", async () => {
    await world();
    stubOpenAi(coach(() => ({ message: "Does your gym have a balance board?", actions: [], question: { text: "Balance board at the Gym?", answers: [{ id: "yes", label: "Yes" }, { id: "no", label: "No" }] } })));
    await send("m1", "this exercise is odd", CONTEXT);
    await settle(t);
    expect((await messages())[1]).toMatchObject({ text: "Does your gym have a balance board?", actions: [], question: { text: "Balance board at the Gym?", answers: [{ id: "yes", label: "Yes" }, { id: "no", label: "No" }] } });
    expect((await open()).rev).toBe(1);
  });

  it("a send without context, or from the start screen, is a chat turn: the coach turn answers and no old reply runs", async () => {
    vi.stubEnv("AI_PROVIDER", "mock");
    await world();
    await send("m1", "hello");
    await settle(t);
    await send("m2", "hello again", { screen: "start" });
    await settle(t);
    const as = (await messages()).filter((m) => m.role === "assistant");
    expect(as).toHaveLength(2);
    for (const a of as) {
      expect(a.text).toBe("Mock coach: noted.");
      expect(a.actions).toEqual([]);
    }
    expect(as.map((a) => a.turnId)).toEqual(["m1", "m2"]);
    const calls = await t.run((c) => c.db.query("aiCalls").withIndex("by_user_and_job", (q) => q.eq("userId", "owner").eq("job", "coach_turn")).collect());
    expect(calls).toHaveLength(2);
    expect(await t.run((c) => c.db.query("aiCalls").withIndex("by_user_and_job", (q) => q.eq("userId", "owner").eq("job", "chat")).collect())).toHaveLength(0);
  });

  it("rejects a context id that is too long", async () => {
    await world();
    await expect(send("m1", "x", { screen: "session", openSessionId: "x".repeat(101) })).rejects.toThrow(/context.openSessionId/);
  });
});

/** ADR-040: one reply for quick messages. */
describe("quick messages get one reply", () => {
  const photo = async (fileId: string) => {
    const storageId = await t.run((c) => c.storage.store(new Blob([new Uint8Array([1, 2, 3])], { type: "image/png" })));
    await t.mutation(api.commands.files.register, { token: TOKEN, fileId, storageId, name: `${fileId}.png`, mime: "image/png", size: 3 });
  };
  const sendFiles = (messageId: string, text: string, fileIds: string[], context?: object) => t.mutation(api.commands.messages.send, { token: TOKEN, threadId: "th1", messageId, text, fileIds, ...(context ? { context } : {}) });
  const waits = async () => (await t.run((c) => c.db.system.query("_scheduled_functions").collect())).filter((f) => f.name.includes("coachTurn:run")).map((f) => f.scheduledTime - Date.now());
  const thread = async () => (await t.query(api.queries.threads.list, { token: TOKEN }))[0]!;

  it("a photo with a short text, then the question: one reply; pending ends at 0; the photo counts for the second message", async () => {
    await world();
    await photo("p1");
    const calls = stubOpenAi(coach(() => ({ message: "Noted the dumbbells.", actions: [{ id: "a1", name: "update_place", arguments: { placeId: "p-gym", add: "Technogym rack", evidence: "seen_in_photo" } }] })));
    await sendFiles("m1", "See attached.", ["p1"], { screen: "chat" });
    await send("m2", "What exercise should I use to track bicep curls with these?", { screen: "chat" });
    expect((await thread()).pending).toBe(2);
    await settle(t);
    expect(turns(calls)).toHaveLength(1);
    const as = (await messages()).filter((m) => m.role === "assistant");
    expect(as).toHaveLength(1);
    expect(as[0]).toMatchObject({ turnId: "m2", actions: [{ actionId: "a1", name: "update_place", status: "applied" }] });
    expect(await thread()).toMatchObject({ pending: 0, status: "idle" });
  });

  it("a message answered before the next one arrives keeps its own reply", async () => {
    await world();
    stubOpenAi(coach(() => ({ message: "ok", actions: [] })));
    await send("m1", "first question here", { screen: "chat" });
    await settle(t);
    await send("m2", "second question here", { screen: "chat" });
    await settle(t);
    expect((await messages()).filter((m) => m.role === "assistant").map((m) => m.turnId)).toEqual(["m1", "m2"]);
    expect(await thread()).toMatchObject({ pending: 0, status: "idle" });
  });

  it("only a message with files and almost no text waits for a follow-up", async () => {
    await world();
    await photo("p1");
    await sendFiles("m1", "See attached.", ["p1"]);
    await sendFiles("m2", "This photo shows the dumbbells I use for my curls", ["p1"]);
    await send("m3", "hello");
    const [short, long, plain] = (await waits()).sort((a, b) => b - a).length === 3 ? await waits() : [];
    expect(short).toBeGreaterThanOrEqual(2000);
    expect(long).toBeLessThan(100);
    expect(plain).toBeLessThan(100);
  });
});

describe("prompts say that place knowledge is partial", () => {
  it("coach_turn and learn_place", () => {
    const ct = coachTurnJob.build({ contextBlock: "CTX", history: [{ role: "user", content: "hi" }], turn: { screen: "session" }, limits: [] });
    expect(ct.system).toContain("never a full list");
    expect(ct.system).toContain("unknown, not missing");
    expect(ct.system).toContain("ONLY when the person asks to change the whole session");
    expect(ct.system).toContain("set_session_place ONLY when the person");
    expect(ct.messages[0]!.content).toContain("INPUT_JSON:");
    expect(learnPlaceJob.build({ place: { name: "Gym", equipment: "" }, otherPlaces: [], sentence: "x" }).system).toContain("only when the person said so");
  });
});

describe("one prompt and the same data on every screen (owner's words 2026-11-24)", () => {
  const build = (screen: string) => coachTurnJob.build({ contextBlock: "CTX", history: [{ role: "user", content: "hi" }], turn: { screen }, limits: [] });
  it("the system prompt is the same on every screen and holds logging, drafts, programs, session and places", () => {
    const systems = ["log", "chat", "session", "exercise", "goal", "program"].map((x) => build(x).system);
    expect(new Set(systems).size).toBe(1);
    for (const w of ["draft_log", "propose_program", "rebuild_open_session", "update_place", "currentLogDraft", "categoriesInUse", "goalsYouMayChange"]) expect(systems[0]).toContain(w);
    expect(systems[0]).not.toContain("tell the person to use Log");
  });

  it("every screen gets today, the time now and the categories in use; the session tools work from the log chat thread", async () => {
    await world();
    await t.mutation(api.commands.entries.save, { token: TOKEN, entryId: "e0", text: "lunch", at: Date.now(), fileIds: [] }).catch(() => undefined);
    const calls = stubOpenAi(coach(() => ({ message: "Removed it.", actions: [{ id: "a1", name: "remove_open_exercise", arguments: { exerciseId: "e3" } }] })));
    await send("m1", "drop the leg press", { screen: "log", openSessionId: "s1" });
    await settle(t);
    await send("m2", "again", { screen: "chat" });
    await settle(t);
    for (const c of turns(calls)) expect(c.input).toMatchObject({ today: expect.any(String), now: expect.any(String) });
    expect((await open()).session!.exercises.map((e) => e.id)).toEqual(["e1", "e2"]);
  });

  it("photos of other entries are not sent; the photos of the entry in view are (aiCalls images)", async () => {
    await world();
    const storageId = await t.run((c) => c.storage.store(new Blob([new Uint8Array([1, 2, 3])], { type: "image/png" })));
    for (const id of ["p1", "p2", "p3"]) await t.mutation(api.commands.files.register, { token: TOKEN, fileId: id, storageId, name: `${id}.png`, mime: "image/png", size: 3 });
    const e = (entryId: string, fileIds: string[]) => t.mutation(api.commands.entries.save, { token: TOKEN, entry: { entryId, text: "x", fileIds, at: Date.now() - 3_600_000, createdAt: Date.now() - 3_600_000 } });
    await e("eA", ["p1", "p2"]);
    await e("eB", ["p3"]);
    stubOpenAi(coach(() => ({ message: "ok", actions: [] })));
    const images = async () => (await t.run((c) => c.db.query("aiCalls").withIndex("by_user_and_job", (q) => q.eq("userId", "owner").eq("job", "coach_turn")).order("desc").first()))!.images;
    await send("m1", "what do you know about my knee?", { screen: "chat" });
    await settle(t);
    expect(await images()).toBe(0);
    await send("m2", "what is in this entry?", { screen: "chat", entryId: "eA" });
    await settle(t);
    expect(await images()).toBe(2);
  });
});
