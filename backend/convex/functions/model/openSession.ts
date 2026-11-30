/**
 * The open session (ADR-028): the session the person is doing now, before it is finished. The shape is the app's own (its local
 * storage shape), so the phone and the server hold the same thing. A set with `done: true` is a fact: only the app writes it.
 */
export interface OpenSet {
  reps?: number;
  kg?: number;
  max?: boolean;
  failed?: boolean;
  minutes?: number;
  distanceKm?: number;
  done: boolean;
  at?: number;
}

export interface OpenExercise {
  id: string;
  name: string;
  measure?: "time";
  sets: OpenSet[];
  fresh?: boolean;
  carry?: boolean;
  /** The plan note of the coach. */
  note?: string;
  /** What the person wrote about the exercise (ADR-029). */
  comment?: string;
  /** The photos of the comment (ADR-043): ids of the person's own files. */
  commentFileIds?: string[];
  /** The sets of the plan when the exercise entered the session (ADR-041). Absent: no plan. */
  planned?: PlannedSet[];
}

/** One planned set kept with the exercise (ADR-041). */
export type PlannedSet = { reps: number; kg: number; max: boolean } | { minutes: number; distanceKm?: number };

/** A planned exercise as an outside writer gives it: no id, no done flag. */
export interface PlannedExercise {
  name: string;
  measure?: "time";
  note?: string;
  sets: { reps?: number; kg?: number; max?: boolean; minutes?: number; distanceKm?: number }[];
}

export const OPEN_SESSION_MAX_EXERCISES = 40;
export const OPEN_SESSION_MAX_SETS = 30;

const key = (name: string) => name.trim().toLowerCase().replace(/\s+/g, " ");
/** The person's own work on an exercise: a done set or a comment (text or photos). An outside writer never touches it. */
export const hasDone = (e: OpenExercise) => e.sets.some((s) => s.done) || !!e.comment || (e.commentFileIds?.length ?? 0) > 0;

/** A short stamp of one exercise as it is now: equal stamps mean nothing in it changed. Keys are sorted, so the order of fields does not matter. */
export function exerciseStamp(e: OpenExercise): string {
  const sort = (x: unknown): unknown => (Array.isArray(x) ? x.map(sort) : x && typeof x === "object" ? Object.fromEntries(Object.entries(x as object).filter(([, v]) => v !== undefined).sort(([a], [b]) => (a < b ? -1 : 1)).map(([k, v]) => [k, sort(v)])) : x);
  return JSON.stringify(sort(e));
}

/** What the coach read of the open session: a stamp of each exercise and the place. A later app write only blocks an action that touches what changed. */
export interface SessionSeen {
  exercises: { id: string; stamp: string }[];
  placeId?: string;
}

/** A planned exercise in the open shape: no set done, sets cut to the cap. */
export function toOpenExercise(p: PlannedExercise, id: string): OpenExercise {
  const time = p.measure === "time";
  return {
    id,
    name: p.name.trim(),
    ...(time ? { measure: "time" as const } : {}),
    sets: p.sets.slice(0, OPEN_SESSION_MAX_SETS).map((s) =>
      time
        ? { minutes: s.minutes ?? 10, ...(s.distanceKm !== undefined ? { distanceKm: s.distanceKm } : {}), done: false }
        : { reps: s.reps ?? 0, kg: s.kg ?? 0, max: s.max ?? false, done: false },
    ),
    fresh: false,
    carry: false,
    ...(p.note ? { note: p.note } : {}),
    // The plan as it was when the exercise entered the session (ADR-041): the person edits `sets`, never this.
    planned: p.sets.slice(0, OPEN_SESSION_MAX_SETS).map((s): PlannedSet => (time ? { minutes: s.minutes ?? 10, ...(s.distanceKm !== undefined ? { distanceKm: s.distanceKm } : {}) } : { reps: s.reps ?? 0, kg: s.kg ?? 0, max: s.max ?? false })),
  };
}

/**
 * The exercises after an outside writer (the coach, the owner's tool) gives a new plan. Plain code keeps the facts:
 * an exercise with a done set or a comment of the person stays exactly as it is, in its place at the front; every other exercise is replaced by the plan.
 * A planned exercise with the name of a kept one is left out. `newId` makes the ids of the new exercises.
 */
export function mergePlan(current: OpenExercise[], planned: PlannedExercise[], newId: () => string): OpenExercise[] {
  const kept = current.filter(hasDone);
  const names = new Set(kept.map((e) => key(e.name)));
  const fresh: OpenExercise[] = [];
  for (const p of planned) {
    const k = key(p.name);
    if (!k || names.has(k) || p.sets.length === 0) continue;
    names.add(k);
    fresh.push(toOpenExercise(p, newId()));
  }
  return [...kept, ...fresh].slice(0, OPEN_SESSION_MAX_EXERCISES);
}

/** The result of a change of one exercise (ADR-032): the new list, or the reason it was refused. Nothing else changes. */
export type OneChange = { ok: true; exercises: OpenExercise[] } | { ok: false; reason: string };

const LOCKED = "the person has done a set of it or commented on it";

/** Why a planned exercise cannot go into the list (a name already there, no set), or null. `skipId` is the exercise it replaces. */
function plannedProblem(current: OpenExercise[], p: PlannedExercise, skipId?: string): string | null {
  if (!key(p.name)) return "the exercise has no name";
  if (p.sets.length === 0) return "the exercise has no set";
  if (current.some((e) => e.id !== skipId && key(e.name) === key(p.name))) return `"${p.name.trim()}" is in the session already`;
  return null;
}

const sameSet = (a: OpenSet, b: OpenSet) => a.reps === b.reps && a.kg === b.kg && a.minutes === b.minutes && a.distanceKm === b.distanceKm;

/** The coach may repeat the done sets first. Drops the leading coach sets that equal the done sets, in order, as far as they match. */
function dropRepeatedDone(done: OpenSet[], fresh: OpenSet[]): OpenSet[] {
  let n = 0;
  while (n < done.length && n < fresh.length && sameSet(done[n]!, fresh[n]!)) n++;
  return fresh.slice(n);
}

/**
 * Replaces ONE exercise, in its place, with a planned one. Every other exercise stays byte for byte.
 * An exercise with the person's work (a done set or a comment) keeps its id, name, measure, comment and every done set exactly as logged
 * (same values, same done flag, same position); the planned sets replace only the not-done sets, in order. Not-done slots beyond the plan are dropped, extra planned sets follow the last set.
 */
export function replaceOne(current: OpenExercise[], exerciseId: string, p: PlannedExercise, id: string): OneChange {
  const i = current.findIndex((e) => e.id === exerciseId);
  if (i < 0) return { ok: false, reason: "no such exercise in the open session" };
  const old = current[i]!;
  const problem = plannedProblem(current, p, exerciseId);
  if (problem) return { ok: false, reason: problem };
  const exercises = current.slice();
  if (!hasDone(old)) {
    exercises[i] = toOpenExercise(p, id);
    return { ok: true, exercises };
  }
  if (key(p.name) !== key(old.name) || (p.measure === "time") !== (old.measure === "time")) return { ok: false, reason: "the person has done a set of it or commented on it: only its not-done sets can change, not its name or kind" };
  const fresh = dropRepeatedDone(old.sets.filter((s) => s.done), toOpenExercise(p, id).sets);
  const sets: OpenSet[] = [];
  let next = 0;
  for (const s of old.sets) {
    if (s.done) sets.push(s);
    else if (next < fresh.length) sets.push(fresh[next++]!);
  }
  sets.push(...fresh.slice(next));
  exercises[i] = { ...old, sets: sets.slice(0, OPEN_SESSION_MAX_SETS), ...(p.note ? { note: p.note } : {}) };
  return { ok: true, exercises };
}

/** Adds ONE exercise after `afterId` (or at the end). */
export function addOne(current: OpenExercise[], p: PlannedExercise, id: string, afterId?: string): OneChange {
  if (current.length >= OPEN_SESSION_MAX_EXERCISES) return { ok: false, reason: `the session has ${OPEN_SESSION_MAX_EXERCISES} exercises already` };
  const problem = plannedProblem(current, p);
  if (problem) return { ok: false, reason: problem };
  const at = afterId === undefined ? current.length : current.findIndex((e) => e.id === afterId) + 1;
  if (at === 0) return { ok: false, reason: "no such exercise to add after" };
  return { ok: true, exercises: [...current.slice(0, at), toOpenExercise(p, id), ...current.slice(at)] };
}

/** Removes ONE exercise. The person's work is never removed. */
export function removeOne(current: OpenExercise[], exerciseId: string): OneChange {
  const e = current.find((x) => x.id === exerciseId);
  if (!e) return { ok: false, reason: "no such exercise in the open session" };
  if (hasDone(e)) return { ok: false, reason: LOCKED };
  return { ok: true, exercises: current.filter((x) => x.id !== exerciseId) };
}

/** One exercise the person reported as done (an approved log draft): the sets as the person gave them. */
export interface ReportedExercise {
  name: string;
  measure?: string;
  sets: { reps?: number; kg?: number; max?: boolean; minutes?: number; distanceKm?: number }[];
}

/** Two sets are the same work: same minutes for a time exercise, else same reps and kg (matches the ADR-045 addendum). */
const sameWork = (a: OpenSet, b: OpenSet, time: boolean) => (time ? a.minutes === b.minutes : a.reps === b.reps && a.kg === b.kg);

/**
 * Multiset match of the done sets against the reported ones. When every done set has its own equal reported set, returns the reported
 * list in its order, with the done set (its `at`, `max`, `failed`) in place of each matched reported set, and how many reported sets were new.
 * Otherwise null.
 */
function matchDone(done: OpenSet[], reported: OpenSet[], time: boolean): { sets: OpenSet[]; added: number } | null {
  const left = done.slice();
  const sets: OpenSet[] = [];
  let added = 0;
  for (const r of reported) {
    const j = left.findIndex((d) => sameWork(d, r, time));
    if (j >= 0) sets.push(left.splice(j, 1)[0]!);
    else (sets.push(r), added++);
  }
  return left.length === 0 ? { sets, added } : null;
}

/**
 * Writes what the person reported (and approved) into the open session as DONE sets, stamped `now` (ADR-045). Plain code, one pass.
 * An exercise is matched by name (the same `key` as everywhere here). Its sets already done stay exactly as they are; the reported sets
 * fill its not-done slots in order, the rest follow the last set; a not-done slot the report does not reach stays planned. An exercise that
 * is not in the session is added with its sets done. An exercise reported with no sets changes nothing. Sets are cut to the caps.
 * Repeat rule (ADR-045 addendum): when every done set of the exercise appears in the reported list (multiset match by reps and kg, or by minutes), the reported list is the
 * full list of its done sets: it replaces them in the reported order, a matched set stays as it is (same `at`), and no set is added twice. Otherwise the reported sets are added as above.
 */
export function reportDone(current: OpenExercise[], reported: ReportedExercise[], newId: () => string, now: number): OpenExercise[] {
  let list = current.slice();
  for (const r of reported) {
    const time = r.measure === "time";
    const fresh: OpenSet[] = r.sets.map((s) => (time ? { minutes: s.minutes ?? 0, ...(s.distanceKm !== undefined ? { distanceKm: s.distanceKm } : {}), done: true, at: now } : { reps: s.reps ?? 0, kg: s.kg ?? 0, max: s.max ?? false, done: true, at: now }));
    if (fresh.length === 0 || !key(r.name)) continue;
    const i = list.findIndex((e) => key(e.name) === key(r.name));
    if (i < 0) {
      if (list.length >= OPEN_SESSION_MAX_EXERCISES) continue;
      list = [...list, { id: newId(), name: r.name.trim(), ...(time ? { measure: "time" as const } : {}), sets: fresh.slice(0, OPEN_SESSION_MAX_SETS), fresh: false, carry: false }];
      continue;
    }
    const old = list[i]!;
    const doneSets = old.sets.filter((s) => s.done);
    const match = doneSets.length > 0 ? matchDone(doneSets, fresh, time) : null;
    if (match) {
      // Every done set is in the report: the report is the full list of the done sets, in the reported order. A done set keeps its own values and `at`.
      // The new sets fill the not-done slots as before: the first not-done slots are used up, one for each new set.
      const planned = old.sets.filter((s) => !s.done).slice(match.added);
      list[i] = { ...old, sets: [...match.sets, ...planned].slice(0, OPEN_SESSION_MAX_SETS) };
      continue;
    }
    const sets: OpenSet[] = [];
    let next = 0;
    for (const s of old.sets) sets.push(s.done || next >= fresh.length ? s : fresh[next++]!);
    sets.push(...fresh.slice(next));
    list[i] = { ...old, sets: sets.slice(0, OPEN_SESSION_MAX_SETS) };
  }
  return list;
}

/** The fields an outside writer's whole new plan sets (jobs/openSession:replacePlan and the coach's rebuild). Focus cut to 40, the note to 400. */
export function rebuiltPlan(current: OpenExercise[], planned: PlannedExercise[], newId: () => string, focus?: string, planNote?: string) {
  return {
    exercises: mergePlan(current, planned, newId),
    ...(focus !== undefined ? { focus: focus.trim().slice(0, 40) } : {}),
    ...(planNote !== undefined ? { planNote: planNote.slice(0, 400) } : {}),
  };
}
