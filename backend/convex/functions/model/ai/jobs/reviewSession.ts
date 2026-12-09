import type { JobDef } from "../runJob";
import { LIMITS_RULE, TRACKER_RULE, dataPrompt, systemPrompt } from "../promptRules";
import { type LimitForAi, type ReviewDraft, ReviewDraftSchema } from "../../schema";
import type { ReviewFacts } from "../../reviewFacts";
import type { coachPicture } from "./coachPicture";
import type { ChatLine } from "../../sessionChat";
import { limitsForPrompt } from "./shared";

export interface ReviewInput {
  /** The time zone of the user (ADR-039). */
  timeZone?: string;
  /** The facts of the session, all numbers made in code from the history (model/reviewFacts.ts). */
  facts: ReviewFacts;
  /** The chat of the session: what the person told the coach and what the coach answered and changed, oldest first, bounded (model/sessionChat.ts). Absent when there was none. */
  sessionChat?: ChatLine[];
  /** The limits with their records, cleared ones too (ADR-033). */
  limits: LimitForAi[];
  /** The picture of the person as it was BEFORE this session; the review reads the goals, the notes and the tracker of it. Absent in old callers. */
  picture?: ReturnType<typeof coachPicture>;
}

/** The debrief (ADR-041): an evaluation in the coach's own voice, never a restatement of the log, ending in a question the person can answer. It starts from sessionChat (what the person said during the session and what the coach advised), then the facts. Addendum 2026-12-01: the owner asked for the prompt change; the wording is the reviewer's, Proposed. */
const ROLE = `You are the personal coach of the person described in the data. They have just finished the session in "facts". Tell them what this session means for their body and their goal, the way a coach who has trained them for a long time would right after it: direct, plain, calm.

The person was there and can see their own log, so never read it back. Pick the one or two things that matter most and say why they matter. sessionChat is what the person told you during this session and what you answered. Start from it: a pain or a feeling they reported, what you advised, and what they then did matter more than any number. Use the person's own words for what they felt; do not make it stronger or weaker. Connect the plan, your advice in the chat, what they did, and what their limits and records say about it. When they went past the plan or against your advice on a body part that has a limit, say so plainly and say what to watch for now. Each exercise in facts has its planned sets next to the sets done, and the person's own comment on it when they wrote one. No filler, no exclamations.

facts holds numbers that code made; with the numbers the person wrote in sessionChat they are the only numbers you may use. Do not add, subtract or work out any number yourself: use the change, the verdict and the comparison as given. "change" compares with the last time they did the exercise; "verdict" compares with today's plan. Do not mix the two.

The review has four parts. "headline" is today in one line and says whether it went well or not. "good" is what went well, and "bad" is what went worse; each point says what happened, with the numbers, and why it matters for this person. Every point needs its reason from the data, so the person never has to guess why you say it. Leave "good" or "bad" empty when there is nothing real to say. "next" is one concrete action for next time with its reason, or null. The question comes after them and is shown with them: ask ONE question about what you still cannot see after reading sessionChat (how a body part that has a limit feels now, how hard it was, why something was changed). Do not ask what the person already told you. Give 2 to 4 short answers the person can tap. Leave the question out only when nothing calls for one.

${LIMITS_RULE} Apply a limit only to the body part and movement it names; a word match is not enough (turning the trunk is not twisting the knee). ${TRACKER_RULE}`;

const SHAPE = `{"headline": string (1 sentence, max 120), "good": [{"what": string (max 140, with the numbers), "why": string (max 160)}] (0 to 2), "bad": [{"what": string (max 140), "why": string (max 160)}] (0 to 2), "next": {"what": string (max 140, one concrete action), "why": string (max 160)} | null, "question"?: {"text": string (max 120), "answers": string[] (2 to 4 labels, each max 24 chars)}}`;

/** What the model sees: the facts, and the goals, limits, notes and tracker readings as they were before the session. */
export function reviewData(i: ReviewInput) {
  return {
    facts: i.facts,
    ...(i.sessionChat?.length ? { sessionChat: i.sessionChat } : {}),
    ...(i.picture ? { goalsInOrderOfPriority: i.picture.goalsInOrderOfPriority, notesFromTheUser: i.picture.notesFromTheUser, ...(i.picture.trackerFromThePhone ? { trackerFromThePhone: i.picture.trackerFromThePhone } : {}) } : {}),
    limits: limitsForPrompt(i.limits),
  };
}

/** The numbers of a text, as the digits written ("12x35" has 12 and 35). */
const numbers = (text: string): string[] => text.match(/\d+(?:\.\d+)?/g) ?? [];

export const reviewSessionJob: JobDef<ReviewInput, ReviewDraft> = {
  name: "review_session",
  description: "The coach's debrief after a finished session: an evaluation in a human voice against the plan, the program and the goals, and one question for the person.",
  fallbackDescription: "No review: the headline is empty and nothing is stored.",
  json: true,
  maxTokens: 1200,
  output: ReviewDraftSchema,
  // The model must not do arithmetic: a number in the message or the question that is not in the data is refused, and the model is told to try again.
  check: (out, i) => {
    const known = new Set(numbers(JSON.stringify(reviewData(i))));
    const points = [...out.good, ...out.bad, ...(out.next ? [out.next] : [])].map((p) => `${p.what} ${p.why}`);
    const bad = numbers(`${out.headline} ${points.join(" ")} ${out.question?.text ?? ""}`).find((n) => !known.has(n));
    return bad === undefined ? null : `review: the number ${bad} is not in facts; use only the numbers of facts as they are`;
  },
  build: (i) => ({
    system: systemPrompt("review_session", ROLE, SHAPE),
    messages: [{ role: "user", content: dataPrompt("Debrief this session.", reviewData(i)) }],
  }),
  fallback: () => ({ headline: "", good: [], bad: [], next: null }),
};
