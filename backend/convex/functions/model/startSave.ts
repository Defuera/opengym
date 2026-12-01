import type { JobResult } from "./ai/runJob";
import { nameFromText } from "./startFallback";
import { finalizeStartProposal } from "./proposals";
import type { StartProposal, Limit, PlanDraft, Session } from "./schema";
import type { KnownActivity } from "./ai/jobs/shared";
import { activityKey } from "./sessionShape";

/** What to store after the build_session job ran: a failed request, or a proposal the coach made (ADR-046: code never makes a session). */
export type StartOutcome = { failed: true } | { failed: false; source: "ai"; proposal: StartProposal };

/**
 * The step after the AI answer in the `build` action (ADR-046). Only the coach's answer becomes a proposal. When the coach did not answer
 * (timeout, invalid output after the retry, AI off) the request fails: no plan is made by code, the app says so and offers an empty session.
 */
export function startOutcome(r: Pick<JobResult<StartProposal>, "path" | "value">): StartOutcome {
  if (r.path !== "ai") return { failed: true };
  return { failed: false, source: "ai", proposal: r.value };
}

/**
 * The checks in code before a proposal is stored (the `save` mutation). A given name is fixed: the AI must not rename the session.
 * With no name the type is the coach's name, cut to 40 (finalizeStartProposal keeps the log's spelling). `sessions` is the FULL history.
 */
export function checkedStartProposal(doc: { name?: string; text?: string }, proposal: StartProposal, sessions: Session[], limits: Limit[]): StartProposal {
  const type = doc.name ?? (proposal.type.trim().slice(0, 40).trim() || nameFromText(doc.text ?? ""));
  return finalizeStartProposal({ ...proposal, type }, sessions, limits);
}

/**
 * The place of a proposal (ADR-021): the name the coach gave (an existing place with the same key, else a new one with an empty text),
 * else the place of the newest session of this activity. Null when neither is known.
 */
export function pickPlace<P extends { placeId: string; name: string }>(
  places: P[],
  given: string | undefined,
  lastPlaceId: string | undefined,
  rebuild?: { previousPlaceId: string; feedback: string[] },
): { place: P } | { newName: string } | null {
  const g = given?.trim();
  // A rebuild keeps the place of the proposal the person saw (ADR-035), unless the feedback names the place the coach gave.
  const prev = rebuild ? places.find((p) => p.placeId === rebuild.previousPlaceId) : undefined;
  if (rebuild && prev && (!g || activityKey(g) !== activityKey(prev.name))) {
    const text = rebuild.feedback.map(activityKey).join("\n");
    if (!g || !text.includes(activityKey(g))) return { place: prev };
  }
  if (g) {
    const found = places.find((p) => activityKey(p.name) === activityKey(g));
    return found ? { place: found } : { newName: g };
  }
  const last = lastPlaceId ? places.find((p) => p.placeId === lastPlaceId) : undefined;
  return last ? { place: last } : null;
}
