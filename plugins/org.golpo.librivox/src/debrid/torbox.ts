// The TorBox provider (design D3, D5, D7; task 4.5). API reference: https://api-docs.torbox.app (OpenAPI at
// https://api.torbox.app/openapi.json) and the live probes of 2026-12-23 and DBR-405.
//
// Where the key goes: `Authorization: Bearer <key>` on every call except `requestdl/batch`, which TorBox accepts only
// with `token=<key>` in the query. Every request goes to `api.torbox.app`; the route's context refuses the key anywhere
// else. Nothing here logs, caches or puts a URL, a body, an account detail or the key into an error message: every
// message below is a fixed phrase.
import type { FetchResponse, JsonValue } from '@golpoaudio/plugin-sdk/host';
import { type DebridProvider, type PreparingStage, PROVIDER_LABEL, type ProviderContext, type ProviderFactory, type ProviderFile, type Torrent, type TransferStatus } from './provider.js';
import { logAnswer } from './diagnostics.js';
import { base64ToBytes } from './torrent.js';

const API = 'https://api.torbox.app/v1/api/torrents';
const HOST = 'api.torbox.app';
const LABEL = PROVIDER_LABEL.torbox;
const DEFAULT_RETRY_SECONDS = 30;
const MAX_RETRY_SECONDS = 3600;
const BOUNDARY = '----GolpoTorBoxBoundary7d2f9a41c3';

type Json = Record<string, unknown>;
const isRecord = (v: unknown): v is Json => typeof v === 'object' && v !== null && !Array.isArray(v);

// TorBox error codes (OpenAPI) by what they mean for the listener. The code wins over the HTTP status: TorBox answers
// its plan and slot limits with 429.
const BAD_KEY = new Set(['BAD_TOKEN', 'NO_AUTH']);
const NOT_ENTITLED: Record<string, string> = {
  PLAN_RESTRICTED_FEATURE: "TorBox's plan does not include API use",
  ACTIVE_LIMIT: "TorBox's download slots for this plan are all in use",
  MONTHLY_LIMIT: "TorBox's monthly limit for this plan is used up",
  COOLDOWN_LIMIT: "TorBox's cooldown limit for this plan is reached",
  DAILY_BANDWIDTH_LIMIT_EXCEEDED: "TorBox's daily bandwidth limit is used up",
  DOWNLOAD_TOO_LARGE: "This recording is larger than TorBox's plan allows",
  ITEM_NOT_ALLOWED: 'TorBox does not allow this item',
};

function retrySeconds(header: string | undefined): number {
  const value = (header ?? '').trim();
  if (!/^\d{1,9}$/.test(value)) return DEFAULT_RETRY_SECONDS;
  return Math.min(Math.max(Number(value), 1), MAX_RETRY_SECONDS);
}

const codeOf = (res: FetchResponse<JsonValue>): string => (isRecord(res.body) && typeof res.body['error'] === 'string' ? res.body['error'] : '');

/** Throws the host error for an answer that is not a success; returns for a good one. */
function check(res: FetchResponse<JsonValue>): void {
  const code = codeOf(res);
  const failed = res.status >= 400 || (isRecord(res.body) && res.body['success'] === false);
  if (!failed) return;
  logAnswer('torbox', res.status, code);
  if (res.status === 401 || BAD_KEY.has(code)) throw new host.PluginError('auth-required', `${LABEL} did not accept the API key`);
  const reason = NOT_ENTITLED[code];
  if (reason !== undefined) throw new host.PluginError('not-entitled', reason);
  if (res.status === 429 || code === 'RATE_LIMIT_EXCEEDED') {
    throw new host.PluginError('rate-limited', `${LABEL} is limiting requests`, { retryAfterSeconds: retrySeconds(res.headers['retry-after']) });
  }
  if (res.status === 403 && code !== 'AUTH_ERROR' && code !== 'AUTH_UNAVAILABLE') throw new host.PluginError('not-entitled', `${LABEL} refused this request for the account`);
  throw new host.PluginError('network', `${LABEL} answered ${res.status >= 400 ? res.status : 'with an error'}`);
}

const wrong = (): Error => new host.PluginError('network', `${LABEL} sent an answer the plugin cannot read`);

function dataOf(res: FetchResponse<JsonValue>): unknown {
  check(res);
  if (!isRecord(res.body) || res.body['success'] !== true) {
    logAnswer('torbox', res.status, undefined, 'the provider answer could not be read');
    throw wrong();
  }
  return res.body['data'];
}

const bytesToBase64 = (bytes: Uint8Array): string => {
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  let out = '';
  for (let i = 0; i < bytes.length; i += 3) {
    const a = bytes[i] as number;
    const b = bytes[i + 1];
    const c = bytes[i + 2];
    const n = (a << 16) | ((b ?? 0) << 8) | (c ?? 0);
    out += alphabet[(n >> 18) & 63] + alphabet[(n >> 12) & 63] + (b === undefined ? '=' : alphabet[(n >> 6) & 63]) + (c === undefined ? '=' : alphabet[n & 63]);
  }
  return out;
};

const ascii = (text: string): Uint8Array => Uint8Array.from(text, (ch) => ch.charCodeAt(0) & 0x7f);

/**
 * The multipart body of `createtorrent`: the torrent as field `file`, `seed=3` (do not seed), `allow_zip=false`.
 * `allow_zip` (OpenAPI `Body_create_torrent`: boolean, default true, "TorBox only zips if the torrent is 100 files or
 * larger") keeps a torrent TorBox fetches itself as separate files. It does not change a copy already in TorBox's
 * cache: that answer keeps the cached form, which may be one zip (DBR-603; the route then refuses it).
 */
function multipart(torrent: Uint8Array): string {
  const field = (name: string, value: string) => `--${BOUNDARY}\r\nContent-Disposition: form-data; name="${name}"\r\n\r\n${value}\r\n`;
  const head = ascii(`--${BOUNDARY}\r\nContent-Disposition: form-data; name="file"; filename="archive.torrent"\r\nContent-Type: application/x-bittorrent\r\n\r\n`);
  const tail = ascii(`\r\n${field('seed', '3')}${field('allow_zip', 'false')}--${BOUNDARY}--\r\n`);
  const all = new Uint8Array(head.length + torrent.length + tail.length);
  all.set(head);
  all.set(torrent, head.length);
  all.set(tail, head.length + torrent.length);
  return bytesToBase64(all);
}

const validId = (id: string): boolean => /^[0-9]{1,15}$/.test(id);

interface Listed extends ProviderFile {
  readonly fileId: number;
}

function parseFiles(data: Json): Listed[] {
  const files = data['files'];
  if (!Array.isArray(files)) throw wrong();
  const out: Listed[] = [];
  for (const f of files) {
    if (!isRecord(f) || !Number.isInteger(f['id']) || typeof f['size'] !== 'number' || !Number.isFinite(f['size'])) throw wrong();
    const full = typeof f['name'] === 'string' ? f['name'] : typeof f['short_name'] === 'string' ? f['short_name'] : undefined;
    if (full === undefined) throw wrong();
    // `name` is `<torrent folder>/<archive file name>`: the archive's name has no leading folder.
    const slash = full.indexOf('/');
    out.push({ name: slash < 0 ? full : full.slice(slash + 1), size: f['size'], fileId: f['id'] as number });
  }
  return out;
}

/** Design D15: TorBox's state words as the stage of a preparing detail; a state the table does not name has none. */
function stageOf(state: string, finished: boolean): PreparingStage | undefined {
  if (finished) return 'finalising'; // fetched, `download_present` still false: TorBox is copying to its storage
  if (state === 'downloading') return 'fetching';
  if (/^(queued|metadl|checkingresumedata|stalled)/.test(state)) return 'queued';
  return undefined;
}

export const torboxFactory: ProviderFactory = (key: string): DebridProvider => {
  const auth = { authorization: `Bearer ${key}` };
  // `myitem` already holds the files once the item is present: `status` keeps them for the `files` call that follows
  // in the same flow, so a ready item costs one request, not two. In memory only, used once, never persisted.
  const seen = new Map<string, Listed[]>();
  const fileIds = new Map<string, number>();
  const cached = new Map<string, ProviderFile[]>();

  async function item(ctx: ProviderContext, id: string): Promise<Json | undefined> {
    const res = await ctx.fetch(`${API}/myitem?id=${id}&bypass_cache=true`, { headers: auth, responseType: 'json' });
    if (res.status === 404 && codeOf(res) === 'ITEM_NOT_FOUND') return undefined;
    const data = dataOf(res);
    if (data === null || data === undefined) return undefined;
    if (!isRecord(data)) throw wrong();
    return data;
  }

  async function listFiles(ctx: ProviderContext, id: string): Promise<Listed[]> {
    let listed = seen.get(id);
    seen.delete(id);
    if (listed === undefined) {
      const data = await item(ctx, id);
      if (data === undefined) throw new host.PluginError('network', `${LABEL} no longer holds this recording`);
      listed = parseFiles(data);
    }
    for (const f of listed) fileIds.set(`${id}\u0000${f.name}`, f.fileId);
    return listed;
  }

  return {
    id: 'torbox',
    label: LABEL,
    apiHost: HOST,

    async find(ctx, infoHash) {
      const res = await ctx.fetch(`${API}/mylist?bypass_cache=true`, { headers: auth, responseType: 'json' });
      const data = dataOf(res);
      if (!Array.isArray(data)) throw wrong();
      for (const t of data) {
        if (isRecord(t) && typeof t['hash'] === 'string' && t['hash'].toLowerCase() === infoHash && Number.isInteger(t['id'])) return String(t['id']);
      }
      return undefined;
    },

    async isCached(ctx, infoHash) {
      cached.delete(infoHash);
      const res = await ctx.fetch(`${API}/checkcached?hash=${infoHash}&format=list&list_files=true`, { headers: auth, responseType: 'json' });
      const data = dataOf(res);
      if (data === null || data === undefined || data === false) return false;
      if (!Array.isArray(data)) throw wrong();
      const entry = data.find((e): e is Json => isRecord(e) && typeof e['hash'] === 'string' && e['hash'].toLowerCase() === infoHash);
      if (entry === undefined) return false;
      // The cached copy's files, kept for `cachedFiles`: one zip there means an add would get the zip too. An entry
      // without a readable, non-empty list says nothing about the form, so nothing is kept.
      if (Array.isArray(entry['files']) && entry['files'].length > 0) {
        try {
          cached.set(infoHash, parseFiles(entry).map(({ name, size }) => ({ name, size })));
        } catch {
          // An unreadable cache listing is not a reason to refuse: the ready item's own list is checked again later.
        }
      }
      return true;
    },

    cachedFiles(infoHash) {
      return cached.get(infoHash);
    },

    async add(ctx, torrent: Torrent) {
      const bytes = base64ToBytes(torrent.base64);
      if (bytes === undefined) throw wrong();
      // The host sends text or base64 only, so the multipart body is built here and sent as base64 bytes. A cached
      // torrent is added the same way: TorBox answers at once with the cached copy.
      const res = await ctx.fetch(`${API}/createtorrent`, {
        method: 'POST',
        headers: { ...auth, 'content-type': `multipart/form-data; boundary=${BOUNDARY}` },
        body: { base64: multipart(bytes) },
        responseType: 'json',
      });
      const data = dataOf(res);
      if (!isRecord(data) || !Number.isInteger(data['torrent_id'])) throw wrong();
      return String(data['torrent_id']);
    },

    async status(ctx, id): Promise<TransferStatus> {
      if (!validId(id)) return { state: 'missing' };
      const data = await item(ctx, id);
      if (data === undefined) return { state: 'missing' };
      const state = typeof data['download_state'] === 'string' ? data['download_state'].toLowerCase() : '';
      if (data['download_present'] === true) {
        if (Array.isArray(data['files']) && data['files'].length > 0) seen.set(id, parseFiles(data));
        return { state: 'ready' };
      }
      const progress = data['progress'];
      const percent = typeof progress === 'number' && Number.isFinite(progress) ? Math.min(Math.max(progress * 100, 0), 100) : undefined;
      if (/^(failed|error|expired|missing|reported missing)/.test(state)) return { state: 'failed', providerState: state, ...(percent === undefined ? {} : { percent }) };
      // Includes `download_finished: true` with `download_present: false` ("uploading": TorBox is still copying).
      const fraction = typeof progress === 'number' && Number.isFinite(progress) && progress >= 0 && progress <= 1 ? progress : undefined;
      const stage = stageOf(state, data['download_finished'] === true);
      // Task 7.9: `stalled (no seeds)` after a part was fetched is not a place in a queue. At 0 it is: TorBox says it for
      // the first minutes of a transfer that then starts.
      const stopped = stage === 'queued' && state.startsWith('stalled') && fraction !== undefined && fraction > 0;
      return {
        state: 'running',
        providerState: state,
        ...(percent === undefined ? {} : { percent }),
        ...(stage === undefined ? {} : { stage }),
        ...(fraction === undefined ? {} : { progress: fraction }),
        ...(stopped ? { stopped } : {}),
      };
    },

    async files(ctx, id) {
      if (!validId(id)) throw wrong();
      return (await listFiles(ctx, id)).map(({ name, size }) => ({ name, size }));
    },

    async links(ctx, id, files) {
      if (!validId(id)) throw wrong();
      let ids = files.map((f) => fileIds.get(`${id}\u0000${f.name}`));
      if (ids.some((x) => x === undefined)) {
        await listFiles(ctx, id);
        ids = files.map((f) => fileIds.get(`${id}\u0000${f.name}`));
      }
      if (ids.some((x) => x === undefined)) throw new host.PluginError('not-entitled', `${LABEL}'s copy lacks a file of this recording`);
      // `requestdl` takes the key only as `token`; `redirect=false` asks for the CDN link, never the API permalink.
      const res = await ctx.fetch(`${API}/requestdl/batch?token=${encodeURIComponent(key)}&torrent_id=${id}&redirect=false`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ file_ids: ids }),
        responseType: 'json',
      });
      const data = dataOf(res);
      if (!Array.isArray(data)) throw wrong();
      const byId = new Map<number, string>();
      for (const e of data) {
        if (!isRecord(e) || !Number.isInteger(e['file_id'])) throw wrong();
        if (e['success'] === true && typeof e['url'] === 'string') byId.set(e['file_id'] as number, e['url']);
      }
      return ids.map((x) => {
        const url = byId.get(x as number);
        if (url === undefined) throw new host.PluginError('network', `${LABEL} could not make a download link`);
        return url;
      });
    },
  };
};
