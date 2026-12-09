import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { api } from "../functions/_generated/api";
import { TOKEN, pushSession, setup, settle, type T } from "./helpers";
import { TOKEN_B, setupTwo } from "./multiUser";

/** ADR-043 addendum 2026-12-09: the start request and the log by text take the person's own files (`fileIds`). */
let t: T;
const NOW = Date.UTC(2026, 10, 18, 15, 30);
beforeEach(() => {
  vi.useFakeTimers();
  vi.setSystemTime(NOW);
  t = setupTwo();
});
afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllEnvs();
  vi.unstubAllGlobals();
});

async function addFile(token: string, fileId: string, mime = "image/png", name = `${fileId}.png`) {
  const storageId = await t.run((c) => c.storage.store(new Blob([new Uint8Array([1, 2, 3])], { type: mime })));
  await t.mutation(api.commands.files.register, { token, fileId, storageId, name, mime, size: 3 });
}
const start = (requestId: string, extra: object = {}) => t.mutation(api.commands.start.request, { token: TOKEN, requestId, name: "Home", ...extra });
const logText = (extra: object = {}) => t.mutation(api.commands.sessions.logText, { token: TOKEN, sessionId: "l1", type: "Run", text: "45 min, 8 km", at: NOW, ...extra });
const row = (requestId: string) => t.run((c) => c.db.query("startRequests").withIndex("by_user_and_requestId", (q) => q.eq("userId", "owner").eq("requestId", requestId)).unique());

/** Stubs the OpenAI endpoint: every request body is kept; the answer is for build_session or parse_log. */
function stubWithBodies() {
  const bodies: any[] = []; // eslint-disable-line @typescript-eslint/no-explicit-any
  vi.stubEnv("AI_PROVIDER", "openai");
  vi.stubEnv("OPENAI_API_KEY", "k");
  vi.stubEnv("OPENAI_MODEL", "m");
  vi.stubGlobal("fetch", async (_u: string, init: RequestInit) => {
    const b = JSON.parse(init.body as string);
    bodies.push(b);
    const system: string = b.messages[0].content;
    const content = system.includes("JOB: build_session")
      ? JSON.stringify({ kind: "gym", type: "Home", plan: { rationale: "r", exercises: [{ name: "Push-up", sets: [{ reps: 10, kg: 0, max: false }] }] } })
      : "{}";
    return new Response(JSON.stringify({ choices: [{ message: { content } }] }), { status: 200 });
  });
  return bodies;
}
const job = (bodies: any[], name: string) => bodies.find((b) => b.messages[0].content.includes(`JOB: ${name}`)); // eslint-disable-line @typescript-eslint/no-explicit-any

describe("commands/start:request fileIds", () => {
  it("stores the files and sends the images to the build_session job", async () => {
    const bodies = stubWithBodies();
    await addFile(TOKEN, "p1");
    await start("r1", { text: "my knee hurts", fileIds: ["p1"] });
    expect((await row("r1"))!.fileIds).toEqual(["p1"]);
    await settle(t);
    const b = job(bodies, "build_session");
    expect(JSON.stringify(b.messages.at(-1).content)).toContain("data:image/png;base64,AQID");
  });

  it("sends the text of a document file in the job input", async () => {
    const bodies = stubWithBodies();
    const storageId = await t.run((c) => c.storage.store(new Blob(["Day A: squat 5x5"], { type: "text/plain" })));
    await t.mutation(api.commands.files.register, { token: TOKEN, fileId: "d1", storageId, name: "plan.txt", mime: "text/plain", size: 16 });
    await start("r1", { fileIds: ["d1"] });
    await settle(t);
    expect(JSON.stringify(job(bodies, "build_session").messages.at(-1).content)).toContain("Day A: squat 5x5");
  });

  it("no fileIds: nothing is stored and no image is sent", async () => {
    const bodies = stubWithBodies();
    await start("r1");
    expect(await row("r1")).not.toHaveProperty("fileIds");
    await settle(t);
    expect(JSON.stringify(job(bodies, "build_session").messages.at(-1).content)).not.toContain("data:image");
  });

  it("rejects an unknown file, a file of another user, a voice recording and more than 10 files", async () => {
    await addFile(TOKEN_B, "theirs");
    await addFile(TOKEN, "voice", "audio/mp4", "v.m4a");
    await expect(start("r1", { fileIds: ["ghost"] })).rejects.toThrow(/file not found/);
    await expect(start("r2", { fileIds: ["theirs"] })).rejects.toThrow(/file not found/);
    await expect(start("r3", { fileIds: ["voice"] })).rejects.toThrow(/voice recording/);
    await expect(start("r4", { fileIds: Array.from({ length: 11 }, (_, i) => `f${i}`) })).rejects.toThrow(/at most 10/);
    expect(await row("r1")).toBeNull();
    expect(await row("r2")).toBeNull();
  });

  it("a rebuild keeps the files of the request it rebuilds and adds the new ones", async () => {
    stubWithBodies();
    await addFile(TOKEN, "p1");
    await addFile(TOKEN, "p2");
    await start("r1", { fileIds: ["p1"] });
    await settle(t);
    await t.mutation(api.commands.start.request, { token: TOKEN, requestId: "r2", feedback: "shorter", previousRequestId: "r1", fileIds: ["p2"] });
    expect((await row("r2"))!.fileIds).toEqual(["p1", "p2"]);
    await expect(t.mutation(api.commands.start.request, { token: TOKEN, requestId: "r3", feedback: "x", previousRequestId: "r1", fileIds: ["theirs"] })).rejects.toThrow(/file not found/);
    await settle(t);
  });
});

describe("commands/sessions:logText fileIds", () => {
  it("sends the photos to the parse_log job; the text is still stored word for word", async () => {
    const bodies = stubWithBodies();
    await addFile(TOKEN, "p1");
    await logText({ fileIds: ["p1"] });
    await settle(t);
    const b = job(bodies, "parse_log");
    expect(JSON.stringify(b.messages.at(-1).content)).toContain("data:image/png;base64,AQID");
    expect((await t.query(api.queries.sessions.recent, { token: TOKEN }))[0]).toMatchObject({ note: "45 min, 8 km" });
  });

  it("rejects an unknown file and a file of another user, and makes no session", async () => {
    await addFile(TOKEN_B, "theirs");
    await expect(logText({ fileIds: ["ghost"] })).rejects.toThrow(/file not found/);
    await expect(logText({ fileIds: ["theirs"] })).rejects.toThrow(/file not found/);
    expect(await t.query(api.queries.sessions.recent, { token: TOKEN })).toHaveLength(0);
  });

  it("without fileIds it works as before (an old app build)", async () => {
    await logText();
    expect(await t.query(api.queries.sessions.recent, { token: TOKEN })).toHaveLength(1);
    await settle(t);
  });
});

void pushSession;
void setup;
