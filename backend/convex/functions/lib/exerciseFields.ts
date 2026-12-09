import { v } from "convex/values";

/** Who set the understanding of a `userExercise`: the AI proposed it, or the person chose or confirmed it (ADR-048). */
export const understandingBy = v.union(v.literal("ai"), v.literal("person"));

/**
 * A row of the central exercise library (ADR-048). Shared by all users unless `ownerUserId` is set: then it is private to that person and
 * no other user ever reads it. A shared row holds no personal data. `rev` goes up by one whenever name, movement, muscles or equipment change.
 */
export const exerciseFields = {
  /** "cat:" + the id of the public catalogue (free-exercise-db) for a catalogue exercise; "my:" + a random id for a made one. */
  exerciseId: v.string(),
  name: v.string(),
  /** One or two sentences: the equipment, the start position, the end position. Empty for a catalogue exercise until someone writes it. */
  movement: v.string(),
  muscles: v.array(v.string()),
  equipment: v.optional(v.string()),
  measure: v.optional(v.literal("time")),
  sourceId: v.optional(v.string()),
  origin: v.union(v.literal("catalogue"), v.literal("made")),
  ownerUserId: v.optional(v.string()),
  rev: v.number(),
  createdAt: v.number(),
  updatedAt: v.number(),
};

/**
 * The exercise ONE person does (ADR-048). `nameKeys` are normalised names (`artKey`); a key belongs to at most one live row per person.
 * `exerciseId` is the understanding: what the library says this exercise is. `understanding` says who set it. `myNote` is the person's own words.
 * `adopted` is the list of rows that were re-pointed from this row to its target at merge time, so that an unmerge can restore them.
 */
export const userExerciseFields = {
  userExerciseId: v.string(),
  myName: v.string(),
  nameKeys: v.array(v.string()),
  exerciseId: v.optional(v.string()),
  understanding: understandingBy,
  myNote: v.optional(v.string()),
  mergedInto: v.optional(v.string()),
  adopted: v.optional(v.array(v.string())),
  archivedAt: v.optional(v.number()),
  /** When describe_exercise last gave an answer for this row (a guess or "not known"). The backfill and the trigger skip a row that has it. */
  describeTriedAt: v.optional(v.number()),
  /** When a describe_exercise run was last scheduled for this row; it stops two runs for one row within 10 minutes. */
  describeAskedAt: v.optional(v.number()),
  createdAt: v.number(),
  updatedAt: v.number(),
};
