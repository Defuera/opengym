import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { api, internal } from "../functions/_generated/api";
import { TOKEN, pushSession, setup, settle, stubOpenAi, type T } from "./helpers";

const NOW = Date.UTC(2026, 11, 2, 12);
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
const sessions = () => t.run((c) => c.db.query("sessions").collect());
const item = (name: string) => t.query(api.queries.userExercises.get, { token: TOKEN, name });

/** The chat (match_exercise) answers `match(input)`; photos and images are stubbed. Returns the calls. */
function stub(match: (input: { exercise: string; candidates: { id: string }[] }) => { id: string | null; movement?: string }) {
  vi.stubEnv("AI_PROVIDER", "openai");
  vi.stubEnv("OPENAI_API_KEY", "test-key");
  vi.stubEnv("OPENAI_MODEL", "test-model");
  const calls: { url: string; input?: { exercise: string } }[] = [];
  let drawn = 0;
  vi.stubGlobal("fetch", async (url: string, init?: RequestInit) => {
    const u = String(url);
    if (u.includes("raw.githubusercontent.com")) return new Response(new Uint8Array([1, 2, 3]), { status: 200 });
    if (u.endsWith("/v1/chat/completions")) {
      const body = JSON.parse(init!.body as string);
      const user: string = body.messages[body.messages.length - 1].content;
      const input = JSON.parse(user.slice(user.indexOf("INPUT_JSON:\n") + 12));
      calls.push({ url: u, input });
      return new Response(JSON.stringify({ choices: [{ message: { content: JSON.stringify(match(input)) } }] }), { status: 200 });
    }
    calls.push({ url: u });
    return new Response(JSON.stringify({ data: [{ b64_json: btoa(`PNGBYTES${drawn++}`) }] }), { status: 200 });
  });
  return calls;
}

describe("match_exercise stores what it understood", () => {
  it("links a catalogue hit as the AI's understanding and attaches the picture to the library exercise", async () => {
    stub((i) => ({ id: i.candidates[0]!.id, movement: "Stand, curl the bar up." }));
    const a = await ensure("Barbell Curl");
    await t.mutation(api.commands.exerciseArt.request, { token: TOKEN, names: ["Barbell Curl"] });
    await settle(t);
    expect(await rows()).toMatchObject([{ userExerciseId: a.userExerciseId, exerciseId: "cat:Barbell_Curl", understanding: "ai" }]);
    expect(await exercises()).toMatchObject([{ exerciseId: "cat:Barbell_Curl", movement: "" }]);
    expect((await exercises())[0]).not.toHaveProperty("ownerUserId");
    expect(await arts()).toMatchObject([{ key: "barbell curl", status: "ready", exerciseId: "cat:Barbell_Curl", rev: 1 }]);
    expect(await item("Barbell Curl")).toMatchObject({ understanding: "ai", exercise: { exerciseId: "cat:Barbell_Curl", private: false }, art: { status: "ready", url: expect.any(String) } });
  });

  it("makes a private exercise from the movement sentence when there is no hit", async () => {
    stub(() => ({ id: null, movement: "Lie flat on the floor and curl the shoulders up." }));
    await ensure("Flat Abs");
    await t.mutation(api.commands.exerciseArt.request, { token: TOKEN, names: ["Flat Abs"] });
    await settle(t);
    expect(await exercises()).toMatchObject([{ origin: "made", ownerUserId: "owner", name: "Flat Abs", movement: "Lie flat on the floor and curl the shoulders up.", rev: 1 }]);
    expect(await item("Flat Abs")).toMatchObject({ understanding: "ai", exercise: { private: true, movement: "Lie flat on the floor and curl the shoulders up." } });
    expect(await arts()).toMatchObject([{ key: "flat abs", exerciseId: expect.stringMatching(/^my:/), rev: 1 }]);
  });

  it("never overrides what the person decided", async () => {
    const a = await ensure("Flat Abs");
    const own = await t.mutation(ux.correct, { token: TOKEN, userExerciseId: a.userExerciseId, make: { movement: "My own words." } });
    await settle(t);
    stub((i) => ({ id: i.candidates[0]?.id ?? null, movement: "The AI's guess." }));
    await t.mutation(internal.jobs.userExercises.applyMatch, { userId: "owner", key: "flat abs", sourceId: "Hanging_Leg_Raise", movement: "x" });
    await t.mutation(internal.jobs.userExercises.applyMatch, { userId: "owner", key: "flat abs", sourceId: null, movement: "The AI's guess." });
    expect(await rows()).toMatchObject([{ exerciseId: own.exerciseId, understanding: "person" }]);
    expect(await exercises()).toMatchObject([{ exerciseId: own.exerciseId, movement: "My own words.", rev: 1 }]);
    // and the whole job path
    await t.mutation(api.commands.exerciseArt.request, { token: TOKEN, names: ["Flat Abs"] });
    await settle(t);
    expect(await rows()).toMatchObject([{ exerciseId: own.exerciseId, understanding: "person" }]);
  });

  it("an AI-made private exercise is updated in place by a later match, with rev + 1", async () => {
    await ensure("Flat Abs");
    const first = await t.mutation(internal.jobs.userExercises.applyMatch, { userId: "owner", key: "flat abs", sourceId: null, movement: "One." });
    const second = await t.mutation(internal.jobs.userExercises.applyMatch, { userId: "owner", key: "flat abs", sourceId: null, movement: "Two." });
    expect(second).toEqual({ exerciseId: first!.exerciseId, rev: 2 });
    expect(await exercises()).toHaveLength(1);
    expect(await t.mutation(internal.jobs.userExercises.applyMatch, { userId: "owner", key: "no such", sourceId: null, movement: "x" })).toBeNull();
  });

  it("a second person with the same name gets the shared understanding from the art row, not a private one", async () => {
    stub((i) => ({ id: i.candidates[0]!.id }));
    await ensure("Barbell Curl");
    await t.mutation(api.commands.exerciseArt.request, { token: TOKEN, names: ["Barbell Curl"] });
    await settle(t);
    await t.run(async (c) => {
      await c.db.delete((await c.db.query("userExercises").collect())[0]!._id);
    });
    const again = await ensure("barbell curl");
    expect(again.created).toBe(true);
    expect(await rows()).toMatchObject([{ exerciseId: "cat:Barbell_Curl", understanding: "ai" }]);
  });
});

describe("art by exerciseId and rev", () => {
  it("draws a private exercise from its own movement without a match call, and shows the old picture until the new rev is ready", async () => {
    const calls = stub(() => ({ id: null }));
    const a = await ensure("Flat Abs");
    await t.mutation(ux.correct, { token: TOKEN, userExerciseId: a.userExerciseId, make: { movement: "Curl up." } });
    await settle(t);
    expect(calls.filter((c) => c.url.endsWith("/v1/chat/completions"))).toHaveLength(0);
    expect(await item("Flat Abs")).toMatchObject({ art: { status: "ready", url: expect.any(String) }, exercise: { rev: 1 } });
    const firstUrl = (await item("Flat Abs"))!.art.url;
    await t.mutation(ux.correct, { token: TOKEN, userExerciseId: a.userExerciseId, make: { movement: "Curl up and hold." } });
    const during = await item("Flat Abs");
    expect(during).toMatchObject({ exercise: { rev: 2 }, art: { status: "pending", url: firstUrl } });
    await settle(t);
    const after = await item("Flat Abs");
    expect(after).toMatchObject({ exercise: { rev: 2 }, art: { status: "ready" } });
    expect(after!.art.url).not.toBe(firstUrl);
    expect((await arts()).map((r) => r.rev).sort()).toEqual([1, 2]);
  });

  it("keeps reading the name-keyed row as a fallback when the exercise has no picture of its own", async () => {
    stub(() => ({ id: null }));
    await ensure("Plank");
    await t.mutation(api.commands.exerciseArt.request, { token: TOKEN, names: ["Plank"] });
    await settle(t);
    // the old app path is untouched
    expect(await t.query(api.queries.exerciseArt.get, { token: TOKEN, names: ["Plank"] })).toMatchObject([{ name: "Plank", status: "ready", url: expect.any(String) }]);
    // a row with no exercise at all still shows the name-keyed picture
    await t.run(async (c) => { for (const r of await c.db.query("exerciseArt").collect()) await c.db.patch(r._id, { exerciseId: undefined, rev: undefined }); });
    expect(await item("Plank")).toMatchObject({ art: { status: "ready", url: expect.any(String) } });
  });

  it("asks for the art of a name by name exactly as before: one row, no exercise on a failed provider", async () => {
    await t.mutation(api.commands.exerciseArt.request, { token: TOKEN, names: ["Leg press"] });
    await settle(t);
    expect(await arts()).toMatchObject([{ key: "leg press", name: "Leg press", status: "failed" }]);
    expect(await rows()).toMatchObject([{ myName: "Leg press" }]);
  });
});

describe("backfill", () => {
  const run = async () => { const r = await t.mutation(internal.jobs.userExercises.backfill, { userId: "owner" }); await settle(t); return r; };

  async function fixture() {
    await t.mutation(api.commands.sessions.save, { token: TOKEN, session: { ...pushSession("s1", NOW - 3 * DAY), exercises: [
      { name: "Barbell Curl", sets: [{ reps: 8, kg: 20, max: false }] },
      { name: "Flat Abs", sets: [{ reps: 20, kg: 0, max: false }] },
      { name: "Hanging Thing", sets: [{ reps: 5, kg: 0, max: false }] },
    ] } });
    await t.mutation(api.commands.sessions.save, { token: TOKEN, session: { ...pushSession("s2", NOW - DAY), exercises: [
      { name: "barbell  curl", sets: [{ reps: 8, kg: 22, max: false }] },
      { name: "No Art Name", sets: [{ reps: 8, kg: 22, max: false }] },
    ] } });
    await t.run(async (c) => {
      const now = Date.now();
      const art = (key: string, name: string, extra: object) => c.db.insert("exerciseArt", { key, name, status: "ready", createdAt: now, updatedAt: now, ...extra });
      await art("barbell curl", "Barbell Curl", { sourceId: "Barbell_Curl" });
      await art("flat abs", "Flat Abs", {});
    });
  }

  it("makes the exercises of the names, links by the art row, attaches the old picture, and changes no session", async () => {
    await fixture();
    const before = await sessions();
    const r = await run();
    expect(r).toMatchObject({ names: 4, made: 4, linked: 2, done: true });
    const byName = Object.fromEntries((await rows()).map((x) => [x.myName, x]));
    expect(Object.keys(byName).sort()).toEqual(["Barbell Curl", "Flat Abs", "Hanging Thing", "No Art Name"]);
    expect(byName["Barbell Curl"]).toMatchObject({ exerciseId: "cat:Barbell_Curl", understanding: "ai" });
    expect(byName["Flat Abs"]!.exerciseId).toMatch(/^my:/);
    expect(byName["Hanging Thing"]!.exerciseId).toBeUndefined();
    expect(byName["No Art Name"]!.exerciseId).toBeUndefined();
    const made = (await exercises()).find((e) => e.exerciseId === byName["Flat Abs"]!.exerciseId)!;
    expect(made).toMatchObject({ origin: "made", ownerUserId: "owner", movement: "", name: "Flat Abs" });
    expect((await arts()).map((a) => [a.key, a.exerciseId, a.rev])).toEqual([["barbell curl", "cat:Barbell_Curl", 1], ["flat abs", made.exerciseId, 1]]);
    expect(await sessions()).toEqual(before);
    expect(await item("flat abs")).toMatchObject({ timesLogged: 1, art: { status: "ready" } });
    expect(await item("Barbell Curl")).toMatchObject({ timesLogged: 2, lastDone: "2026-12-01", art: { status: "ready" } });
  });

  it("is idempotent: a second run changes nothing", async () => {
    await fixture();
    await run();
    const snap = async () => JSON.stringify([await rows(), await exercises(), await arts()]);
    const first = await snap();
    const again = await run();
    expect(again).toMatchObject({ made: 0, linked: 0, done: true });
    expect(await snap()).toBe(first);
  });

  it("does not touch what the person decided or a linked row, and pages through the sessions", async () => {
    await fixture();
    const a = await ensure("Flat Abs");
    const own = await t.mutation(ux.correct, { token: TOKEN, userExerciseId: a.userExerciseId, make: { movement: "My own." } });
    await t.mutation(internal.jobs.userExercises.backfill, { userId: "owner", batch: 1 });
    await settle(t);
    expect((await rows()).find((r) => r.myName === "Flat Abs")).toMatchObject({ exerciseId: own.exerciseId, understanding: "person" });
    expect((await rows()).map((r) => r.myName).sort()).toEqual(["Barbell Curl", "Flat Abs", "Hanging Thing", "No Art Name"]);
  });

  it("skips deleted sessions and other users' sessions", async () => {
    await t.mutation(api.commands.sessions.save, { token: TOKEN, session: pushSession("s1", NOW - DAY) });
    await t.mutation(api.commands.sessions.remove, { token: TOKEN, sessionId: "s1" });
    const r = await t.mutation(internal.jobs.userExercises.backfill, { userId: "owner" });
    expect(r.names).toBe(0);
    expect(await t.mutation(internal.jobs.userExercises.backfill, { userId: "someone-else" })).toMatchObject({ names: 0, done: true });
    expect(await rows()).toEqual([]);
  });
});

describe("define_exercise", () => {
  const define = (userExerciseId: string, words: string, fileIds?: string[]) => t.action(api.commands.defineExercise.define, { token: TOKEN, userExerciseId, words, ...(fileIds ? { fileIds } : {}) });

  it("with the mock provider returns candidates from the shortlist and a new exercise, and saves nothing", async () => {
    vi.stubEnv("AI_PROVIDER", "mock");
    const a = await ensure("Flat Abs");
    const before = JSON.stringify([await rows(), await exercises(), await arts()]);
    const out = await define(a.userExerciseId, "hanging from a bar, I raise my legs");
    expect(out.path).toBe("ai");
    expect(out.candidates.length).toBeGreaterThan(0);
    expect(out.candidates.length).toBeLessThanOrEqual(3);
    expect(out.candidates[0]).toMatchObject({ exerciseId: expect.stringMatching(/^cat:/), name: expect.any(String), why: expect.any(String), private: false });
    expect(out.make).toMatchObject({ name: "Flat Abs", movement: "hanging from a bar, I raise my legs" });
    expect(JSON.stringify([await rows(), await exercises(), await arts()])).toBe(before);
  });

  it("falls back with no AI: no candidates, the person's words as the movement", async () => {
    const a = await ensure("Flat Abs");
    expect(await define(a.userExerciseId, "  lying down, curl up  ")).toEqual({ candidates: [], make: { name: "Flat Abs", movement: "lying down, curl up", muscles: [] }, path: "fallback" });
  });

  it("falls back when the provider answers badly or names a candidate outside the shortlist", async () => {
    stubOpenAi(() => JSON.stringify({ candidates: [{ exerciseId: "cat:Not_In_List", why: "x" }], make: { name: "Flat Abs", movement: "Curl.", muscles: [] } }));
    const a = await ensure("Flat Abs");
    expect(await define(a.userExerciseId, "lying down, curl up")).toMatchObject({ candidates: [], path: "fallback", make: { movement: "lying down, curl up" } });
  });

  it("sends only the words, the name, what is understood and a shortlist: no record, limit, note or session", async () => {
    await t.mutation(api.commands.limits.save, { token: TOKEN, limit: { limitId: "l1", part: "left_knee", title: "Knee TITLE-SECRET", status: "active", rules: [{ kind: "avoid", text: "RULE-SECRET", exercises: ["Squat"] }] } });
    await t.mutation(api.commands.limits.addRecord, { token: TOKEN, record: { recordId: "r1", limitId: "l1", title: "Scan", text: "RECORD-SECRET" } });
    await t.mutation(api.commands.sessions.save, { token: TOKEN, session: { ...pushSession("s1", NOW - DAY), note: "SESSION-NOTE-SECRET" } });
    const calls = stubOpenAi((job) => JSON.stringify(job === "define_exercise" ? { candidates: [], make: { name: "Flat Abs", movement: "Curl.", muscles: [] } } : {}));
    const a = await ensure("Flat Abs");
    await t.mutation(ux.setNote, { token: TOKEN, userExerciseId: a.userExerciseId, note: "NOTE-SECRET" });
    const out = await define(a.userExerciseId, "lying on the floor");
    expect(out.path).toBe("ai");
    const sent = calls.filter((c) => c.job === "define_exercise");
    expect(sent).toHaveLength(1);
    expect(Object.keys(sent[0]!.input).sort()).toEqual(["myName", "shortlist", "understoodNow", "words"]);
    expect(JSON.stringify(sent)).not.toMatch(/SECRET/);
  });

  it("includes the person's own private exercises in the shortlist, only theirs", async () => {
    const a = await ensure("Flat Abs");
    const m = await t.mutation(ux.correct, { token: TOKEN, userExerciseId: a.userExerciseId, make: { name: "Zebra floor curl", movement: "Curl." } });
    await settle(t);
    const b = await ensure("Zebra thing");
    const got = await t.query(internal.jobs.userExercises.defineInput, { userId: "owner", userExerciseId: b.userExerciseId, words: "zebra" });
    expect(got!.input.candidates.map((c) => c.exerciseId)).toContain(m.exerciseId);
    expect(got!.library[m.exerciseId]).toMatchObject({ private: true, name: "Zebra floor curl" });
  });

  it("validates the words and the row", async () => {
    const a = await ensure("Flat Abs");
    await expect(define(a.userExerciseId, "   ")).rejects.toThrow(/1 to 2000/);
    await expect(define(a.userExerciseId, "x".repeat(2001))).rejects.toThrow(/1 to 2000/);
    await expect(define("ux:none", "words")).rejects.toThrow(/not found/);
    await expect(t.action(api.commands.defineExercise.define, { token: "bad", userExerciseId: a.userExerciseId, words: "x" })).rejects.toThrow(/unauthorized/);
  });
});
