import { z } from "zod";

/** Longest `movement` text, `myNote` text, and the most muscles of a library exercise (ADR-048). */
export const MOVEMENT_MAX = 400;
export const NOTE_MAX = 600;
export const MUSCLES_MAX = 8;

export const MovementSchema = z.string().trim().min(1).max(MOVEMENT_MAX);
export const MusclesSchema = z.array(z.string().trim().min(1).max(40)).max(MUSCLES_MAX);

/** A new exercise written from the person's words (output of define_exercise, input of `correct` with `make`). */
export const MadeExerciseSchema = z.object({
  name: z.string().trim().min(1).max(80),
  movement: MovementSchema,
  muscles: MusclesSchema,
  equipment: z.string().trim().min(1).max(60).optional(),
});
export type MadeExercise = z.infer<typeof MadeExerciseSchema>;

/** define_exercise output: up to 3 library candidates and one new exercise. A proposal; nothing is saved by the job. */
export const DefineExerciseSchema = z.object({
  candidates: z.array(z.object({ exerciseId: z.string().min(1).max(200), why: z.string().trim().max(200) })).max(3),
  make: MadeExerciseSchema,
});
export type DefineExerciseOutput = z.infer<typeof DefineExerciseSchema>;
