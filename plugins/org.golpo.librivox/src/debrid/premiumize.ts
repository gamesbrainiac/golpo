// The Premiumize provider (add-librivox-debrid D4, D5, D7). Every call goes through the context's fetch, with the key
// only in `Authorization: Bearer`, only to www.premiumize.me. Premiumize answers business errors as HTTP 200 with
// `status: "error"` and a `code`; the code decides the host error. Its links carry no key and need no header.
//
// Never here: the key, a link, a request URL or an answer body in a message or a log entry; any cache across calls.
// One provider object serves one `getDownload`, so `folder/list` (names, sizes and links in one answer) is read once
// per transfer and shared by `files` and `links`.
import type { FetchOptions, FetchResponse, JsonValue } from '@golpoaudio/plugin-sdk/host';
import { retryAfterSeconds } from '../client.js';
import { type DebridProvider, type PreparingStage, PROVIDER_LABEL, type ProviderContext, type ProviderFactory, type ProviderFile, type Torrent, type TransferStatus } from './provider.js';
import { logAnswer } from './diagnostics.js';
import { base64ToBytes } from './torrent.js';

const API = 'https://www.premiumize.me/api';
const LABEL = PROVIDER_LABEL.premiumize;

type Json = Record<string, unknown>;

const isRecord = (value: unknown): value is Json => typeof value === 'object' && value !== null && !Array.isArray(value);
/** `Retry-After` in seconds; 30 when the answer has none. */
const retryAfter = (header: string | undefined): number => (header === undefined ? 30 : retryAfterSeconds(header, Date.now()));
const wrongShape = (): Error => new host.PluginError('network', `${LABEL} answered in a form the plugin does not understand`);

/** An answer of the API as an object, with every error mapped by status or `code`. */
function readAnswer(res: FetchResponse<JsonValue>): Json {
  const { status } = res;
  if (status !== 200 || !isRecord(res.body) || res.body['status'] !== 'success') {
    logAnswer('premiumize', status, isRecord(res.body) ? res.body['code'] : undefined);
  }
  if (status === 401) throw new host.PluginError('auth-required', `${LABEL} did not accept the API key`);
  if (status === 403) throw new host.PluginError('not-entitled', `${LABEL} refused the request for this account`);
  if (status === 429) {
    throw new host.PluginError('rate-limited', `${LABEL} is limiting requests`, { retryAfterSeconds: retryAfter(res.headers['retry-after']) });
  }
  if (status >= 500) throw new host.PluginError('network', `${LABEL} answered ${status}`);
  if (status !== 200 || !isRecord(res.body)) throw wrongShape();
  const body = res.body;
  if (body['status'] === 'error') throw mapCode(body['code'], res.headers['retry-after']);
  if (body['status'] !== 'success') throw wrongShape();
  return body;
}

function mapCode(code: unknown, header: string | undefined): Error {
  switch (code) {
    case 'authentication_failed':
      return new host.PluginError('auth-required', `${LABEL} did not accept the API key`);
    case 'account_limit_reached':
      return new host.PluginError('not-entitled', `The ${LABEL} account limit is reached`);
    case 'rate_limit_reached':
      return new host.PluginError('rate-limited', `${LABEL} is limiting requests`, { retryAfterSeconds: retryAfter(header) });
    default:
      // `transient_error` and every code not seen in the probe: the plugin cannot tell more, so it is a network failure.
      return new host.PluginError('network', `${LABEL} could not complete the request`);
  }
}

/** The bytes of an ASCII text (every text built here is ASCII). */
const bytesOf = (text: string): number[] => Array.from(text, (ch) => ch.charCodeAt(0) & 0x7f);

const B64 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
function bytesToBase64(bytes: ArrayLike<number>): string {
  let out = '';
  for (let i = 0; i < bytes.length; i += 3) {
    const a = bytes[i] as number;
    const b = i + 1 < bytes.length ? (bytes[i + 1] as number) : 0;
    const c = i + 2 < bytes.length ? (bytes[i + 2] as number) : 0;
    out += B64[a >> 2] + B64[((a & 3) << 4) | (b >> 4)] + (i + 1 < bytes.length ? B64[((b & 15) << 2) | (c >> 6)] : '=') + (i + 2 < bytes.length ? B64[c & 63] : '=');
  }
  return out;
}

/** A multipart/form-data body with one file field `file`, as a `{ base64 }` body and its boundary. */
function multipartTorrent(torrent: Torrent): { body: { base64: string }; boundary: string } | undefined {
  const bytes = base64ToBytes(torrent.base64);
  if (bytes === undefined) return undefined;
  const boundary = `golpo-${torrent.infoHash}`;
  const head = bytesOf(`--${boundary}\r\nContent-Disposition: form-data; name="file"; filename="item.torrent"\r\nContent-Type: application/x-bittorrent\r\n\r\n`);
  const tail = bytesOf(`\r\n--${boundary}--\r\n`);
  const all = new Uint8Array(head.length + bytes.length + tail.length);
  all.set(head, 0);
  all.set(bytes, head.length);
  all.set(tail, head.length + bytes.length);
  return { body: { base64: bytesToBase64(all) }, boundary };
}

interface Transfer {
  id: string;
  status: string;
  progress: number | undefined;
  /** Only to tell "copying" from "fetching"; never passed on. */
  copying: boolean;
  /** Only to tell that the files come from peers (task 7.6); never passed on. */
  fromPeers: boolean;
  folderId: string | undefined;
  src: string;
}

function readTransfers(body: Json): Transfer[] {
  const list = body['transfers'];
  if (!Array.isArray(list)) throw wrongShape();
  const out: Transfer[] = [];
  for (const raw of list) {
    if (!isRecord(raw) || typeof raw['id'] !== 'string' || typeof raw['status'] !== 'string') continue;
    out.push({
      id: raw['id'],
      status: raw['status'],
      progress: typeof raw['progress'] === 'number' ? raw['progress'] : undefined,
      copying: typeof raw['message'] === 'string' && /^File \d+ of \d+ uploaded/.test(raw['message']),
      fromPeers: typeof raw['message'] === 'string' && /\bfrom \d+ peers?\b/i.test(raw['message']),
      folderId: typeof raw['folder_id'] === 'string' && raw['folder_id'] !== '' ? raw['folder_id'] : undefined,
      src: typeof raw['src'] === 'string' ? raw['src'] : '',
    });
  }
  return out;
}

export const premiumizeFactory: ProviderFactory = (key: string): DebridProvider => {
  const auth = { authorization: `Bearer ${key}` };
  const folders = new Map<string, Promise<Map<string, { size: number; link: string }>>>();

  async function call(ctx: ProviderContext, path: string, options: FetchOptions = {}): Promise<Json> {
    const res = await ctx.fetch(`${API}/${path}`, { responseType: 'json', ...options, headers: { ...auth, ...(options.headers ?? {}) } });
    return readAnswer(res);
  }
  let latest: Transfer[] | undefined;
  const transfers = async (ctx: ProviderContext): Promise<Transfer[]> => {
    latest = readTransfers(await call(ctx, 'transfer/list'));
    return latest;
  };

  /** The files of a transfer's folder with sizes and links, read once. */
  function folder(ctx: ProviderContext, transferId: string): Promise<Map<string, { size: number; link: string }>> {
    let pending = folders.get(transferId);
    if (pending === undefined) {
      pending = (async () => {
        // `status` just read the list in this call: reuse it, else read it once.
        let found = latest?.find((t) => t.id === transferId);
        if (found?.folderId === undefined) found = (await transfers(ctx)).find((t) => t.id === transferId);
        if (found?.folderId === undefined) throw wrongShape();
        const body = await call(ctx, `folder/list?id=${encodeURIComponent(found.folderId)}`);
        const content = body['content'];
        if (!Array.isArray(content)) throw wrongShape();
        const map = new Map<string, { size: number; link: string }>();
        for (const raw of content) {
          if (!isRecord(raw) || raw['type'] !== 'file') continue;
          if (typeof raw['name'] !== 'string' || typeof raw['size'] !== 'number' || typeof raw['link'] !== 'string') throw wrongShape();
          map.set(raw['name'], { size: raw['size'], link: raw['link'] });
        }
        return map;
      })();
      folders.set(transferId, pending);
    }
    return pending;
  }

  return {
    id: 'premiumize',
    label: LABEL,
    apiHost: 'www.premiumize.me',

    async find(ctx, infoHash) {
      // A transfer added by magnet keeps the magnet in `src`; one added from a file is not matched by hash.
      return (await transfers(ctx)).find((t) => t.src.toLowerCase().includes(infoHash))?.id;
    },

    async isCached(ctx, infoHash) {
      const item = encodeURIComponent(`magnet:?xt=urn:btih:${infoHash}`);
      const body = await call(ctx, 'cache/check', {
        method: 'POST',
        headers: { 'content-type': 'application/x-www-form-urlencoded' },
        body: `items%5B%5D=${item}`,
      });
      const answer = body['response'];
      if (!Array.isArray(answer) || answer.length !== 1) throw wrongShape();
      return answer[0] === true;
    },

    async add(ctx, torrent) {
      // Always the file: that form was confirmed against the real API; a cached item is ready at once either way.
      const upload = multipartTorrent(torrent);
      if (upload === undefined) throw new host.PluginError('network', 'the archive torrent is not readable');
      const body = await call(ctx, 'transfer/create', {
        method: 'POST',
        headers: { 'content-type': `multipart/form-data; boundary=${upload.boundary}` },
        body: upload.body,
      });
      if (typeof body['id'] !== 'string' || body['id'] === '') throw wrongShape();
      return body['id'];
    },

    async status(ctx, id): Promise<TransferStatus> {
      const found = (await transfers(ctx)).find((t) => t.id === id);
      if (found === undefined) return { state: 'missing' };
      if ((found.status === 'finished' || found.status === 'seeding') && found.folderId !== undefined) return { state: 'ready' };
      const percent = found.progress === undefined ? undefined : Math.max(0, Math.min(100, found.progress * 100));
      if (found.status === 'error' || found.status === 'timeout' || found.status === 'deleted' || found.status === 'banned') {
        return { state: 'failed', providerState: found.status, ...(percent === undefined ? {} : { percent }) };
      }
      // Design D15: queued is `queued`; running is `fetching`, or `finalising` while the message says files are uploaded.
      const stage: PreparingStage | undefined = found.status === 'queued' ? 'queued' : found.status === 'running' ? (found.copying ? 'finalising' : 'fetching') : undefined;
      // Task 7.6: Premiumize's `progress` is passed on only while its message says the files come from peers. Recorded on
      // the tablet 2026-12-26: that message ran 0 to 99.8% ("0.30 KB/s from 0 peer, 69 MB of 69.1 MB") with the 99% being
      // the genuine end of the fetch, then the transfer showed a second step for about 45 seconds before `finished`. The
      // message of that second step is NOT known (the recorder missed it); the app had no figure then, so it was not
      // "from N peers". Tasks 7.7 and 7.8 (route.ts) remember that a figure was seen and report `finalising` for answers without one.
      const fraction = stage === 'fetching' && found.fromPeers && found.progress !== undefined && Number.isFinite(found.progress) && found.progress >= 0 && found.progress <= 1 ? found.progress : undefined;
      return {
        state: 'running',
        providerState: found.status,
        ...(percent === undefined ? {} : { percent }),
        ...(stage === undefined ? {} : { stage }),
        ...(fraction === undefined ? {} : { progress: fraction }),
      };
    },

    async files(ctx, id): Promise<ProviderFile[]> {
      return [...(await folder(ctx, id))].map(([name, f]) => ({ name, size: f.size }));
    },

    async links(ctx, id, files) {
      const map = await folder(ctx, id);
      return files.map((f) => {
        const link = map.get(f.name)?.link;
        if (link === undefined) throw new host.PluginError('not-entitled', `${LABEL}'s copy lacks the file ${f.name}`);
        return link;
      });
    },
  };
};
