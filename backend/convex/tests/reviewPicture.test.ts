import { describe, expect, it } from "vitest";
import { buildReviewInput } from "../functions/model/ai/jobs/inputs";
import { reviewData, reviewSessionJob } from "../functions/model/ai/jobs/reviewSession";
import type { ContextItem, Goal, Session } from "../functions/model/schema";
import { ReviewDraftSchema, ReviewSchema } from "../functions/model/schema";
import { finalizeReview } from "../functions/model/proposals";

const DAY = 86_400_000;
const T = Date.UTC(2026, 10, 22, 14, 0, 0);
const gym = (id: string, endedAt: number, focus: string, kg: number, failed = false): Session => ({
  id, kind: "gym", type: "Gym", focus, startedAt: endedAt - 60 * 60_000, endedAt, source: "app",
  exercises: [{ name: "Leg Press", sets: [{ reps: 12, kg, max: false, ...(failed ? { failed: true } : {}) }], ...(failed ? { comment: "knee felt fine" } : {}) }],
});
const goals: Goal[] = [{ id: "g1", title: "Ski on 19 December", kind: "custom", status: "active", source: "user", createdAt: T - 30 * DAY }];
const context: ContextItem[] = [{ id: "c1", topic: "elbow", text: "Left elbow hurts", active: true, source: "user", createdAt: Date.UTC(2026, 10, 18, 9) }];

describe("review_session input (ADR-041)", () => {
  const before = gym("a", T - 3 * DAY, "Ski prep", 30);
  const now = gym("b", T, "Legs", 35, true);
  const input = buildReviewInput([before, now], now, [], { goals, context });
  const prompt = reviewSessionJob.build(input);
  const data = JSON.parse(prompt.messages[0]!.content.split("INPUT_JSON:\n")[1]!);

  it("gives the facts, compared with the last time of the same exercise whatever the focus was", () => {
    expect(data.facts.exercises).toEqual([expect.objectContaining({ name: "Leg Press", bestToday: "12x35", lastTime: { date: "2026-11-19", best: "12x30" }, change: "+5 kg", daysSinceLast: 3, firstTime: false })]);
  });

  it("gives the goals and the dated notes of the person, and no log to read back", () => {
    expect(data.goalsInOrderOfPriority[0].title).toBe("Ski on 19 December");
    expect(data.notesFromTheUser).toEqual([{ topic: "elbow", text: "Left elbow hurts", stored: "2026-11-18" }]);
    expect(data.session).toBeUndefined();
    expect(data.before).toBeUndefined();
    expect(data.facts.exercises[0]!.commentFromThePerson).toBe("knee felt fine");
  });

  it("works with no goals and notes from the caller", () => {
    const old = JSON.parse(reviewSessionJob.build(buildReviewInput([before, now], now)).messages[0]!.content.split("INPUT_JSON:\n")[1]!);
    expect(old.goalsInOrderOfPriority).toBeUndefined();
    expect(old.facts.exercises).toHaveLength(1);
  });

  it("keeps the limit rule and has no per-exercise line rules or wording safeguards", () => {
    expect(prompt.system).toContain("Apply a limit only to the body part and movement it names");
    expect(prompt.system).not.toMatch(/at most five short lines|safeguard|disclaimer/i);
  });

  it("refuses a number that is not in the data, and accepts the numbers of the facts", () => {
    const ok = { headline: "Good day.", good: [{ what: "Leg press is 5 kg more than 3 days ago.", why: "That is progress." }], bad: [], next: null, question: { text: "How is the knee?", answers: ["Fine", "Sore"] } };
    expect(reviewSessionJob.check!(ok, input)).toBeNull();
    expect(reviewSessionJob.check!({ ...ok, bad: [{ what: "That is 40 kg more.", why: "Too fast." }] }, input)).toMatch(/number 40 is not in facts/);
    expect(reviewSessionJob.check!({ ...ok, next: { what: "Add 99 kg.", why: "x" } }, input)).toMatch(/number 99/);
    expect(JSON.stringify(reviewData(input))).toContain("12x35");
  });

  it("falls back to an empty message, which the job does not store", () => {
    expect(reviewSessionJob.fallback(input)).toEqual({ headline: "", good: [], bad: [], next: null });
  });

  it("gives each exercise the planned sets next to the done sets, and the comment of the person", () => {
    const planned = [10, 6, 6, 8, 7, 6], did = [12, 6, 6, 8, 6, 12];
    const s: Session = { ...now, exercises: [{ name: "Bench", sets: did.map((reps) => ({ reps, kg: 60, max: false })), planned: planned.map((reps) => ({ reps, kg: 60, max: false })), comment: "Wow" }] };
    const e = buildReviewInput([before, s], s, [], { goals, context }).facts.exercises[0]!;
    expect(e).toMatchObject({ name: "Bench", doneSets: ["12x60", "6x60", "6x60", "8x60", "6x60", "12x60"], plannedSets: ["10x60", "6x60", "6x60", "8x60", "7x60", "6x60"], commentFromThePerson: "Wow" });
    expect(JSON.stringify(reviewData(buildReviewInput([before, s], s, [], { goals, context })))).toContain("plannedSets");
  });
});

describe("the review shape", () => {
  it("accepts a new review and an old one (summary and changes)", () => {
    expect(ReviewSchema.safeParse({ sessionId: "s", source: "ai", message: "Good.", question: { text: "How is the knee?", answers: [{ id: "a1", label: "Fine" }, { id: "a2", label: "Sore" }] } }).success).toBe(true);
    expect(ReviewSchema.safeParse({ sessionId: "s", source: "rules", summary: "Gym: 2 exercises.", changes: ["x"] }).success).toBe(true);
  });

  it("the draft needs 2 to 4 answers and a message", () => {
    expect(ReviewDraftSchema.safeParse({ headline: "Good." }).success).toBe(true);
    expect(ReviewDraftSchema.safeParse({ headline: "Good.", question: { text: "q", answers: ["only one"] } }).success).toBe(false);
    expect(ReviewDraftSchema.safeParse({ headline: "Good.", question: { text: "q", answers: ["1", "2", "3", "4", "5"] } }).success).toBe(false);
    expect(ReviewDraftSchema.safeParse({ headline: "" }).success).toBe(false);
  });

  const pt = { what: "Bench 12x60 at the end.", why: "Double the plan, so the back-off was easy." };
  it("accepts the new shape and refuses a point with no reason", () => {
    expect(ReviewDraftSchema.safeParse({ headline: "Strong day.", good: [pt], bad: [], next: pt }).success).toBe(true);
    expect(ReviewDraftSchema.safeParse({ headline: "Strong day.", good: [{ what: "Bench 12x60." }] }).success).toBe(false);
    expect(ReviewDraftSchema.safeParse({ headline: "Strong day.", bad: [{ what: "x", why: "" }] }).success).toBe(false);
    expect(ReviewDraftSchema.safeParse({ headline: "Strong day.", good: [pt, pt, pt] }).success).toBe(false);
    expect(ReviewDraftSchema.safeParse({ headline: "Strong day.", next: { what: "x", why: "y".repeat(161) } }).success).toBe(false);
  });

  it("fills the plain message from the headline and the points", () => {
    const r = finalizeReview(ReviewDraftSchema.parse({ headline: "Strong day.", good: [pt], next: pt }));
    expect(r.headline).toBe("Strong day.");
    expect(r.good).toEqual([pt]);
    expect("bad" in r).toBe(false);
    expect(r.message).toBe("Strong day.\n\nGood:\n- Bench 12x60 at the end. Double the plan, so the back-off was easy.\n\nNext time:\n- Bench 12x60 at the end. Double the plan, so the back-off was easy.");
    expect(ReviewSchema.safeParse({ sessionId: "s", source: "ai", ...r }).success).toBe(true);
  });

  it("code makes the answer ids", () => {
    expect(finalizeReview(ReviewDraftSchema.parse({ headline: "Good.", question: { text: "Pain?", answers: ["No", "A bit"] } }))).toEqual({ message: "Good.", headline: "Good.", question: { text: "Pain?", answers: [{ id: "a1", label: "No" }, { id: "a2", label: "A bit" }] } });
    expect(finalizeReview(ReviewDraftSchema.parse({ headline: "Good." }))).toEqual({ message: "Good.", headline: "Good." });
  });
});

describe("review_session with the chat of the session", () => {
  const a = gym("a", T - 3 * DAY, "Ski prep", 30);
  const b = gym("b", T, "Legs", 35);
  const chat = [{ who: "person" as const, text: "Can feel it a bit on step down. Started on the 2nd set of 15 reps" }, { who: "coach" as const, text: "Skip the leg press.", changed: ["Removed Leg Press"] }];
  it("carries sessionChat right after facts, and its numbers are allowed", () => {
    const input = buildReviewInput([a, b], b, [], { goals, context, sessionChat: chat });
    expect(Object.keys(reviewData(input)).slice(0, 2)).toEqual(["facts", "sessionChat"]);
    expect(reviewData(input).sessionChat).toEqual(chat);
    expect(reviewSessionJob.check!({ headline: "You felt it from set 2, at 15 reps.", good: [], bad: [], next: null }, input)).toBeNull();
    expect(reviewSessionJob.check!({ headline: "You did 99 reps.", good: [], bad: [], next: null }, input)).toMatch(/number 99/);
  });
  it("leaves the field out with no chat, and the prompt names sessionChat", () => {
    expect("sessionChat" in reviewData(buildReviewInput([a, b], b, [], { goals, context, sessionChat: [] }))).toBe(false);
    expect("sessionChat" in reviewData(buildReviewInput([a, b], b))).toBe(false);
    expect(reviewSessionJob.build(buildReviewInput([a, b], b)).system).toContain("sessionChat is what the person told you");
  });
});
