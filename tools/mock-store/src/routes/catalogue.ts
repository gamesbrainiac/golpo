import type { IncomingMessage, ServerResponse } from 'node:http';
import { AUDIO_MIME_TYPE, QUALITIES, qualitySpec, sha256Hex } from '../catalogue/audio.ts';
import type { Quality } from '../catalogue/audio.ts';
import { SAMPLE_SECONDS, chapterInfo, coverImage, sampleAudio, sampleInfo } from '../catalogue/files.ts';
import { DEFAULT_LIMIT, MAX_LIMIT, MAX_QUERY_LENGTH, countMatches, decodePageToken, search } from '../catalogue/search.ts';
import { HttpError } from '../http/errors.ts';
import { sendJson } from '../http/json.ts';
import type { RouteContext } from '../http/router.ts';
import type { RouteModule, Service } from '../service.ts';
import { titleDurationSeconds } from '../state/catalogue-seed.ts';
import type { CatalogueTitle } from '../state/catalogue-seed.ts';

export const DEFAULT_MARKETPLACE = 'us';
const PUBLIC_CACHE = 'public, max-age=3600';

/** Reads the query string strictly: each name once, only the names in `allowed`. */
export function queryParams(url: URL, allowed: readonly string[]): Map<string, string> {
  const out = new Map<string, string>();
  for (const [name, value] of url.searchParams) {
    if (!allowed.includes(name)) throw new HttpError(400, 'invalid-parameter', `unknown query parameter ${JSON.stringify(name)}`);
    if (out.has(name)) throw new HttpError(400, 'invalid-parameter', `query parameter ${JSON.stringify(name)} is repeated`);
    out.set(name, value);
  }
  return out;
}

function marketplaceOf(service: Service, params: Map<string, string>): string {
  const marketplace = params.get('marketplace') ?? DEFAULT_MARKETPLACE;
  if (!service.store.state.marketplaces.includes(marketplace)) {
    throw new HttpError(
      400,
      'unknown-marketplace',
      `unknown marketplace; known: ${service.store.state.marketplaces.join(', ')}`,
    );
  }
  return marketplace;
}

export function limitOf(params: Map<string, string>): number {
  const raw = params.get('limit');
  if (raw === undefined) return DEFAULT_LIMIT;
  const n = /^\d{1,4}$/.test(raw) ? Number(raw) : NaN;
  if (!Number.isInteger(n) || n < 1 || n > MAX_LIMIT) {
    throw new HttpError(400, 'invalid-limit', `limit must be an integer from 1 to ${MAX_LIMIT}`);
  }
  return n;
}

function queryOf(params: Map<string, string>): string {
  const q = (params.get('q') ?? '').trim();
  if ([...q].length > MAX_QUERY_LENGTH || /[\u0000-\u001f\u007f]/.test(q)) {
    throw new HttpError(400, 'invalid-query', `q must be text of at most ${MAX_QUERY_LENGTH} characters without control characters`);
  }
  return q;
}

function listItem(title: CatalogueTitle) {
  return {
    id: title.id,
    title: title.title,
    authors: title.authors,
    narrators: title.narrators,
    language: title.language,
    releaseDate: title.releaseDate,
    durationSeconds: titleDurationSeconds(title),
    ...(title.series ? { series: title.series } : {}),
    creditEligible: title.creditEligible,
    audioMimeType: AUDIO_MIME_TYPE,
    marketplaces: title.marketplaces,
    coverPath: `/v1/titles/${title.id}/cover`,
    samplePath: `/v1/titles/${title.id}/sample`,
  };
}

function details(title: CatalogueTitle) {
  const qualities = Object.fromEntries(
    QUALITIES.map((q: Quality) => {
      const spec = qualitySpec(q);
      const sizeBytes = title.chapters.reduce((sum, _c, i) => sum + chapterInfo(title, i, q).sizeBytes, 0);
      return [q, { bitrateKbps: spec.bitrateKbps, channels: spec.channels, mimeType: AUDIO_MIME_TYPE, sizeBytes }];
    }),
  );
  return {
    ...listItem(title),
    description: title.description,
    publicDomain: title.publicDomain,
    sampleSeconds: SAMPLE_SECONDS,
    // Total size of the standard quality files (the licence task decides which quality it delivers).
    sizeBytes: (qualities['standard'] as { sizeBytes: number }).sizeBytes,
    qualities,
    chapters: title.chapters.map((c, i) => ({
      index: i + 1,
      title: c.title,
      durationSeconds: c.durationSeconds,
      // SHA-256 of the plain standard-quality file: what a client gets after decrypting a download.
      audioSha256: chapterInfo(title, i, 'standard').sha256,
      audio: Object.fromEntries(QUALITIES.map((q: Quality) => [q, chapterInfo(title, i, q)])),
    })),
  };
}

/** Parses one `Range: bytes=...` value. Returns null when the header is absent, not `bytes`, or asks for several ranges. */
function parseRange(header: string | undefined, size: number): { start: number; end: number } | null {
  if (header === undefined) return null;
  const m = /^bytes=(\d*)-(\d*)$/.exec(header.trim());
  if (!m) return null;
  const [, a = '', b = ''] = m;
  if (a === '' && b === '') return null;
  let start: number;
  let end: number;
  if (a === '') {
    const suffix = Number(b);
    if (suffix === 0) throw rangeError(size);
    start = Math.max(0, size - suffix);
    end = size - 1;
  } else {
    start = Number(a);
    end = b === '' ? size - 1 : Math.min(Number(b), size - 1);
  }
  if (!Number.isSafeInteger(start) || start >= size || end < start) throw rangeError(size);
  return { start, end };
}

const rangeError = (size: number): HttpError =>
  new HttpError(416, 'range-not-satisfiable', 'the requested range cannot be served', { 'content-range': `bytes */${size}` });

/** Serves an immutable file with ETag, caching, a single byte range and HEAD. */
function sendFile(req: IncomingMessage, res: ServerResponse, body: Buffer, type: string, etag: string): void {
  const tag = `"${etag}"`;
  const common = {
    'content-type': type,
    'accept-ranges': 'bytes',
    'cache-control': PUBLIC_CACHE,
    etag: tag,
    'x-content-type-options': 'nosniff',
  };
  const none = req.headers['if-none-match'];
  if (none !== undefined && none.split(',').some((t) => t.trim() === tag || t.trim() === '*')) {
    res.writeHead(304, common);
    res.end();
    return;
  }
  const ifRange = req.headers['if-range'];
  const range = ifRange === undefined || ifRange === tag ? parseRange(req.headers['range'], body.length) : null;
  if (range) {
    const part = body.subarray(range.start, range.end + 1);
    res.writeHead(206, {
      ...common,
      'content-length': part.length,
      'content-range': `bytes ${range.start}-${range.end}/${body.length}`,
    });
    res.end(part);
    return;
  }
  res.writeHead(200, { ...common, 'content-length': body.length });
  res.end(body);
}

/**
 * Public catalogue (no sign-in): `GET /v1/titles` (search), `GET /v1/titles/:id` (details),
 * `GET /v1/titles/:id/sample` (unencrypted clip) and `GET /v1/titles/:id/cover` (generated PNG).
 * Chapter files are never served from here; they come only with a purchase (a later task).
 */
export const catalogueRoutes: RouteModule = (service) => {
  const titleOf = ({ params }: RouteContext): CatalogueTitle => {
    const found = service.store.state.titles.find((t) => t.id === params['id']);
    if (!found) throw new HttpError(404, 'title-not-found', 'no such title');
    return found;
  };
  const fileRoute = (path: string, make: (t: CatalogueTitle) => { body: Buffer; type: string; etag: string }) =>
    ['GET', 'HEAD'].map((method) => ({
      method,
      path,
      handler: (ctx: RouteContext) => {
        queryParams(ctx.url, []);
        const { body, type, etag } = make(titleOf(ctx));
        sendFile(ctx.req, ctx.res, body, type, etag);
      },
    }));

  return [
    {
      method: 'GET',
      path: '/v1/titles',
      handler: (ctx) => {
        const params = queryParams(ctx.url, ['q', 'marketplace', 'limit', 'pageToken']);
        const marketplace = marketplaceOf(service, params);
        const query = queryOf(params);
        const limit = limitOf(params);
        const titles = service.store.state.titles;
        const token = params.get('pageToken');
        const offset = token === undefined ? 0 : decodePageToken(token, query, marketplace, countMatches(titles, query, marketplace));
        const page = search(titles, { query, marketplace, limit, offset });
        sendJson(ctx.res, 200, {
          marketplace,
          total: page.total,
          items: page.items.map(listItem),
          ...(page.nextPageToken === undefined ? {} : { nextPage: page.nextPageToken }),
        });
      },
    },
    {
      method: 'GET',
      path: '/v1/titles/:id',
      handler: (ctx) => {
        const params = queryParams(ctx.url, ['marketplace']);
        const title = titleOf(ctx);
        if (params.has('marketplace')) {
          const marketplace = marketplaceOf(service, params);
          if (!title.marketplaces.includes(marketplace)) {
            throw new HttpError(404, 'title-not-available', `the title is not on sale in marketplace ${marketplace}`);
          }
        }
        sendJson(ctx.res, 200, details(title));
      },
    },
    ...fileRoute('/v1/titles/:id/sample', (t) => ({ body: sampleAudio(t), type: AUDIO_MIME_TYPE, etag: sampleInfo(t).sha256 })),
    ...fileRoute('/v1/titles/:id/cover', (t) => {
      const body = coverImage(t);
      return { body, type: 'image/png', etag: sha256Hex(body) };
    }),
  ];
};
