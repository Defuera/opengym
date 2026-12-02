import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { api } from "../functions/_generated/api";
import { toSession } from "../functions/lib/db";
import { knownExercises } from "../functions/lib/userExercisesRead";
import { coachPicture } from "../functions/model/ai/jobs/coachPicture";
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

describe("the coach input carries movement and myNote", () => {
  it("coachPicture gives each exercise the person's name, the movement and the note, and nothing when there is none", async () => {
    await t.mutation(api.commands.sessions.save, { token: TOKEN, session: pushSession("s1", NOW - 86_400_000) });
    const a = await ensure("Bench press");
    await t.mutation(ux.correct, { token: TOKEN, userExerciseId: a.userExerciseId, make: { name: "Flat bench", movement: "Lie on the bench, press the bar up." } });
    await t.mutation(ux.setNote, { token: TOKEN, userExerciseId: a.userExerciseId, note: "wide grip" });
    await settle(t);
    const picture = await t.run(async (c) => coachPicture((await c.db.query("sessions").collect()).map(toSession), [], [], [], [], NOW, undefined, undefined, undefined, await knownExercises(c, "owner")));
    const known = picture.exercisesTheUserKnows;
    expect(known.find((e) => e.name === "Bench press")).toMatchObject({ name: "Bench press", movement: "Lie on the bench, press the bar up.", myNote: "wide grip" });
    expect(known.find((e) => e.name === "Dips")).not.toHaveProperty("movement");
    expect(known.find((e) => e.name === "Dips")).not.toHaveProperty("myNote");
  });

  it("reaches the coach through a start request", async () => {
    const calls = stubOpenAi(() => "{}");
    await t.mutation(api.commands.sessions.save, { token: TOKEN, session: pushSession("s1", NOW - 86_400_000) });
    const a = await ensure("Dips");
    await t.mutation(ux.rename, { token: TOKEN, userExerciseId: a.userExerciseId, myName: "Bar dips" });
    await t.mutation(ux.setNote, { token: TOKEN, userExerciseId: a.userExerciseId, note: "elbows in" });
    await t.mutation(api.commands.start.request, { token: TOKEN, requestId: "sr1", name: "Gym", text: "chest" });
    await settle(t);
    const build = calls.find((c) => c.job === "build_session");
    expect(build).toBeDefined();
    expect(build!.input.exercisesTheUserKnows.find((e: { name: string }) => e.name === "Bar dips")).toMatchObject({ myNote: "elbows in" });
  });
});
