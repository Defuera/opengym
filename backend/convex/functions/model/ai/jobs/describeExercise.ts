import { z } from "zod";
import type { JobDef } from "../runJob";
import { dataPrompt, systemPrompt } from "../promptRules";
import { MOVEMENT_MAX, MUSCLES_MAX } from "../../schema";

/**
 * describe_exercise (ADR-051 addendum 2026-12-09): the coach writes a first description of an exercise the person does, from raw data only: the name the person
 * uses, the library exercise it is linked to, the equipment text of the places, the person's sets of the last 90 days and the plan notes that named it.
 * `known: false` when the data does not tell how one repetition goes. A GUESS: the caller saves it as `understanding: "ai"`, for the person to confirm.
 * ADR-004 pipeline: prompt, provider, JSON, zod, one retry, plain code fallback (known: false: nothing is written).
 */
export interface DescribeExerciseInput {
  /** What the person calls the exercise. */
  myName: string;
  /** The library exercise the name is linked to, or null. */
  library: { name: string; equipment?: string; muscles: string[] } | null;
  /** The equipment text of the places where the person logged it. */
  places: string[];
  /** The sets of the last 90 days: `{date, reps, kg}` or `{date, minutes}`. */
  sets: ({ date: string; reps: number; kg: number } | { date: string; minutes: number; distanceKm?: number })[];
  /** Plan notes of the coach that named the exercise. */
  planNotes: string[];
}

export const DescribeExerciseSchema = z.object({
  known: z.boolean(),
  movement: z.string().trim().max(MOVEMENT_MAX).default(""),
  muscles: z.array(z.string().trim().min(1).max(40)).max(MUSCLES_MAX).default([]),
  equipment: z.string().trim().max(60).default(""),
});
export type DescribeExerciseOutput = z.infer<typeof DescribeExerciseSchema>;

const ROLE = `A person logs an exercise under their own name. Say how one repetition goes: the equipment, the start position and the end position. Also give the muscles it works and the equipment. Use what you know about the exercise from its name and the library entry; the place says which equipment there is, and the sets show the loads he uses. Set known to false only when the name could mean several different movements and the data does not settle which.`;

export const describeExerciseJob: JobDef<DescribeExerciseInput, DescribeExerciseOutput> = {
  name: "describe_exercise",
  description: "Writes a first description of the person's exercise from their name for it, the linked library exercise, the places and their logged sets. A guess for the person to confirm.",
  fallbackDescription: "known: false; nothing is written and the exercise keeps asking the person.",
  json: true,
  maxTokens: 400,
  output: DescribeExerciseSchema,
  check: (o) => (o.known && o.movement.length === 0 ? "movement is empty while known is true" : null),
  build: (i) => ({
    system: systemPrompt("describe_exercise", ROLE, `{"known": boolean, "movement": string (max ${MOVEMENT_MAX} chars: equipment, start position, end position of one repetition), "muscles": string[] (max ${MUSCLES_MAX}), "equipment": string (max 60 chars)}`),
    messages: [{ role: "user", content: dataPrompt("Describe this exercise.", i) }],
  }),
  fallback: () => ({ known: false, movement: "", muscles: [], equipment: "" }),
};
