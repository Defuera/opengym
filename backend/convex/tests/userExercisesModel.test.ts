import { describe, expect, it } from "vitest";
import sources from "../functions/model/data/exerciseSources.json";
import { type SourceExercise, shortlist } from "../functions/model/exerciseArt";
import { defineExerciseJob } from "../functions/model/ai/jobs/defineExercise";
import { DefineExerciseSchema } from "../functions/model/schema";
import { type LibraryExercise, type UserExerciseRow, followMerge, knownLookup, nameKey, possiblySame, resolveName, usageOf, userExerciseIdFor } from "../functions/model/userExercises";

const EX = sources.exercises as SourceExercise[];
const row = (id: string, myName: string, extra: Partial<UserExerciseRow> = {}): UserExerciseRow => ({ userExerciseId: id, myName, nameKeys: [nameKey(myName)], understanding: "ai", ...extra });
const lib = (exerciseId: string, name: string, extra: Partial<LibraryExercise> = {}): LibraryExercise => ({ exerciseId, name, movement: "", muscles: [], origin: "catalogue", rev: 1, ...extra });
const library = (...l: LibraryExercise[]) => new Map(l.map((e) => [e.exerciseId, e]));

describe("userExerciseIdFor", () => {
  it("is deterministic and differs per key", () => {
    expect(userExerciseIdFor("flat abs")).toBe(userExerciseIdFor("flat abs"));
    expect(userExerciseIdFor("flat abs")).not.toBe(userExerciseIdFor("flat abss"));
    expect(userExerciseIdFor("flat abs")).toMatch(/^ux:[0-9a-f]{16}$/);
  });
});

describe("resolveName", () => {
  const cat = lib("cat:Crunch", "Crunch");
  it("resolves a name key to its row and library exercise, with the same normalisation as artKey", () => {
    const r = resolveName("  FLAT   abs ", [row("u1", "Flat Abs", { exerciseId: "cat:Crunch" })], library(cat), "me");
    expect(r).toMatchObject({ state: "resolved", holder: { userExerciseId: "u1" }, row: { userExerciseId: "u1" }, exercise: { exerciseId: "cat:Crunch" } });
  });

  it("is unknown for a name no row holds, and has no exercise for a row with none", () => {
    expect(resolveName("Squat", [row("u1", "Flat Abs")], library(), "me")).toMatchObject({ state: "unknown", row: null, exercise: null });
    expect(resolveName("Flat Abs", [row("u1", "Flat Abs")], library(), "me")).toMatchObject({ state: "resolved", exercise: null });
  });

  it("follows a merge to the target", () => {
    const rows = [row("a", "Flat Abs", { mergedInto: "b" }), row("b", "Core", { exerciseId: "cat:Crunch" })];
    const r = resolveName("flat abs", rows, library(cat), "me");
    expect(r).toMatchObject({ state: "merged", holder: { userExerciseId: "a" }, row: { userExerciseId: "b" }, exercise: { exerciseId: "cat:Crunch" } });
  });

  it("an archived row does not resolve, and a live row wins over an archived one for the same key", () => {
    expect(resolveName("Flat Abs", [row("a", "Flat Abs", { archivedAt: 1 })], library(), "me")).toMatchObject({ state: "archived", row: null });
    const both = [row("a", "Flat Abs", { archivedAt: 1 }), row("b", "Flat Abs")];
    expect(resolveName("Flat Abs", both, library(), "me")).toMatchObject({ state: "resolved", row: { userExerciseId: "b" } });
  });

  it("never returns the private exercise of another user", () => {
    const theirs = lib("my:x", "Theirs", { origin: "made", ownerUserId: "other" });
    const rows = [row("a", "Flat Abs", { exerciseId: "my:x" })];
    expect(resolveName("Flat Abs", rows, library(theirs), "me").exercise).toBeNull();
    expect(resolveName("Flat Abs", rows, library(theirs), "other").exercise).toMatchObject({ exerciseId: "my:x" });
  });

  it("stops at a broken merge loop", () => {
    const m = new Map([["a", row("a", "A", { mergedInto: "b" })], ["b", row("b", "B", { mergedInto: "a" })]]);
    expect(followMerge(m, "a")).not.toBeNull();
  });
});

describe("usageOf, possiblySame, knownLookup", () => {
  const rows = [row("a", "Leg Press"), row("b", "Leg-Press."), row("c", "Squat", { mergedInto: "a" })];
  it("counts sessions with sets through merges", () => {
    const sessions = [
      { endedAt: 100, exercises: [{ name: "leg press", sets: [{}] }, { name: "Squat", sets: [{}] }] },
      { endedAt: 200, exercises: [{ name: "Squat", sets: [{}] }, { name: "Unknown", sets: [{}] }, { name: "Leg-Press.", sets: [] }] },
    ];
    const u = usageOf(rows, sessions);
    expect(u.get("a")).toEqual({ times: 3, last: 200 });
    expect(u.get("b")).toBeUndefined();
  });

  it("suggests near-equal names only, never merged rows", () => {
    const s = possiblySame(rows);
    expect(s.get("a")).toEqual(["b"]);
    expect(s.get("b")).toEqual(["a"]);
    expect(s.has("c")).toBe(false);
  });

  it("gives the coach the person's name, the movement and the note, and a merged name the target's facts", () => {
    const r = [row("a", "Flat Abs", { exerciseId: "my:1", myNote: "on the floor, feet up" }), row("b", "Crunch", { mergedInto: "a" }), row("c", "Plank", { exerciseId: "cat:P" })];
    const k = knownLookup(r, library(lib("my:1", "Flat Abs", { movement: "Lie flat, curl the shoulders up.", origin: "made", ownerUserId: "me" }), lib("cat:P", "Plank")), "me");
    expect(k.get("flat abs")).toEqual({ myName: "Flat Abs", movement: "Lie flat, curl the shoulders up.", myNote: "on the floor, feet up" });
    expect(k.get("crunch")).toEqual(k.get("flat abs"));
    expect(k.get("plank")).toEqual({ myName: "Plank" });
  });
});

describe("shortlist with the person's words", () => {
  it("finds an exercise by words in the description and keeps the exact name first", () => {
    expect(shortlist("zzzz qqqq", EX)).toEqual([]);
    const found = shortlist("zzzz qqqq", EX, 12, "hanging leg raise");
    expect(found.length).toBeGreaterThan(0);
    expect(found.some((e) => e.name.toLowerCase().includes("leg raise"))).toBe(true);
    expect(shortlist("Barbell Curl", EX, 12, "something else")[0]!.name.toLowerCase()).toBe("barbell curl");
  });
});

describe("define_exercise", () => {
  const input = { words: "lying on the floor, legs up, I curl my shoulders", myName: "Flat Abs", current: { name: "Plank", movement: "" }, candidates: [{ exerciseId: "cat:Crunch", name: "Crunch", equipment: "body only" }] };
  const out = { candidates: [{ exerciseId: "cat:Crunch", why: "same curl" }], make: { name: "Flat Abs", movement: "Lie on the back, curl up.", muscles: ["abdominals"] } };

  it("accepts a valid output and at most 3 candidates", () => {
    expect(DefineExerciseSchema.safeParse(out).success).toBe(true);
    const four = { ...out, candidates: Array.from({ length: 4 }, (_, i) => ({ exerciseId: `c${i}`, why: "x" })) };
    expect(DefineExerciseSchema.safeParse(four).success).toBe(false);
    expect(DefineExerciseSchema.safeParse({ ...out, make: { ...out.make, movement: "" } }).success).toBe(false);
  });

  it("checks that a candidate is in the shortlist and not twice", () => {
    expect(defineExerciseJob.check!(out, input)).toBeNull();
    expect(defineExerciseJob.check!({ ...out, candidates: [{ exerciseId: "cat:Other", why: "x" }] }, input)).toMatch(/shortlist/);
    expect(defineExerciseJob.check!({ ...out, candidates: [out.candidates[0]!, out.candidates[0]!] }, input)).toMatch(/twice/);
  });

  it("falls back to no candidates and the person's words as the movement", () => {
    const f = defineExerciseJob.fallback({ ...input, words: "  curl up from the floor  " });
    expect(f).toEqual({ candidates: [], make: { name: "Flat Abs", movement: "curl up from the floor", muscles: [] } });
    expect(DefineExerciseSchema.safeParse(f).success).toBe(true);
  });

  it("sends only the words, the name, what is understood and the shortlist", () => {
    const p = defineExerciseJob.build(input);
    const user = p.messages[0]!.content;
    expect(user).toContain("lying on the floor");
    expect(Object.keys(JSON.parse(user.slice(user.indexOf("INPUT_JSON:\n") + 12))).sort()).toEqual(["myName", "shortlist", "understoodNow", "words"]);
  });
});
