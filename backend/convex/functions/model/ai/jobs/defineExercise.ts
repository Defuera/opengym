import type { JobDef } from "../runJob";
import type { ImageInput } from "../provider";
import { dataPrompt, systemPrompt } from "../promptRules";
import { DefineExerciseSchema, type DefineExerciseOutput, MOVEMENT_MAX } from "../../schema";

/**
 * KEPT FOR OLD APP BUILDS (ADR-051): the current app does not call this job; the coach chat drafts the change instead (`draft_exercise`).
 * define_exercise (ADR-048): the person says in their own words what they really do ("This is not what I do"). The job returns up to 3 library candidates and one
 * new exercise written from the words. A PROPOSAL: nothing is saved by the job (ADR-002); the person picks, and `commands/userExercises:correct` saves.
 * Only the exercise words, the name, the current understanding and a shortlist of exercises go to the provider: never a record, a limit or a session (ADR-015).
 * ADR-004 pipeline: prompt, provider, JSON, zod, one retry, plain code fallback.
 */
export interface DefineExerciseInput {
  /** What the person wrote or said about what they do (a transcript for a voice message). */
  words: string;
  /** What the person calls the exercise. */
  myName: string;
  /** What the app understands it to be now, or null. */
  current: { name: string; movement: string } | null;
  /** The shortlist: public catalogue exercises and the person's own private ones that share words with the name or the words. */
  candidates: { exerciseId: string; name: string; equipment: string; movement?: string }[];
  images?: ImageInput[];
}

const ROLE = `A person logs an exercise under their own name, and says what they really do when the app understood it differently. From their words (and any photo), pick up to 3 candidates that are the same movement on the same kind of equipment, best first, each with a short reason (why). Also write the exercise as the person describes it: its name (the person's own name unless the words call for another), the movement in one or two sentences (the equipment, the start position, the end position of one repetition), the muscles it works, and the equipment. If no candidate is the same movement, return an empty candidates list.`;

export const defineExerciseJob: JobDef<DefineExerciseInput, DefineExerciseOutput> = {
  name: "define_exercise",
  description: "Proposes what an exercise is from the person's own words: up to 3 library candidates and one new exercise. Saves nothing.",
  fallbackDescription: "No candidates; the new exercise has the person's name and their words (trimmed) as the movement.",
  json: true,
  maxTokens: 700,
  output: DefineExerciseSchema,
  check: (o, i) => {
    const ids = o.candidates.map((c) => c.exerciseId);
    if (ids.some((id) => !i.candidates.some((c) => c.exerciseId === id))) return "a candidate is not in the shortlist";
    return new Set(ids).size === ids.length ? null : "a candidate is given twice";
  },
  build: (i) => ({
    system: systemPrompt("define_exercise", ROLE, `{"candidates": [{"exerciseId": string (one id of the shortlist), "why": string (max 200 chars)}] (0 to 3), "make": {"name": string, "movement": string (max ${MOVEMENT_MAX} chars), "muscles": string[] (max 8), "equipment": string (optional)}}`),
    messages: [{ role: "user", content: dataPrompt("Say what this exercise is.", { words: i.words, myName: i.myName, understoodNow: i.current, shortlist: i.candidates }) }],
    ...(i.images?.length ? { images: i.images } : {}),
  }),
  fallback: (i) => ({ candidates: [], make: { name: i.myName.trim().slice(0, 80) || "Exercise", movement: i.words.trim().slice(0, MOVEMENT_MAX) || i.myName.trim().slice(0, MOVEMENT_MAX) || "Exercise", muscles: [] } }),
};
