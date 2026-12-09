import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { api, internal } from "../functions/_generated/api";
import { DescribeExerciseSchema, describeExerciseJob } from "../functions/model/ai/jobs/describeExercise";
import { TOKEN, pushSession, setup, settle, type T } from "./helpers";

const NOW = Date.UTC(2026, 11, 9, 12);
const DAY = 86_400_000;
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
const ensure = (name: string) => t.mutation(ux.ensure, { token: TOKEN, name });
const rows = () => t.run((c) => c.db.query("userExercises").collect());
const exercises = () => t.run((c) => c.db.query("exercises").collect());
const arts = () => t.run((c) => c.db.query("exerciseArt").collect());
const request = (names: string[]) => t.mutation(api.commands.exerciseArt.request, { token: TOKEN, names });

type Reply = { known: boolean; movement?: string; muscles?: string[]; equipment?: string };
/** The chat answers describe_exercise with `describe(input)`; images are stubbed and their prompts recorded. */
function stub(describe: (input: any) => Reply | string) { // eslint-disable-line @typescript-eslint/no-explicit-any
  vi.stubEnv("AI_PROVIDER", "openai");
  vi.stubEnv("OPENAI_API_KEY", "test-key");
  vi.stubEnv("OPENAI_MODEL", "test-model");
  const log = { described: [] as { myName: string; library: unknown; sets: unknown[]; places: string[]; planNotes: string[] }[], prompts: [] as string[], chat: [] as string[] };
  let drawn = 0;
  vi.stubGlobal("fetch", async (url: string, init?: RequestInit) => {
    const u = String(url);
    if (u.endsWith("/v1/chat/completions")) {
      const body = JSON.parse(init!.body as string);
      const system: string = body.messages[0].content;
      const user: string = body.messages[body.messages.length - 1].content;
      const job = system.match(/^JOB: (\w+)/m)?.[1] ?? "";
      log.chat.push(job);
      const input = JSON.parse(user.slice(user.indexOf("INPUT_JSON:\n") + 12));
      if (job === "describe_exercise") log.described.push(input);
      const out = job === "describe_exercise" ? describe(input) : { id: null };
      return new Response(JSON.stringify({ choices: [{ message: { content: typeof out === "string" ? out : JSON.stringify(out) } }] }), { status: 200 });
    }
    if (u.includes("/v1/images/")) {
      if (init?.body && typeof init.body === "string") log.prompts.push(JSON.parse(init.body).prompt);
      return new Response(JSON.stringify({ data: [{ b64_json: btoa(`PNGBYTES${drawn++}`) }] }), { status: 200 });
    }
    return new Response(new Uint8Array([1, 2, 3]), { status: 200 });
  });
  return log;
}

describe("describe_exercise job", () => {
  it("has the schema {known, movement <= 400, muscles <= 8, equipment <= 60}", () => {
    expect(DescribeExerciseSchema.safeParse({ known: true, movement: "x", muscles: ["a"], equipment: "machine" }).success).toBe(true);
    expect(DescribeExerciseSchema.safeParse({ known: false }).data).toEqual({ known: false, movement: "", muscles: [], equipment: "" });
    expect(DescribeExerciseSchema.safeParse({ known: true, movement: "x".repeat(401), muscles: [], equipment: "" }).success).toBe(false);
    expect(DescribeExerciseSchema.safeParse({ known: true, movement: "x", muscles: Array(9).fill("m"), equipment: "" }).success).toBe(false);
    expect(DescribeExerciseSchema.safeParse({ known: true, movement: "x", muscles: [], equipment: "e".repeat(61) }).success).toBe(false);
    expect(DescribeExerciseSchema.safeParse({ movement: "x" }).success).toBe(false);
  });

  it("rejects known with an empty movement, and its plain fallback writes nothing", () => {
    const input = { myName: "X", library: null, places: [], sets: [], planNotes: [] };
    expect(describeExerciseJob.check!({ known: true, movement: "", muscles: [], equipment: "" }, input)).toMatch(/empty/);
    expect(describeExerciseJob.check!({ known: false, movement: "", muscles: [], equipment: "" }, input)).toBeNull();
    expect(describeExerciseJob.fallback(input).known).toBe(false);
  });
});

describe("jobs/describeExercises:run", () => {
  const run = (userExerciseId: string) => t.action(internal.jobs.describeExercises.run, { userId: "owner", userExerciseId });

  it("sends raw data only: name, library exercise, sets of the last 90 days, place text, plan notes", async () => {
    const log = stub(() => ({ known: false }));
    await t.run((c) => c.db.insert("places", { userId: "owner", placeId: "p1", name: "Home", text: "A cable stack and a bench.", createdAt: NOW, updatedAt: NOW }));
    await t.mutation(api.commands.sessions.save, { token: TOKEN, session: { ...pushSession("s1", NOW - 3 * DAY), placeId: "p1", exercises: [{ name: "Glute Drive", sets: [{ reps: 10, kg: 60, max: false }], planNote: "Heavy glute drive." }] } });
    await t.mutation(api.commands.sessions.save, { token: TOKEN, session: { ...pushSession("s0", NOW - 100 * DAY), exercises: [{ name: "Glute Drive", sets: [{ reps: 5, kg: 99, max: false }] }] } });
    const a = await ensure("Glute Drive");
    await run(a.userExerciseId);
    expect(log.described).toHaveLength(1);
    expect(log.described[0]).toMatchObject({ myName: "Glute Drive", library: null, places: ["A cable stack and a bench."], sets: [{ date: "2026-12-06", reps: 10, kg: 60 }], planNotes: ["Heavy glute drive."] });
  });

  it("known:false writes nothing, marks the row as tried and asks for no picture", async () => {
    stub(() => ({ known: false }));
    const a = await ensure("Mystery");
    await run(a.userExerciseId);
    expect(await exercises()).toEqual([]);
    expect(await arts()).toEqual([]);
    expect(await rows()).toMatchObject([{ understanding: "ai", describeTriedAt: expect.any(Number) }]);
    expect((await rows())[0]!.exerciseId).toBeUndefined();
  });

  it("the plain fallback (invalid answer) writes nothing and leaves the row untried", async () => {
    stub(() => "not json");
    const a = await ensure("Mystery");
    await run(a.userExerciseId);
    expect(await exercises()).toEqual([]);
    expect((await rows())[0]!.describeTriedAt).toBeUndefined();
  });

  it("writes a guess as understanding 'ai' on a new private exercise, counts the call, and draws the picture from the description", async () => {
    const log = stub(() => ({ known: true, movement: "Sit on the glute drive machine, push the pad up with the hips.", muscles: ["glutes"], equipment: "glute drive machine" }));
    const a = await ensure("Glute Drive");
    await run(a.userExerciseId);
    await settle(t);
    const [row] = await rows();
    const [ex] = await exercises();
    expect(row).toMatchObject({ understanding: "ai", exerciseId: ex!.exerciseId });
    expect(ex).toMatchObject({ origin: "made", ownerUserId: "owner", movement: "Sit on the glute drive machine, push the pad up with the hips.", muscles: ["glutes"], equipment: "glute drive machine", rev: 1 });
    expect(await t.query(api.queries.userExercises.get, { token: TOKEN, name: "Glute Drive" })).toMatchObject({ understanding: "ai", exercise: { movement: ex!.movement }, art: { status: "ready" } });
    expect(log.prompts).toHaveLength(1);
    expect(log.prompts[0]).toContain("push the pad up with the hips");
    expect(log.prompts[0]).toContain("The equipment: glute drive machine.");
    const calls = await t.run((c) => c.db.query("aiCalls").collect());
    expect(calls.filter((c) => c.job === "describe_exercise")).toMatchObject([{ ref: a.userExerciseId, path: "ai" }]);
    const usage = await t.run((c) => c.db.query("aiUsage").collect());
    expect(usage.filter((u) => u.job === "describe_exercise")).toHaveLength(1);
  });

  it("never writes a catalogue row: a catalogue-linked exercise gets a new private one that keeps the sourceId", async () => {
    stub(() => ({ known: true, movement: "Curl the bar up.", muscles: ["biceps"], equipment: "barbell" }));
    const a = await ensure("Barbell Curl");
    await t.run(async (c) => {
      const now = Date.now();
      await c.db.insert("exercises", { exerciseId: "cat:Barbell_Curl", name: "Barbell Curl", movement: "", muscles: ["biceps"], equipment: "barbell", sourceId: "Barbell_Curl", origin: "catalogue", rev: 1, createdAt: now, updatedAt: now });
      const [r] = await c.db.query("userExercises").collect();
      await c.db.patch(r!._id, { exerciseId: "cat:Barbell_Curl" });
    });
    await run(a.userExerciseId);
    const all = await exercises();
    expect(all.find((e) => e.exerciseId === "cat:Barbell_Curl")).toMatchObject({ movement: "", rev: 1 });
    const mine = all.find((e) => e.origin === "made")!;
    expect(mine).toMatchObject({ ownerUserId: "owner", movement: "Curl the bar up.", sourceId: "Barbell_Curl" });
    expect((await rows())[0]).toMatchObject({ exerciseId: mine.exerciseId, understanding: "ai" });
  });

  it("never overwrites a row the person decided or an exercise that has a movement text", async () => {
    stub(() => ({ known: true, movement: "The guess.", muscles: [], equipment: "" }));
    const a = await ensure("Flat Abs");
    const own = await t.mutation(ux.correct, { token: TOKEN, userExerciseId: a.userExerciseId, make: { movement: "My own words." } });
    await settle(t);
    expect(await t.mutation(internal.jobs.describeExercises.apply, { userId: "owner", userExerciseId: a.userExerciseId, guess: { movement: "The guess.", muscles: [] } })).toBe(false);
    await run(a.userExerciseId);
    expect(await exercises()).toMatchObject([{ exerciseId: own.exerciseId, movement: "My own words.", rev: 1 }]);
    expect(await rows()).toMatchObject([{ understanding: "person" }]);
    // an AI row whose exercise has a movement text
    const b = await ensure("Plank");
    await t.mutation(internal.jobs.userExercises.applyMatch, { userId: "owner", key: "plank", sourceId: null, movement: "Hold the body straight on the forearms." });
    expect(await t.mutation(internal.jobs.describeExercises.apply, { userId: "owner", userExerciseId: b.userExerciseId, guess: { movement: "The guess.", muscles: [] } })).toBe(false);
    expect((await exercises()).find((e) => e.name === "Plank")!.movement).toBe("Hold the body straight on the forearms.");
  });

  it("asks for no new picture when one exists: the exercise is filled in place, rev stays, the picture stays", async () => {
    const log = stub(() => ({ known: true, movement: "Lie down, press the plate up.", muscles: ["chest"], equipment: "plate" }));
    const a = await ensure("Plate Press");
    // an old private exercise with no movement and its ready picture at rev 1 (what the 2026-12-02 backfill made)
    const old = await t.run(async (c) => {
      const now = Date.now();
      const storageId = await c.storage.store(new Blob(["old"], { type: "image/png" }));
      await c.db.insert("exercises", { exerciseId: "my:old", name: "Plate Press", movement: "", muscles: ["chest"], origin: "made", ownerUserId: "owner", rev: 1, createdAt: now, updatedAt: now });
      await c.db.insert("exerciseArt", { key: "plate press", name: "Plate Press", status: "ready", storageId, exerciseId: "my:old", rev: 1, createdAt: now, updatedAt: now });
      const [r] = await c.db.query("userExercises").collect();
      await c.db.patch(r!._id, { exerciseId: "my:old" });
      return storageId;
    });
    const before = await t.query(api.queries.userExercises.get, { token: TOKEN, name: "Plate Press" });
    await run(a.userExerciseId);
    await settle(t);
    expect(await exercises()).toMatchObject([{ exerciseId: "my:old", movement: "Lie down, press the plate up.", rev: 1 }]);
    expect(await arts()).toHaveLength(1);
    expect(log.prompts).toHaveLength(0);
    expect(await t.query(api.queries.userExercises.get, { token: TOKEN, name: "Plate Press" })).toMatchObject({ understanding: "ai", art: { status: "ready", url: (before as { art: { url: string } }).art.url } });
    expect(old).toBeDefined();
  });

  it("a name-keyed picture that exists stays: the new private exercise has it attached and no second picture is drawn", async () => {
    const log = stub(() => ({ known: true, movement: "Stand and march.", muscles: [], equipment: "" }));
    const a = await ensure("March");
    await t.run(async (c) => {
      const now = Date.now();
      const storageId = await c.storage.store(new Blob(["old"], { type: "image/png" }));
      await c.db.insert("exerciseArt", { key: "march", name: "March", status: "ready", storageId, createdAt: now, updatedAt: now });
    });
    await run(a.userExerciseId);
    await settle(t);
    expect(log.prompts).toHaveLength(0);
    expect(await arts()).toMatchObject([{ key: "march", status: "ready", exerciseId: expect.stringMatching(/^my:/), rev: 1 }]);
  });
});

describe("the picture waits for the description", () => {
  it("a request for a new name describes first, then draws from the description", async () => {
    const log = stub(() => ({ known: true, movement: "Stand and march on the spot.", muscles: [], equipment: "" }));
    await request(["March"]);
    expect(await arts()).toEqual([]);
    await settle(t);
    expect(log.chat).toEqual(["describe_exercise"]);
    expect(log.prompts).toHaveLength(1);
    expect(log.prompts[0]).toContain("Stand and march on the spot.");
    expect(await arts()).toMatchObject([{ status: "ready", exerciseId: expect.stringMatching(/^my:/), rev: 1 }]);
    // asked again: nothing new
    await request(["March"]);
    await settle(t);
    expect(log.chat).toEqual(["describe_exercise"]);
    expect(await arts()).toHaveLength(1);
  });

  it("known:false: no picture, and a second request does not ask the coach again", async () => {
    const log = stub(() => ({ known: false }));
    await request(["Mystery"]);
    await settle(t);
    await request(["Mystery"]);
    await settle(t);
    expect(log.chat).toEqual(["describe_exercise"]);
    expect(await arts()).toEqual([]);
    expect(await t.query(api.queries.exerciseArt.get, { token: TOKEN, names: ["Mystery"] })).toEqual([{ name: "Mystery", status: "none", url: null }]);
  });

  it("the person's own words (the chat) request the picture as before", async () => {
    stub(() => ({ known: false }));
    const a = await ensure("Mystery");
    await t.mutation(ux.correct, { token: TOKEN, userExerciseId: a.userExerciseId, make: { movement: "Step up on a box." } });
    await settle(t);
    expect(await arts()).toMatchObject([{ status: "ready", rev: 1 }]);
  });
});

describe("jobs/describeExercises:backfill", () => {
  const backfill = () => t.mutation(internal.jobs.describeExercises.backfill, { userId: "owner" });

  async function fixture(n: number) {
    for (let i = 0; i < n; i++) await ensure(`Exercise number ${i}`);
    // two rows that need nothing: one the person decided, one with a movement text
    const [a, b] = [await ensure("Decided"), await ensure("Described")];
    await t.mutation(ux.correct, { token: TOKEN, userExerciseId: a.userExerciseId, make: { movement: "My words." } });
    await settle(t);
    await t.mutation(internal.jobs.userExercises.applyMatch, { userId: "owner", key: "described", sourceId: null, movement: "Has a text." });
    return { a, b };
  }

  it("walks the rows in batches of 5 and describes only the rows that need it", async () => {
    const log = stub((i) => ({ known: true, movement: `Move ${i.myName}.`, muscles: [], equipment: "" }));
    await fixture(12);
    const first = await backfill();
    expect(first.done).toBe(false);
    expect(first.scheduled).toBeLessThanOrEqual(5);
    await settle(t);
    expect(log.chat.filter((j) => j === "describe_exercise")).toHaveLength(12);
    const ex = await exercises();
    expect(ex.filter((e) => e.name.startsWith("Exercise number"))).toHaveLength(12);
    expect(ex.find((e) => e.name === "Decided")!.movement).toBe("My words.");
    expect(ex.find((e) => e.name === "Described")!.movement).toBe("Has a text.");
    expect((await rows()).filter((r) => r.myName.startsWith("Exercise number")).every((r) => r.understanding === "ai")).toBe(true);
    // pictures follow the descriptions
    expect((await arts()).filter((r) => r.name.startsWith("Exercise number")).length).toBeGreaterThan(0);
  });

  it("is idempotent: a second run does nothing, also for rows the coach could not tell", async () => {
    const log = stub((i) => (i.myName.endsWith("0") ? { known: false } : { known: true, movement: "Move.", muscles: [], equipment: "" }));
    await fixture(6);
    await backfill();
    await settle(t);
    const calls = log.chat.length;
    const art = (await arts()).length;
    const again = await backfill();
    await settle(t);
    expect(again.scheduled).toBe(0);
    expect(log.chat.length).toBe(calls);
    expect((await arts()).length).toBe(art);
  });

  it("leaves an exercise that has a picture with its picture (no redraw)", async () => {
    const log = stub(() => ({ known: true, movement: "Move.", muscles: [], equipment: "" }));
    await ensure("Old Picture");
    await t.run(async (c) => {
      const now = Date.now();
      const storageId = await c.storage.store(new Blob(["old"], { type: "image/png" }));
      await c.db.insert("exerciseArt", { key: "old picture", name: "Old Picture", status: "ready", storageId, createdAt: now, updatedAt: now });
    });
    await backfill();
    await settle(t);
    expect(log.prompts).toHaveLength(0);
    expect(await arts()).toHaveLength(1);
    expect((await exercises())[0]).toMatchObject({ name: "Old Picture", movement: "Move." });
  });
});
