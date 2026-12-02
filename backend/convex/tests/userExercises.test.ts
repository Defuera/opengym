import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { api, internal } from "../functions/_generated/api";
import { userExerciseIdFor } from "../functions/model/userExercises";
import { pushSession, setup, settle, type T, TOKEN } from "./helpers";
import { TOKEN_B, USER_B, setupTwo } from "./multiUser";

const NOW = Date.UTC(2026, 11, 2, 12);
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

const ensure = (name: string, token = TOKEN) => t.mutation(api.commands.userExercises.ensure, { token, name });
const row = (id: string) => t.run((c) => c.db.query("userExercises").collect().then((r) => r.find((x) => x.userExerciseId === id)!));
const allRows = () => t.run((c) => c.db.query("userExercises").collect());
const exercises = () => t.run((c) => c.db.query("exercises").collect());
const list = (token = TOKEN) => t.query(api.queries.userExercises.list, { token });

describe("ensure", () => {
  it("is idempotent and makes a deterministic id from the name key", async () => {
    const a = await ensure("Flat Abs");
    const b = await ensure("  flat   ABS ");
    expect(a).toMatchObject({ created: true, myName: "Flat Abs", userExerciseId: userExerciseIdFor("flat abs") });
    expect(b).toEqual({ userExerciseId: a.userExerciseId, myName: "Flat Abs", created: false });
    expect(await allRows()).toHaveLength(1);
    expect(await row(a.userExerciseId)).toMatchObject({ nameKeys: ["flat abs"], understanding: "ai", userId: "owner" });
  });

  it("makes the same id on two devices, and validates the name", async () => {
    expect((await ensure("Leg press")).userExerciseId).toBe(userExerciseIdFor("leg press"));
    await expect(ensure("  ")).rejects.toThrow(/1 to 80/);
    await expect(ensure("x".repeat(81))).rejects.toThrow(/1 to 80/);
    await expect(t.mutation(api.commands.userExercises.ensure, { token: "bad", name: "a" })).rejects.toThrow(/unauthorized/);
  });

  it("brings an archived row back when the name is typed again", async () => {
    const a = await ensure("Plank");
    await t.mutation(api.commands.userExercises.archive, { token: TOKEN, userExerciseId: a.userExerciseId });
    expect(await list()).toEqual([]);
    expect((await ensure("plank")).created).toBe(false);
    expect((await row(a.userExerciseId)).archivedAt).toBeUndefined();
    expect(await list()).toHaveLength(1);
  });
});

describe("rename and setNote", () => {
  it("renames the person's name, adds the new key and keeps the old one, so history still resolves", async () => {
    const a = await ensure("Flat Abs");
    await t.mutation(api.commands.userExercises.rename, { token: TOKEN, userExerciseId: a.userExerciseId, myName: "Core curl" });
    expect(await row(a.userExerciseId)).toMatchObject({ myName: "Core curl", nameKeys: ["flat abs", "core curl"] });
    expect((await ensure("Flat Abs")).userExerciseId).toBe(a.userExerciseId);
    expect((await t.query(api.queries.userExercises.get, { token: TOKEN, name: "flat abs" }))?.myName).toBe("Core curl");
    expect(await allRows()).toHaveLength(1);
  });

  it("keeps one key in one live row: a name another exercise holds is refused", async () => {
    const a = await ensure("Flat Abs");
    await ensure("Plank");
    await expect(t.mutation(api.commands.userExercises.rename, { token: TOKEN, userExerciseId: a.userExerciseId, myName: " plank " })).rejects.toThrow(/already has this name/);
    expect(await row(a.userExerciseId)).toMatchObject({ myName: "Flat Abs", nameKeys: ["flat abs"] });
  });

  it("sets and clears the note and limits it to 600 characters", async () => {
    const a = await ensure("Flat Abs");
    await t.mutation(api.commands.userExercises.setNote, { token: TOKEN, userExerciseId: a.userExerciseId, note: "  on the floor, feet up  " });
    expect((await row(a.userExerciseId)).myNote).toBe("on the floor, feet up");
    await expect(t.mutation(api.commands.userExercises.setNote, { token: TOKEN, userExerciseId: a.userExerciseId, note: "x".repeat(601) })).rejects.toThrow(/600/);
    await t.mutation(api.commands.userExercises.setNote, { token: TOKEN, userExerciseId: a.userExerciseId, note: " " });
    expect((await row(a.userExerciseId)).myNote).toBeUndefined();
  });
});

describe("confirm and correct", () => {
  it("confirm needs an understanding and then makes it the person's", async () => {
    const a = await ensure("Crunch");
    await expect(t.mutation(api.commands.userExercises.confirm, { token: TOKEN, userExerciseId: a.userExerciseId })).rejects.toThrow(/nothing is understood/);
    await t.mutation(internal.jobs.userExercises.applyMatch, { userId: "owner", key: "crunch", sourceId: "Hanging_Leg_Raise" });
    expect(await row(a.userExerciseId)).toMatchObject({ exerciseId: "cat:Hanging_Leg_Raise", understanding: "ai" });
    await t.mutation(api.commands.userExercises.confirm, { token: TOKEN, userExerciseId: a.userExerciseId });
    expect((await row(a.userExerciseId)).understanding).toBe("person");
  });

  it("re-points to a catalogue exercise: made lazily as a shared row, understanding becomes person, same row for all history", async () => {
    const a = await ensure("Flat Abs");
    const r = await t.mutation(api.commands.userExercises.correct, { token: TOKEN, userExerciseId: a.userExerciseId, pick: { exerciseId: "cat:Hanging_Leg_Raise" } });
    expect(r).toEqual({ exerciseId: "cat:Hanging_Leg_Raise", rev: 1 });
    expect(await row(a.userExerciseId)).toMatchObject({ exerciseId: "cat:Hanging_Leg_Raise", understanding: "person" });
    expect(await exercises()).toMatchObject([{ exerciseId: "cat:Hanging_Leg_Raise", origin: "catalogue", sourceId: "Hanging_Leg_Raise", rev: 1 }]);
    expect((await exercises())[0]!.ownerUserId).toBeUndefined();
    // a second correction to the same pick does not make a second shared row
    await t.mutation(api.commands.userExercises.correct, { token: TOKEN, userExerciseId: a.userExerciseId, pick: { exerciseId: "cat:Hanging_Leg_Raise" } });
    expect(await exercises()).toHaveLength(1);
    await settle(t);
  });

  it("make writes a PRIVATE exercise, never edits a shared one, and edits its own private one in place with rev + 1", async () => {
    const a = await ensure("Flat Abs");
    await t.mutation(api.commands.userExercises.correct, { token: TOKEN, userExerciseId: a.userExerciseId, pick: { exerciseId: "cat:Hanging_Leg_Raise" } });
    const shared = (await exercises())[0]!;
    const m = await t.mutation(api.commands.userExercises.correct, { token: TOKEN, userExerciseId: a.userExerciseId, make: { movement: "Lie flat, curl the shoulders up.", muscles: ["abdominals"] } });
    expect(m.exerciseId).toMatch(/^my:/);
    expect((await exercises()).find((e) => e.exerciseId === shared.exerciseId)).toEqual(shared);
    const mine = (await exercises()).find((e) => e.exerciseId === m.exerciseId)!;
    expect(mine).toMatchObject({ origin: "made", ownerUserId: "owner", name: "Flat Abs", movement: "Lie flat, curl the shoulders up.", rev: 1 });
    const m2 = await t.mutation(api.commands.userExercises.correct, { token: TOKEN, userExerciseId: a.userExerciseId, make: { movement: "Lie flat, curl up, hold two seconds." } });
    expect(m2).toEqual({ exerciseId: m.exerciseId, rev: 2 });
    const same = await t.mutation(api.commands.userExercises.correct, { token: TOKEN, userExerciseId: a.userExerciseId, make: { movement: "Lie flat, curl up, hold two seconds." } });
    expect(same.rev).toBe(2);
    expect(await row(a.userExerciseId)).toMatchObject({ exerciseId: m.exerciseId, understanding: "person" });
    await settle(t);
  });

  it("a private exercise that another row of the person uses is not edited: a new one is made", async () => {
    const a = await ensure("Flat Abs");
    const b = await ensure("Floor curl");
    const m = await t.mutation(api.commands.userExercises.correct, { token: TOKEN, userExerciseId: a.userExerciseId, make: { movement: "Curl up." } });
    await t.mutation(api.commands.userExercises.correct, { token: TOKEN, userExerciseId: b.userExerciseId, pick: { exerciseId: m.exerciseId } });
    const n = await t.mutation(api.commands.userExercises.correct, { token: TOKEN, userExerciseId: a.userExerciseId, make: { movement: "Curl up and twist." } });
    expect(n.exerciseId).not.toBe(m.exerciseId);
    expect((await exercises()).find((e) => e.exerciseId === m.exerciseId)).toMatchObject({ movement: "Curl up.", rev: 1 });
    await settle(t);
  });

  it("validates the arguments", async () => {
    const a = await ensure("Flat Abs");
    const c = (args: object) => t.mutation(api.commands.userExercises.correct, { token: TOKEN, userExerciseId: a.userExerciseId, ...args } as never);
    await expect(c({})).rejects.toThrow(/exactly one/);
    await expect(c({ pick: { exerciseId: "cat:No_Such" }, make: { movement: "x" } })).rejects.toThrow(/exactly one/);
    await expect(c({ pick: { exerciseId: "cat:No_Such" } })).rejects.toThrow(/not found/);
    await expect(c({ make: { movement: "  " } })).rejects.toThrow(/make/);
    await expect(c({ make: { movement: "x".repeat(401) } })).rejects.toThrow(/make/);
  });

  it("asks for a picture at the new rev through the daily cap", async () => {
    const a = await ensure("Flat Abs");
    await t.mutation(api.commands.userExercises.correct, { token: TOKEN, userExerciseId: a.userExerciseId, make: { movement: "Curl up." } });
    const art = await t.run((c) => c.db.query("exerciseArt").collect());
    expect(art).toMatchObject([{ status: "pending", exerciseId: expect.stringMatching(/^my:/), rev: 1, name: "Flat Abs" }]);
    await settle(t);
  });
});

describe("merge and unmerge", () => {
  const merge = (id: string, into: string, token = TOKEN) => t.mutation(api.commands.userExercises.merge, { token, userExerciseId: id, into });
  const unmerge = (id: string) => t.mutation(api.commands.userExercises.unmerge, { token: TOKEN, userExerciseId: id });
  const state = async () => Object.fromEntries((await allRows()).map((r) => [r.myName, { into: r.mergedInto, keys: r.nameKeys, adopted: r.adopted }]));

  it("merges without moving keys, resolves through the target, and unmerge restores exactly", async () => {
    const a = await ensure("Flat Abs");
    const b = await ensure("Core curl");
    const before = await state();
    await merge(a.userExerciseId, b.userExerciseId);
    expect((await state())["Flat Abs"]).toMatchObject({ into: b.userExerciseId, keys: ["flat abs"] });
    expect((await state())["Core curl"]).toMatchObject({ keys: ["core curl"] });
    expect((await t.query(api.queries.userExercises.get, { token: TOKEN, name: "Flat Abs" }))?.userExerciseId).toBe(b.userExerciseId);
    expect((await list()).map((i) => i.myName)).toEqual(["Core curl"]);
    expect((await list())[0]!.merged).toEqual([{ userExerciseId: a.userExerciseId, myName: "Flat Abs" }]);
    await unmerge(a.userExerciseId);
    expect(await state()).toEqual(before);
    expect(await list()).toHaveLength(2);
  });

  it("forbids a merge into itself and a cycle, and refuses a second merge of a merged row", async () => {
    const a = await ensure("A");
    const b = await ensure("B");
    await expect(merge(a.userExerciseId, a.userExerciseId)).rejects.toThrow(/itself/);
    await merge(a.userExerciseId, b.userExerciseId);
    await expect(merge(b.userExerciseId, a.userExerciseId)).rejects.toThrow(/itself/);
    const c = await ensure("C");
    await expect(merge(a.userExerciseId, c.userExerciseId)).rejects.toThrow(/merged into another/);
    await expect(unmerge(c.userExerciseId)).rejects.toThrow(/not merged/);
  });

  it("re-points chains to the final row and an unmerge puts them back", async () => {
    const a = await ensure("A");
    const b = await ensure("B");
    const c = await ensure("C");
    await merge(a.userExerciseId, b.userExerciseId); // a -> b
    await merge(b.userExerciseId, c.userExerciseId); // b -> c, a re-pointed to c
    const s = await state();
    expect(s["A"]!.into).toBe(c.userExerciseId);
    expect(s["B"]!.into).toBe(c.userExerciseId);
    expect(s["B"]!.adopted).toEqual([a.userExerciseId]);
    await unmerge(b.userExerciseId);
    const back = await state();
    expect(back["A"]!.into).toBe(b.userExerciseId);
    expect(back["B"]!.into).toBeUndefined();
    expect(back["B"]!.adopted).toBeUndefined();
    // a merge into a merged row goes to its final row
    const d = await ensure("D");
    await merge(d.userExerciseId, a.userExerciseId);
    expect((await state())["D"]!.into).toBe(b.userExerciseId);
  });

  it("a merged row takes no rename, note or correction; an exercise with others merged into it cannot be archived", async () => {
    const a = await ensure("A");
    const b = await ensure("B");
    await merge(a.userExerciseId, b.userExerciseId);
    await expect(t.mutation(api.commands.userExercises.rename, { token: TOKEN, userExerciseId: a.userExerciseId, myName: "Z" })).rejects.toThrow(/unmerge/);
    await expect(t.mutation(api.commands.userExercises.setNote, { token: TOKEN, userExerciseId: a.userExerciseId, note: "x" })).rejects.toThrow(/unmerge/);
    await expect(t.mutation(api.commands.userExercises.archive, { token: TOKEN, userExerciseId: b.userExerciseId })).rejects.toThrow(/unmerge/);
  });

  it("does not rewrite a session", async () => {
    await t.mutation(api.commands.sessions.save, { token: TOKEN, session: pushSession("s1", NOW - 86_400_000) });
    const sessions = () => t.run((c) => c.db.query("sessions").collect());
    const before = await sessions();
    const a = await ensure("Bench press");
    const b = await ensure("Flat bench");
    await merge(a.userExerciseId, b.userExerciseId);
    await t.mutation(api.commands.userExercises.rename, { token: TOKEN, userExerciseId: b.userExerciseId, myName: "Chest press" });
    await t.mutation(api.commands.userExercises.correct, { token: TOKEN, userExerciseId: b.userExerciseId, make: { movement: "Press the bar up." } });
    expect(await sessions()).toEqual(before);
    await settle(t);
  });
});

describe("list and get", () => {
  it("counts the logged sessions per exercise, shows the last day, the understanding and the possibly-same hint", async () => {
    await t.mutation(api.commands.sessions.save, { token: TOKEN, session: pushSession("s1", NOW - 2 * 86_400_000) });
    await t.mutation(api.commands.sessions.save, { token: TOKEN, session: pushSession("s2", NOW - 86_400_000) });
    const bench = await ensure("Bench press");
    await ensure("Bench-Press.");
    await ensure("Dips");
    await t.mutation(api.commands.userExercises.correct, { token: TOKEN, userExerciseId: bench.userExerciseId, make: { movement: "Press the bar up." } });
    const items = await list();
    expect(items.map((i) => i.myName)).toEqual(["Bench press", "Dips", "Bench-Press."]);
    expect(items[0]).toMatchObject({ timesLogged: 2, lastDone: "2026-12-01", understanding: "person", exercise: { name: "Bench press", movement: "Press the bar up.", private: true, rev: 1 }, possiblySameAs: [{ myName: "Bench-Press." }], art: { status: "pending", url: null } });
    expect(items[2]).toMatchObject({ timesLogged: 0, lastDone: null, exercise: null, art: { status: "none" } });
    expect(JSON.stringify(items)).not.toContain("userId");
    expect(await t.query(api.queries.userExercises.get, { token: TOKEN, userExerciseId: bench.userExerciseId })).toEqual(items[0]);
    expect(await t.query(api.queries.userExercises.get, { token: TOKEN, name: "nothing" })).toBeNull();
    await expect(t.query(api.queries.userExercises.get, { token: TOKEN })).rejects.toThrow(/exactly one/);
    await settle(t);
  });
});

describe("ownership and privacy", () => {
  beforeEach(() => {
    t = setupTwo();
  });

  it("refuses every command on another user's row and shows nothing of it", async () => {
    const a = await ensure("Flat Abs");
    const m = await t.mutation(api.commands.userExercises.correct, { token: TOKEN, userExerciseId: a.userExerciseId, make: { movement: "SECRET-MOVEMENT-omega" } });
    await t.mutation(api.commands.userExercises.setNote, { token: TOKEN, userExerciseId: a.userExerciseId, note: "SECRET-NOTE" });
    const id = a.userExerciseId;
    const b = (fn: unknown, args: object) => t.mutation(fn as never, { token: TOKEN_B, ...args } as never);
    const ux = api.commands.userExercises;
    for (const call of [b(ux.rename, { userExerciseId: id, myName: "x" }), b(ux.setNote, { userExerciseId: id, note: "x" }), b(ux.confirm, { userExerciseId: id }), b(ux.correct, { userExerciseId: id, make: { movement: "x" } }), b(ux.unmerge, { userExerciseId: id }), b(ux.archive, { userExerciseId: id }), b(ux.merge, { userExerciseId: id, into: id })]) {
      await expect(call).rejects.toThrow(/not found/);
    }
    // B has its own row with the same id (a deterministic id is per user) and can merge only its own
    const bRow = await t.mutation(ux.ensure, { token: TOKEN_B, name: "Flat Abs" });
    expect(bRow.userExerciseId).toBe(id);
    expect(await t.query(api.queries.userExercises.list, { token: TOKEN_B })).toMatchObject([{ myNote: null, exercise: null }]);
    // B cannot pick A's private exercise
    await expect(b(ux.correct, { userExerciseId: id, pick: { exerciseId: m.exerciseId } })).rejects.toThrow(/not found/);
    expect(JSON.stringify(await t.query(api.queries.userExercises.list, { token: TOKEN_B }))).not.toContain("SECRET");
    // A still has all of it
    expect(JSON.stringify(await list())).toContain("SECRET-NOTE");
    expect((await t.run((c) => c.db.query("userExercises").collect())).filter((r) => r.userId === USER_B)).toHaveLength(1);
    await settle(t);
  });

  it("the define shortlist of another user never holds a private exercise of this one", async () => {
    const a = await ensure("Flat Abs");
    await t.mutation(api.commands.userExercises.correct, { token: TOKEN, userExerciseId: a.userExerciseId, make: { name: "Floor curl zebra", movement: "Curl." } });
    const bRow = await t.mutation(api.commands.userExercises.ensure, { token: TOKEN_B, name: "Floor curl zebra" });
    const got = await t.query(internal.jobs.userExercises.defineInput, { userId: USER_B, userExerciseId: bRow.userExerciseId, words: "zebra curl" });
    expect(JSON.stringify(got)).not.toContain("my:");
    await settle(t);
  });
});
