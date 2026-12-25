// host.fetch is granted because the manifest lists a network domain.
import type { FetchOptions, FetchResponse, JsonValue } from '@golpoaudio/plugin-sdk';

const API = 'https://api.example.org/v1';
const USER_AGENT = 'GolpoExample/1.0 (+https://example.org/contact)';

type Answer = { status: number; headers: { readonly [name: string]: string }; body: unknown };

// The helper pattern of the conformance plugin: one place sets the User-Agent and the JSON body.
export async function call(
  method: 'GET' | 'POST' | 'PUT',
  path: string,
  options: { token?: string | null; body?: JsonValue; headers?: Record<string, string> } = {},
): Promise<Answer> {
  const headers: Record<string, string> = { Accept: 'application/json', 'User-Agent': USER_AGENT };
  if (options.token) headers['Authorization'] = 'Bearer ' + options.token;
  if (options.headers) Object.assign(headers, options.headers);
  let body: string | undefined;
  if (options.body !== undefined) {
    headers['Content-Type'] = 'application/json';
    body = JSON.stringify(options.body);
  }
  const res = await host.fetch(API + path, {
    method,
    headers,
    ...(body === undefined ? {} : { body }),
  });
  let parsed: unknown = null;
  if (typeof res.body === 'string' && res.body.length > 0) {
    try {
      parsed = JSON.parse(res.body);
    } catch {
      parsed = null;
    }
  }
  host.log.debug(method + ' ' + path.split('?')[0], { status: res.status });
  return { status: res.status, headers: res.headers, body: parsed };
}

export async function overloads(): Promise<void> {
  const noOptions: FetchResponse<string> = await host.fetch(API + '/a');
  const nullOptions = await host.fetch(API + '/a', null);
  const text = await host.fetch(API + '/a', { responseType: 'text' });
  const textString: string = text.body;
  const parsed: FetchResponse<JsonValue> = await host.fetch(API + '/b', { responseType: 'json' });
  const json: JsonValue = parsed.body;
  const bytes = await host.fetch(API + '/c', { responseType: 'bytes', method: 'get' });
  const base64: string = bytes.body;
  const finalUrl: string = bytes.url;
  const type: string | undefined = bytes.headers['content-type'];
  const status: number = noOptions.status + nullOptions.status;
  host.log.info('fetched', { status, textString, json, base64, finalUrl, type: type ?? null });
}

export async function requests(token: string): Promise<void> {
  await host.fetch(API + '/books', {
    method: 'POST',
    headers: { 'User-Agent': 'My Plugin/2', Authorization: `Bearer ${token}`, 'Idempotency-Key': 'abc' },
    body: JSON.stringify({ method: 'credit' }),
  });
  await host.fetch(API + '/upload', { method: 'PUT', body: { base64: 'AAEC' }, responseType: 'json' });
  const options: FetchOptions = { method: 'DELETE', headers: {} };
  await host.fetch(API + '/x', options);
  for (const method of ['DELETE', 'GET', 'HEAD', 'OPTIONS', 'PATCH', 'POST', 'PUT'] as const) {
    await host.fetch(API + '/m', { method });
  }
}

export async function handleFailures(): Promise<number> {
  try {
    const res = await host.fetch('https://cdn.example.org/file');
    return res.status;
  } catch (e) {
    if (e instanceof host.PluginError && e.code === 'network' && e.reason === 'domain-not-allowed') {
      throw host.PluginError('network', 'The store is not reachable');
    }
    throw e;
  }
}
