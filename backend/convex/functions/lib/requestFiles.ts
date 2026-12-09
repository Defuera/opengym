import { ConvexError } from "convex/values";
import type { Doc } from "../_generated/dataModel";
import type { ActionCtx, DatabaseReader } from "../_generated/server";
import type { ImageInput } from "../model/ai/provider";
import { attachmentsForPrompt } from "../model/attachedFiles";
import { fileByFileId, loadAttachment, type FileDoc } from "./files";

/** The most files one free-words request (start, rebuild, log by text) takes (ADR-043 addendum 2026-12-09). */
export const MAX_REQUEST_FILES = 10;

type Reader = { db: DatabaseReader };

const toFileDoc = (f: Doc<"files">): FileDoc => ({ fileId: f.fileId, storageId: f.storageId, name: f.name, mime: f.mime, size: f.size, kind: f.kind, createdAt: f.createdAt });

/**
 * Checks the optional `fileIds` of a request: at most MAX_REQUEST_FILES, no repeats, every id one of the person's own files, none a voice recording.
 * Looked up through the person's own file rows, so an id of another user is "not found". Returns the ids (repeats dropped), or undefined when none were given.
 */
export async function checkedRequestFileIds(ctx: Reader, userId: string, fileIds: string[] | undefined): Promise<string[] | undefined> {
  if (fileIds === undefined || fileIds.length === 0) return undefined;
  const ids = [...new Set(fileIds)];
  if (ids.length > MAX_REQUEST_FILES) throw new ConvexError(`fileIds: at most ${MAX_REQUEST_FILES} files`);
  for (const id of ids) {
    if (id.length < 1 || id.length > 100) throw new ConvexError("fileIds: each id must be 1 to 100 characters");
    const f = await fileByFileId(ctx, userId, id);
    if (!f) throw new ConvexError(`file not found: ${id}`);
    if (f.kind === "audio") throw new ConvexError("fileIds: a voice recording is not a file of a request");
  }
  return ids;
}

/** The file rows of a request, for its job input query. A file that is gone is left out. */
export async function requestFileDocs(ctx: Reader, userId: string, fileIds: string[] | undefined): Promise<FileDoc[]> {
  const out: FileDoc[] = [];
  for (const id of fileIds ?? []) {
    const f = await fileByFileId(ctx, userId, id);
    if (f && f.kind !== "audio") out.push(toFileDoc(f));
  }
  return out;
}

/** What a job prompt needs of the files of a request: the images (only when the provider takes them) and the text of the other files. Read in an action. */
export async function loadRequestFiles(ctx: ActionCtx, files: FileDoc[], supportsImages: boolean): Promise<{ images: ImageInput[]; attachedFiles: { name: string; text: string }[] }> {
  const loaded = [];
  for (const f of files) {
    const a = await loadAttachment(ctx, f, supportsImages);
    if (a) loaded.push(a);
  }
  const { images, attachedFiles } = attachmentsForPrompt(loaded, supportsImages);
  return { images, attachedFiles };
}
