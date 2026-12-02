/** My exercises (pure code, no Convex imports): the key and the id of an exercise, and the resolver from a logged name to the library (ADR-048). */
import { ART_NAME_MAX, artKey, norm } from "./exerciseArt";

/** The row of one exercise a person does, as the resolver reads it. */
export interface UserExerciseRow {
  userExerciseId: string;
  myName: string;
  nameKeys: string[];
  exerciseId?: string;
  understanding: "ai" | "person";
  myNote?: string;
  mergedInto?: string;
  adopted?: string[];
  archivedAt?: number;
}

/** A library exercise, as the resolver reads it. `ownerUserId` set = private to that person. */
export interface LibraryExercise {
  exerciseId: string;
  name: string;
  movement: string;
  muscles: string[];
  equipment?: string;
  measure?: "time";
  sourceId?: string;
  origin: "catalogue" | "made";
  ownerUserId?: string;
  rev: number;
}

/** The key of a name: exactly `artKey`. Nothing merges by itself; near-equal names are only suggested (`possiblySame`). */
export const nameKey = artKey;
export { ART_NAME_MAX };

const fnv = (s: string, seed: number): string => {
  let h = seed >>> 0;
  for (let i = 0; i < s.length; i++) {
    h ^= s.charCodeAt(i);
    h = Math.imul(h, 16777619) >>> 0;
  }
  return h.toString(16).padStart(8, "0");
};

/** The id of the row first made for a name key: "ux:" and 16 hex characters of two FNV-1a hashes. The same key always gives the same id, so two phones that make the same new name make the same row. */
export const userExerciseIdFor = (key: string): string => `ux:${fnv(key, 0x811c9dc5)}${fnv(key, 0x01000193 ^ 0x9e3779b9)}`;

/** A person's library exercise is readable by that person only when it is shared or theirs. */
export const visibleTo = (userId: string, e: Pick<LibraryExercise, "ownerUserId">): boolean => e.ownerUserId === undefined || e.ownerUserId === userId;

/** The row an id points to, after following `mergedInto` (one hop is the rule; the loop stops a broken chain). null when the id is unknown. */
export function followMerge(rows: Map<string, UserExerciseRow>, id: string): UserExerciseRow | null {
  let row = rows.get(id) ?? null;
  for (let hops = 0; row?.mergedInto !== undefined && hops < 4; hops++) row = rows.get(row.mergedInto) ?? row;
  return row;
}

export type ResolveState = "resolved" | "merged" | "archived" | "unknown";

export interface Resolved {
  state: ResolveState;
  /** The live row that holds the key (before a merge is followed). */
  holder: UserExerciseRow | null;
  /** The row the name stands for after a merge is followed. */
  row: UserExerciseRow | null;
  /** The library exercise of `row`, when it has one the person may read. */
  exercise: LibraryExercise | null;
}

/**
 * Resolver: a logged name -> the person's exercise -> the library exercise. A key is held by one LIVE (not archived) row; a live holder wins over an
 * archived one. `merged`: the holder was merged into another row, `row` is that row. `archived`: only an archived row holds the key. `unknown`: no row.
 * A library exercise of another user is never returned.
 */
export function resolveName(name: string, rows: UserExerciseRow[], library: Map<string, LibraryExercise>, userId: string): Resolved {
  const key = nameKey(name);
  const holders = key ? rows.filter((r) => r.nameKeys.includes(key)) : [];
  const live = holders.find((r) => r.archivedAt === undefined);
  const holder = live ?? holders[0] ?? null;
  if (!holder) return { state: "unknown", holder: null, row: null, exercise: null };
  if (!live) return { state: "archived", holder, row: null, exercise: null };
  const row = followMerge(new Map(rows.map((r) => [r.userExerciseId, r])), holder.userExerciseId);
  const ex = row?.exerciseId !== undefined ? library.get(row.exerciseId) ?? null : null;
  return { state: row && row.userExerciseId !== holder.userExerciseId ? "merged" : "resolved", holder, row, exercise: ex && visibleTo(userId, ex) ? ex : null };
}

/** Per resolved row: how many times it was logged (a session exercise with sets) and the day of the last one. Keys with no row are left out. */
export function usageOf(rows: UserExerciseRow[], sessions: { endedAt: number; exercises: { name: string; sets: unknown[] }[] }[]): Map<string, { times: number; last: number }> {
  const byId = new Map(rows.map((r) => [r.userExerciseId, r]));
  const byKey = new Map<string, string>();
  for (const r of rows) if (r.archivedAt === undefined) for (const k of r.nameKeys) if (!byKey.has(k)) byKey.set(k, r.userExerciseId);
  const out = new Map<string, { times: number; last: number }>();
  for (const s of sessions) {
    for (const e of s.exercises) {
      if (e.sets.length === 0) continue;
      const holder = byKey.get(nameKey(e.name));
      const row = holder ? followMerge(byId, holder) : null;
      if (!row) continue;
      const u = out.get(row.userExerciseId) ?? { times: 0, last: 0 };
      out.set(row.userExerciseId, { times: u.times + 1, last: Math.max(u.last, s.endedAt) });
    }
  }
  return out;
}

/** For each live, not merged row: the other live rows whose folded name is the same ("Leg Press" and "leg presses"). A suggestion only. */
export function possiblySame(rows: UserExerciseRow[]): Map<string, string[]> {
  const live = rows.filter((r) => r.archivedAt === undefined && r.mergedInto === undefined);
  const folds = live.map((r) => ({ id: r.userExerciseId, set: new Set([r.myName, ...r.nameKeys].map(norm).filter(Boolean)) }));
  const out = new Map<string, string[]>();
  for (const a of folds) out.set(a.id, folds.filter((b) => b.id !== a.id && [...a.set].some((f) => b.set.has(f))).map((b) => b.id));
  return out;
}

/** What the coach knows about an exercise the person logs, by logged name key: the person's name, the library movement and the person's own words. */
export interface KnownInfo {
  myName: string;
  movement?: string;
  myNote?: string;
}

/**
 * The facts the coach gets for each logged name (ADR-048): `myName`, `movement` of the understanding (when it has one), `myNote`. Keyed by name key; a merged row
 * gives its target's facts; an archived row gives none. Facts only: the coach reasons from them.
 */
export function knownLookup(rows: UserExerciseRow[], library: Map<string, LibraryExercise>, userId: string): Map<string, KnownInfo> {
  const out = new Map<string, KnownInfo>();
  const byId = new Map(rows.map((r) => [r.userExerciseId, r]));
  for (const r of rows) {
    if (r.archivedAt !== undefined) continue;
    const target = followMerge(byId, r.userExerciseId);
    if (!target || target.archivedAt !== undefined) continue;
    const ex = target.exerciseId !== undefined ? library.get(target.exerciseId) : undefined;
    const info: KnownInfo = { myName: target.myName, ...(ex && visibleTo(userId, ex) && ex.movement ? { movement: ex.movement } : {}), ...(target.myNote ? { myNote: target.myNote } : {}) };
    for (const k of r.nameKeys) if (!out.has(k)) out.set(k, info);
  }
  return out;
}
