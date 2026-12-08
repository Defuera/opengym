import { nameKey } from "./userExercises";

/**
 * The person renamed one of their exercises (ADR-051): every entry whose name key is one of `oldKeys` takes `newName`; only `name` changes.
 * Pure. Returns the same array when nothing matches, so the caller can tell that nothing changed. An entry whose key is already the new key is left as it is.
 */
export function renameEntries<T extends { name: string }>(list: T[], oldKeys: ReadonlySet<string>, newName: string): { list: T[]; changed: boolean } {
  const newKey = nameKey(newName);
  let changed = false;
  const out = list.map((e) => {
    const k = nameKey(e.name);
    if (k === newKey || !oldKeys.has(k)) return e;
    changed = true;
    return { ...e, name: newName };
  });
  return changed ? { list: out, changed } : { list, changed };
}
