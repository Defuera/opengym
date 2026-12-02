import type { Usage, UsageHook } from "./usage";

export type { Usage, UsageHook };

export interface ChatMessage {
  role: "user" | "assistant";
  content: string;
}

export interface ImageInput {
  mime: string;
  /** base64, no data: prefix */
  base64: string;
}

export interface CompleteRequest extends UsageHook {
  system: string;
  messages: ChatMessage[];
  /** Attached to the last user message. */
  images?: ImageInput[];
  json: boolean;
  maxTokens: number;
  /** How much hidden reasoning the model does before it answers. A provider that has no such setting ignores it. */
  effort?: "low" | "medium" | "high";
  /** Overrides the provider's default per-call timeout. */
  timeoutMs?: number;
}

export interface AiProvider {
  readonly name: string;
  readonly supportsImages: boolean;
  /** Id of the chat model, when the provider knows it (the model the call is billed for). */
  readonly model?: string;
  /** Returns the reply. The usage the answer reports goes to `req.onUsage` (also when the reply is then found empty). */
  complete(req: CompleteRequest): Promise<string>;
  /** Ids of the text/chat models the provider offers (see modelList.ts). Throws ProviderError on a failed request. */
  listModels(): Promise<string[]>;
  /** Speech to text. Absent on a provider that cannot do it. Throws ProviderError on a failed request. Returns the text as the provider gave it. */
  transcribe?(bytes: Uint8Array, mime: string, filename: string, opts?: UsageHook): Promise<string>;
  /** Id of the speech-to-text model, when the provider has `transcribe`. */
  readonly transcribeModel?: string;
  /** Image generation. Absent on a provider that cannot do it. With photos it redraws them (edit); without it draws from the prompt. Throws ProviderError on a failed request. Returns PNG bytes. */
  image?(prompt: string, photos: { bytes: Uint8Array; mime: string }[], opts?: UsageHook): Promise<Uint8Array>;
  /** Id of the image model, when the provider has `image`. */
  readonly imageModel?: string;
}

export interface HttpProviderOptions {
  apiKey: string;
  model: string;
  baseUrl?: string;
  timeoutMs?: number;
  fetch?: typeof fetch;
  /** Model for speech to text (OpenAI only). */
  transcribeModel?: string;
  /** Model for image generation (OpenAI only). */
  imageModel?: string;
}

export class ProviderError extends Error {}

/** POST JSON with a timeout; throws ProviderError on non-2xx or timeout. */
export function postJson(f: typeof fetch, url: string, headers: Record<string, string>, body: unknown, timeoutMs: number): Promise<unknown> {
  return requestJson(f, url, "POST", headers, timeoutMs, body);
}

/** POST a multipart form with a timeout and read JSON back. The content-type (with its boundary) is set by fetch. */
export function postForm(f: typeof fetch, url: string, headers: Record<string, string>, form: FormData, timeoutMs: number): Promise<unknown> {
  return requestJson(f, url, "POST", headers, timeoutMs, form);
}

/** GET JSON with a timeout; throws ProviderError on non-2xx or timeout. */
export function getJson(f: typeof fetch, url: string, headers: Record<string, string>, timeoutMs: number): Promise<unknown> {
  return requestJson(f, url, "GET", headers, timeoutMs);
}

async function requestJson(f: typeof fetch, url: string, method: "GET" | "POST", headers: Record<string, string>, timeoutMs: number, body?: unknown): Promise<unknown> {
  const isForm = typeof FormData !== "undefined" && body instanceof FormData;
  let res: Response;
  // AbortSignal.timeout is not guaranteed in the Convex runtime, so use a plain timer.
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    res = await f(url, {
      method,
      headers: isForm ? headers : { "content-type": "application/json", ...headers },
      ...(method === "POST" ? { body: isForm ? (body as FormData) : JSON.stringify(body) } : {}),
      signal: controller.signal,
    });
  } catch (e) {
    clearTimeout(timer);
    const err = e as Error;
    if (err.name === "TimeoutError" || err.name === "AbortError") {
      throw new ProviderError(`request timed out after ${timeoutMs} ms`);
    }
    throw new ProviderError(`request failed: ${err.message}`);
  }
  let text: string;
  try {
    text = await res.text();
  } catch (e) {
    throw new ProviderError(`request failed: ${(e as Error).message}`);
  } finally {
    clearTimeout(timer);
  }
  if (!res.ok) throw new ProviderError(`HTTP ${res.status}: ${text.slice(0, 300)}`);
  try {
    return JSON.parse(text);
  } catch {
    throw new ProviderError("response was not JSON");
  }
}
