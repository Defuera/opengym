import type { MutationCtx } from "../_generated/server";
import type { Doc } from "../_generated/dataModel";
import { allSessions, messageByMessageId, threadByThreadId } from "./db";
import { programByProgramId } from "./programsDb";
import { activeLimits } from "./limitsDb";
import { fileByFileId } from "./files";
import { unansweredFileIds } from "./unansweredDb";
import { PLACE_QUOTE_MAX, PLACE_TEXT_MAX } from "./placeFields";
import { placeByPlaceId, setPlaceText } from "./placesDb";
import { requestExerciseArt } from "./exerciseArtDb";
import { buildLogDraft } from "./logDraftDb";
import { buildExerciseDraft } from "./exerciseDraftDb";
import { buildSessionTimesDraft } from "./sessionTimesDraftDb";
import { type StoredSessionTimesDraft, sessionTimesDetail } from "../model/sessionTimesDraft";
import { type StoredExerciseDraft, exerciseDetail } from "../model/exerciseDraft";
import { addDetail, placeDetail, sessionPlaceDetail, programDetail, proposeDetail, removeDetail, replaceDetail } from "../model/actionDetail";
import { type ActionResult, type CoachAction, CoachActionSchema, editPlaceText, toPlanned } from "../model/coachTools";
import { type OneChange, type OpenExercise, type SessionSeen, addOne, exerciseStamp, removeOne, replaceOne } from "../model/openSession";
import { logDetail, type StoredLogDraft } from "../model/logDraft";
import type { StoredProposal } from "../model/proposalText";
import { finalizePlan } from "../model/proposals";
import type { Limit, PlanExercise, Session } from "../model/schema";

/** What the coach read when it made the actions: the open session it saw (id and rev), and the user message of the turn. */
export interface TurnBase {
  turnId: string;
  openSessionId?: string;
  rev?: number;
  /** What the coach read of the open session, exercise by exercise (ADR-045). With it a newer rev blocks only the actions that touch what changed. */
  seen?: SessionSeen;
  /** The screen the person sent the message from: only a hint. On "log" a draft always makes an entry; elsewhere a draft makes one when it has a category (ADR-032). */
  screen?: string;
}

type Ctx = MutationCtx;
type Row = Doc<"openSession">;
type Evidence = "person_said" | "seen_in_photo";

const SESSION_TOOLS = new Set(["set_session_place", "replace_open_exercise", "add_open_exercise", "remove_open_exercise", "rebuild_open_session"]);

const CHANGED = "the session changed since the coach read it";

/**
 * Why the open session cannot be changed by this action, or null. Another session is refused (ADR-028: the phone wins).
 * A newer rev alone is not a reason (the app bumps it on every save, and the coach reads seconds before it writes, ADR-045):
 * with what the coach read (`seen`), the action is refused only when the exercise it touches (or the place) is not as the coach read it.
 * Without `seen`, or for a rebuild (it is about the whole session), a newer rev refuses as before.
 */
function sessionProblem(row: Row | null, base: TurnBase, a: CoachAction): string | null {
  if (!row || base.openSessionId === undefined) return "no session is open";
  if (row.id !== base.openSessionId) return "another session is open now";
  if (base.rev === undefined || row.rev === base.rev) return null;
  const seen = base.seen;
  if (!seen || a.name === "rebuild_open_session") return CHANGED;
  if (a.name === "set_session_place") return row.placeId === seen.placeId ? null : CHANGED;
  const id = a.name === "add_open_exercise" ? a.arguments.afterExerciseId : a.name === "replace_open_exercise" || a.name === "remove_open_exercise" ? a.arguments.exerciseId : undefined;
  if (id === undefined) return null;
  const before = seen.exercises.find((x) => x.id === id)?.stamp;
  const now = row.exercises.find((x) => x.id === id);
  // An exercise the coach never saw is not found by the plain check below; one it saw and that is gone or different is a change.
  if (before === undefined) return null;
  return now && exerciseStamp(now) === before ? null : CHANGED;
}

/** The words for an action in the "Not done" line: "remove Leg Press", "add Wall Sit". */
function actionWhat(a: CoachAction, exercises: OpenExercise[]): string {
  const ex = (id: string) => exercises.find((e) => e.id === id)?.name ?? "an exercise";
  switch (a.name) {
    case "remove_open_exercise":
      return `remove ${ex(a.arguments.exerciseId)}`;
    case "replace_open_exercise":
      return `change ${ex(a.arguments.exerciseId)} to ${a.arguments.exercise.name.trim()}`;
    case "add_open_exercise":
      return `add ${a.arguments.exercise.name.trim()}`;
    case "set_session_place":
      return "change the place of the session";
    case "update_place":
      return "update the place";
    case "rebuild_open_session":
      return "rebuild the session";
    case "draft_log":
      return "draft the log";
    case "propose_program":
      return "propose the program";
    case "draft_exercise":
      return "draft the exercise";
    case "draft_session_times":
      return "draft the session times";
  }
}

/** Why the person's message cannot be the evidence, or null. Only the person's own words or a photo of this turn count (ADR-021, ADR-032). */
async function evidenceProblem(ctx: Ctx, userId: string, trigger: Doc<"messages"> | null, evidence: Evidence): Promise<string | null> {
  if (!trigger || trigger.role !== "user") return "no message of the person in this turn";
  if (evidence === "person_said") return trigger.text.trim() ? null : "the person said nothing in this turn";
  // The photos of the person's messages since the last coach answer count: one turn answers them all (ADR-040).
  for (const id of await unansweredFileIds(ctx, userId, trigger.threadId, trigger)) if ((await fileByFileId(ctx, userId, id))?.kind === "image") return null;
  return "no photo in this turn";
}

/**
 * Does the actions of one coach turn, in order, in one transaction (ADR-032). Each action is checked again against the data now:
 * the zod shape, the session id and rev, the person's work, the plan safety limits and the avoid rules (ADR-004, ADR-015), the evidence
 * of a place change. A refused action changes nothing and says why. Only set_session_place changes the session's place (ADR-035), and the new place counts for the rest of the turn. The open session is
 * written once, with `rev + 1` and `updatedBy: "coach"`. A rebuild writes nothing: it is checked the same way and returned as a
 * proposal (status "drafted"), one per turn, for the message to hold until the person approves (lib/proposalDb.ts).
 */
export async function executeActions(ctx: Ctx, userId: string, base: TurnBase, actions: unknown[]): Promise<{ results: ActionResult[]; notDone: { what: string; reason: string }[]; proposal?: StoredProposal | StoredLogDraft | StoredExerciseDraft | StoredSessionTimesDraft; program?: { brief: string; programId?: string } }> {
  const results: ActionResult[] = [];
  const notDone: { what: string; reason: string }[] = [];
  const row = await ctx.db.query("openSession").withIndex("by_user", (q) => q.eq("userId", userId)).unique();
  let exercises: OpenExercise[] = row?.exercises ?? [];
  let changed = false;
  let placeId = row?.placeId;
  const trigger = await messageByMessageId(ctx, userId, base.turnId);
  const seenIds = new Set<string>();
  let facts: { sessions: Session[]; limits: Limit[] } | null = null;
  // The plan safety limits and the avoid rules, as for any proposed plan. The weight cap reads the FULL history.
  const safe = async (list: PlanExercise[]) => {
    facts ??= { sessions: await allSessions(ctx, userId), limits: await activeLimits(ctx, userId) };
    return finalizePlan({ rationale: "", exercises: list }, facts.sessions, facts.limits).exercises;
  };
  const stamp = Date.now().toString(36);
  let n = 0;
  const newId = () => `${stamp}c${(n++).toString(36)}`;
  const art: string[] = [];
  let proposal: StoredProposal | StoredLogDraft | StoredExerciseDraft | StoredSessionTimesDraft | undefined;
  let program: { brief: string; programId?: string } | undefined;

  for (const raw of actions) {
    const rawObj = (raw ?? {}) as { id?: unknown; name?: unknown };
    const actionId = typeof rawObj.id === "string" ? rawObj.id : "";
    const name = typeof rawObj.name === "string" ? rawObj.name : "";
    let what = name ? name.replace(/_/g, " ") : "an action";
    const reject = (reason: string) => {
      results.push({ actionId, name, status: "rejected", reason });
      notDone.push({ what, reason });
    };
    const parsed = CoachActionSchema.safeParse(raw);
    if (!parsed.success) {
      reject("invalid action");
      continue;
    }
    const a: CoachAction = parsed.data;
    if (seenIds.has(a.id)) {
      reject("the action id is used twice");
      continue;
    }
    seenIds.add(a.id);
    what = actionWhat(a, row?.exercises ?? []);
    const problem = SESSION_TOOLS.has(a.name) ? sessionProblem(row, base, a) : null;
    if (problem) {
      reject(problem);
      continue;
    }
    let change: OneChange | null = null;
    let detail = "";
    switch (a.name) {
      case "update_place": {
        const why = await evidenceProblem(ctx, userId, trigger, a.arguments.evidence);
        const place = why ? null : await placeByPlaceId(ctx, userId, a.arguments.placeId);
        if (why || !place) {
          reject(why ?? "no such place");
          continue;
        }
        const after = editPlaceText(place.text, a.arguments.add, a.arguments.remove);
        if (after.length > PLACE_TEXT_MAX) {
          reject(`the place text would be longer than ${PLACE_TEXT_MAX} characters`);
          continue;
        }
        const quote = (trigger!.text.trim() || "(photo)").slice(0, PLACE_QUOTE_MAX);
        const wrote = await setPlaceText(ctx, userId, place, after, "chat", quote, undefined, a.arguments.evidence);
        results.push({ actionId: a.id, name: a.name, status: "applied", ...(wrote ? { detail: placeDetail(place.name, a.arguments.add, a.arguments.remove) } : { reason: "no change: the place text says it already" }) });
        continue;
      }
      case "set_session_place": {
        const why = await evidenceProblem(ctx, userId, trigger, "person_said");
        const place = why ? null : await placeByPlaceId(ctx, userId, a.arguments.placeId);
        if (why || !place) {
          reject(why ?? "no such place");
          continue;
        }
        if (place.placeId === placeId) {
          results.push({ actionId: a.id, name: a.name, status: "applied", reason: "no change: the session is at this place already" });
          continue;
        }
        const was = placeId ? await placeByPlaceId(ctx, userId, placeId) : null;
        placeId = place.placeId;
        changed = true;
        results.push({ actionId: a.id, name: a.name, status: "applied", detail: sessionPlaceDetail(was?.name ?? null, place.name) });
        continue;
      }
      case "replace_open_exercise":
      case "add_open_exercise": {
        const [ex] = await safe([a.arguments.exercise]);
        if (!ex) {
          reject("a limit marks this exercise avoid");
          continue;
        }
        const old = a.name === "replace_open_exercise" ? exercises.find((e) => e.id === a.arguments.exerciseId) : undefined;
        detail = old ? replaceDetail(old, ex) : addDetail(ex);
        change = a.name === "replace_open_exercise" ? replaceOne(exercises, a.arguments.exerciseId, toPlanned(ex), newId()) : addOne(exercises, toPlanned(ex), newId(), a.arguments.afterExerciseId);
        if (change.ok) art.push(ex.name.trim());
        break;
      }
      case "remove_open_exercise": {
        const gone = exercises.find((e) => e.id === a.arguments.exerciseId);
        if (gone) detail = removeDetail(gone);
        change = removeOne(exercises, a.arguments.exerciseId);
        break;
      }
      case "draft_log": {
        if (proposal || program) {
          reject("one proposal per turn");
          continue;
        }
        if (!trigger || trigger.role !== "user") {
          reject("no message of the person in this turn");
          continue;
        }
        const made = await buildLogDraft(ctx, userId, a.arguments, Date.now(), base.screen === "log");
        if ("reject" in made) {
          reject(made.reject);
          continue;
        }
        proposal = made.draft;
        // A part that was left out is said in the action: `reason` is the sign for the app to show the line under the draft card.
        results.push({ actionId: a.id, name: a.name, status: "drafted", detail: logDetail(made.draft, made.dropped), ...(made.dropped ? { reason: made.dropped.slice(0, 120) } : {}) });
        continue;
      }
      case "draft_exercise": {
        if (proposal || program) {
          reject("one proposal per turn");
          continue;
        }
        if (!trigger || trigger.role !== "user") {
          reject("no message of the person in this turn");
          continue;
        }
        const made = await buildExerciseDraft(ctx, userId, a.arguments);
        if ("reject" in made) {
          reject(made.reject);
          continue;
        }
        proposal = made.draft;
        results.push({ actionId: a.id, name: a.name, status: "drafted", detail: exerciseDetail(made.draft) });
        continue;
      }
      case "draft_session_times": {
        if (proposal || program) {
          reject("one proposal per turn");
          continue;
        }
        if (!trigger || trigger.role !== "user") {
          reject("no message of the person in this turn");
          continue;
        }
        const made = await buildSessionTimesDraft(ctx, userId, a.arguments);
        if ("reject" in made) {
          reject(made.reject);
          continue;
        }
        proposal = made.draft;
        results.push({ actionId: a.id, name: a.name, status: "drafted", detail: sessionTimesDetail(made.draft) });
        continue;
      }
      case "propose_program": {
        if (proposal || program) {
          reject("one proposal per turn");
          continue;
        }
        if (!trigger || trigger.role !== "user") {
          reject("no message of the person in this turn");
          continue;
        }
        const thread = await threadByThreadId(ctx, userId, trigger.threadId);
        const target = a.arguments.programId ?? trigger.context?.programId ?? thread?.about?.id;
        if (target !== undefined && !(await programByProgramId(ctx, userId, target))) {
          reject("no such program");
          continue;
        }
        program = { brief: a.arguments.brief, ...(target !== undefined ? { programId: target } : {}) };
        results.push({ actionId: a.id, name: a.name, status: "drafted", detail: programDetail(target !== undefined) });
        continue;
      }
      case "rebuild_open_session": {
        const list = await safe(a.arguments.exercises);
        if (list.length === 0) {
          reject("no exercise is left after the limits");
          continue;
        }
        if (proposal || program) {
          reject("one proposal per turn");
          continue;
        }
        const { focus, planNote, title } = a.arguments;
        proposal = {
          ...(title ? { title } : {}),
          exercises: list,
          ...(focus !== undefined ? { focus: focus.trim().slice(0, 40) } : {}),
          ...(planNote !== undefined ? { planNote: planNote.slice(0, 400) } : {}),
          rev: row!.rev,
          openSessionId: row!.id,
        };
        art.push(...list.map((e) => e.name.trim()));
        results.push({ actionId: a.id, name: a.name, status: "drafted", detail: proposeDetail(list.length) });
        continue;
      }
    }
    if (!change.ok) {
      reject(change.reason);
      continue;
    }
    exercises = change.exercises;
    changed = true;
    results.push({ actionId: a.id, name: a.name, status: "applied", ...(detail ? { detail } : {}) });
  }

  if (changed && row) await ctx.db.patch(row._id, { exercises, ...(placeId !== undefined ? { placeId } : {}), rev: row.rev + 1, updatedAt: Date.now(), updatedBy: "coach" });
  if (art.length > 0) await requestExerciseArt(ctx, userId, [...new Set(art)].filter((x) => x.length > 0).slice(0, 12));
  return { results, notDone, ...(proposal ? { proposal } : {}), ...(program ? { program } : {}) };
}
