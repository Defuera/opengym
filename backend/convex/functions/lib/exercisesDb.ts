import type { Doc } from "../_generated/dataModel";
import type { MutationCtx, QueryCtx } from "../_generated/server";
import sources from "../model/data/exerciseSources.json";
import type { SourceExercise } from "../model/exerciseArt";
import { musclesFor } from "../model/rules/muscles";
import type { MadeExercise } from "../model/schema";
import { type LibraryExercise, visibleTo } from "../model/userExercises";

const CATALOGUE = new Map((sources.exercises as SourceExercise[]).map((e) => [e.id, e]));

/** The id of a catalogue exercise in the library. */
export const catalogueId = (sourceId: string): string => `cat:${sourceId}`;

type Reader = Pick<QueryCtx, "db">;

/** True when the id is a catalogue exercise of the public list ("cat:..."). */
export const isCatalogueId = (exerciseId: string): boolean => exerciseId.startsWith("cat:") && CATALOGUE.has(exerciseId.slice(4));

/** The public-list name of a catalogue id, or null. */
export const catalogueName = (exerciseId: string): string | null => (isCatalogueId(exerciseId) ? CATALOGUE.get(exerciseId.slice(4))!.name : null);

/** The library row of an id, only when this user may read it: a shared row, or a private row of this user. Another user's private row is null. */
export async function readableExercise(ctx: Reader, userId: string, exerciseId: string): Promise<Doc<"exercises"> | null> {
  const row = await ctx.db.query("exercises").withIndex("by_exerciseId", (q) => q.eq("exerciseId", exerciseId)).first();
  return row && visibleTo(userId, row) ? row : null;
}

export const toLibrary = (d: Doc<"exercises">): LibraryExercise => ({
  exerciseId: d.exerciseId, name: d.name, movement: d.movement, muscles: d.muscles, ...(d.equipment !== undefined ? { equipment: d.equipment } : {}),
  ...(d.measure ? { measure: d.measure } : {}), ...(d.sourceId !== undefined ? { sourceId: d.sourceId } : {}), origin: d.origin, ...(d.ownerUserId !== undefined ? { ownerUserId: d.ownerUserId } : {}), rev: d.rev,
});

/** The library rows of the given ids that this user may read, by id. */
export async function readableLibrary(ctx: Reader, userId: string, ids: (string | undefined)[]): Promise<Map<string, LibraryExercise>> {
  const out = new Map<string, LibraryExercise>();
  for (const id of new Set(ids.filter((x): x is string => x !== undefined))) {
    const row = await readableExercise(ctx, userId, id);
    if (row) out.set(id, toLibrary(row));
  }
  return out;
}

/** The shared library row of a catalogue exercise, made from the public list the first time anything links to it. null when the id is not in the list. */
export async function ensureCatalogue(ctx: MutationCtx, sourceId: string): Promise<Doc<"exercises"> | null> {
  const src = CATALOGUE.get(sourceId);
  if (!src) return null;
  const existing = await ctx.db.query("exercises").withIndex("by_exerciseId", (q) => q.eq("exerciseId", catalogueId(sourceId))).first();
  if (existing) return existing;
  const now = Date.now();
  const id = await ctx.db.insert("exercises", { exerciseId: catalogueId(sourceId), name: src.name, movement: "", muscles: src.muscles, equipment: src.equipment, sourceId, origin: "catalogue", rev: 1, createdAt: now, updatedAt: now });
  return (await ctx.db.get(id))!;
}

/** A catalogue exercise by its library id ("cat:..."), made when missing; any other id is read for this user. */
export async function exerciseForPick(ctx: MutationCtx, userId: string, exerciseId: string): Promise<Doc<"exercises"> | null> {
  const found = await readableExercise(ctx, userId, exerciseId);
  if (found) return found;
  return exerciseId.startsWith("cat:") ? ensureCatalogue(ctx, exerciseId.slice(4)) : null;
}

/** Makes a PRIVATE exercise for this person. Private always: promotion to the shared library is not built. */
export async function makePrivate(ctx: MutationCtx, userId: string, m: MadeExercise): Promise<Doc<"exercises">> {
  const now = Date.now();
  const muscles = m.muscles.length > 0 ? m.muscles : musclesFor(m.name).primary.map((x) => x.replace(/_/g, " "));
  const id = await ctx.db.insert("exercises", { exerciseId: `my:${crypto.randomUUID()}`, name: m.name, movement: m.movement, muscles, ...(m.equipment ? { equipment: m.equipment } : {}), origin: "made", ownerUserId: userId, rev: 1, createdAt: now, updatedAt: now });
  return (await ctx.db.get(id))!;
}

/** Edits a private exercise in place; `rev` goes up by one when name, movement, muscles or equipment change. Returns the row after. */
export async function editPrivate(ctx: MutationCtx, row: Doc<"exercises">, m: MadeExercise): Promise<Doc<"exercises">> {
  const muscles = m.muscles.length > 0 ? m.muscles : row.muscles;
  const equipment = m.equipment ?? row.equipment;
  const changed = row.name !== m.name || row.movement !== m.movement || row.equipment !== equipment || row.muscles.join("|") !== muscles.join("|");
  if (!changed) return row;
  await ctx.db.patch(row._id, { name: m.name, movement: m.movement, muscles, ...(equipment !== undefined ? { equipment } : {}), rev: row.rev + 1, updatedAt: Date.now() });
  return (await ctx.db.get(row._id))!;
}
