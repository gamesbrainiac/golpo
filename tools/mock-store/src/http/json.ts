import type { IncomingMessage, ServerResponse } from 'node:http';
import { HttpError } from './errors.ts';

export const DEFAULT_MAX_BODY_BYTES = 1024 * 1024;

/** Reads the whole request body, refusing with 413 as soon as it exceeds `limit` bytes. */
export async function readBody(req: IncomingMessage, limit: number): Promise<Buffer> {
  const declared = req.headers['content-length'];
  if (declared !== undefined && Number(declared) > limit) {
    throw new HttpError(413, 'payload-too-large', `the request body may not exceed ${limit} bytes`);
  }
  const chunks: Buffer[] = [];
  let size = 0;
  for await (const chunk of req) {
    const buf = chunk as Buffer;
    size += buf.length;
    if (size > limit) {
      throw new HttpError(413, 'payload-too-large', `the request body may not exceed ${limit} bytes`);
    }
    chunks.push(buf);
  }
  return Buffer.concat(chunks);
}

/** Strict JSON object body: needs `content-type: application/json`, valid JSON and an object at the top. */
export async function readJsonObject(
  req: IncomingMessage,
  limit: number,
  options: { rejectDuplicateKeys?: boolean } = {},
): Promise<Record<string, unknown>> {
  const type = (req.headers['content-type'] ?? '').split(';')[0]?.trim().toLowerCase();
  if (type !== 'application/json') {
    throw new HttpError(415, 'unsupported-media-type', 'the body must be application/json');
  }
  const body = await readBody(req, limit);
  let value: unknown;
  try {
    value = JSON.parse(body.toString('utf8'));
  } catch {
    throw new HttpError(400, 'invalid-json', 'the body is not valid JSON');
  }
  if (typeof value !== 'object' || value === null || Array.isArray(value)) {
    throw new HttpError(400, 'invalid-json', 'the body must be a JSON object');
  }
  if (options.rejectDuplicateKeys) {
    const seen = new Set<string>();
    for (const key of topLevelKeys(body.toString('utf8'))) {
      if (seen.has(key)) throw new HttpError(400, 'duplicate-field', `the field ${JSON.stringify(key)} appears twice`);
      seen.add(key);
    }
  }
  return value as Record<string, unknown>;
}

/** Member names of the top-level object of text that already parsed as JSON (JSON.parse keeps only the last duplicate). */
function topLevelKeys(text: string): string[] {
  const keys: string[] = [];
  let depth = 0;
  for (let i = 0; i < text.length; i++) {
    const c = text[i];
    if (c === '{' || c === '[') depth++;
    else if (c === '}' || c === ']') depth--;
    else if (c === '"') {
      let j = i + 1;
      while (text[j] !== '"') j += text[j] === '\\' ? 2 : 1;
      let k = j + 1;
      while (/\s/.test(text[k] ?? '')) k++;
      if (depth === 1 && text[k] === ':') keys.push(JSON.parse(text.slice(i, j + 1)) as string);
      i = j;
    }
  }
  return keys;
}

export function sendJson(
  res: ServerResponse,
  status: number,
  body: unknown,
  headers: Readonly<Record<string, string>> = {},
): void {
  const payload = Buffer.from(JSON.stringify(body), 'utf8');
  res.writeHead(status, {
    'content-type': 'application/json; charset=utf-8',
    'content-length': payload.length,
    'cache-control': 'no-store',
    ...headers,
  });
  res.end(payload);
}
