import { QUALITIES } from '../catalogue/audio.ts';
import type { Quality } from '../catalogue/audio.ts';
import { requireEntitlement } from '../entitlement.ts';
import { requireAccount } from '../http/bearer.ts';
import { HttpError } from '../http/errors.ts';
import { sendJson } from '../http/json.ts';
import type { RouteModule } from '../service.ts';
import { SCHEME } from './about.ts';
import { queryParams } from './catalogue.ts';

/** The quality delivered when the request names none: the one whose plain digest the catalogue publishes as `audioSha256`. */
export const DEFAULT_LICENCE_QUALITY: Quality = 'standard';

/** `X-Golpo-Notice` on every licence response (spec: the scheme and a test-only notice). */
export const LICENCE_NOTICE =
  "Golpo mock store test fixture: Golpo's own test scheme (AES-256-CTR, key from this licence endpoint), no third-party DRM.";

/**
 * `GET /v1/titles/:id/licence?quality=standard|high`: the most sensitive response of the store, because it carries
 * the content key of the purchase. Order: bearer token (401), strict query (400 `invalid-parameter`,
 * `invalid-quality`), then ownership through `requireEntitlement` (404 `title-not-found`, 403 `not-entitled`, the
 * same answer whether nobody or another account owns the title). A title that is owned is licensed in every
 * marketplace: the marketplace only gates the purchase.
 *
 * Body: `{ scheme, key, perFile: true, quality, titleId, expiresAt (RFC 3339), files: [{ chapterIndex, quality,
 * url (relative, signed), sizeBytes, sha256, iv, mimeType }] }`, one file per chapter in playback order. Every call
 * returns the same key, IVs, sizes and digests and newly signed URLs that expire `downloadUrlTtlSeconds` after
 * the call. The response is `no-store`, carries `X-Golpo-Scheme: golpo-mock-aes` and `X-Golpo-Notice`, and the key
 * appears nowhere else: not in a header, a URL, an error body or the log (the request log has no query strings).
 */
export const licenceRoutes: RouteModule = ({ store, content }) => [
  {
    method: 'GET',
    path: '/v1/titles/:id/licence',
    handler: ({ req, res, url, params }) => {
      const { account } = requireAccount(store, req);
      const query = queryParams(url, ['quality']);
      const raw = query.get('quality') ?? DEFAULT_LICENCE_QUALITY;
      const quality = QUALITIES.find((q) => q === raw);
      if (quality === undefined) throw new HttpError(400, 'invalid-quality', `quality must be one of ${QUALITIES.join(', ')}`);
      const state = store.state;
      const titleId = params['id'] ?? '';
      const purchase = requireEntitlement(state, account, titleId);
      const title = state.titles.find((t) => t.id === titleId);
      if (!title) throw new HttpError(404, 'title-not-found', 'no such title');
      const licence = content.licenceContent(purchase, title, quality, store.clock(), state.settings.downloadUrlTtlSeconds);
      sendJson(
        res,
        200,
        {
          scheme: licence.scheme,
          key: licence.key,
          perFile: licence.perFile,
          quality: licence.quality,
          titleId,
          expiresAt: new Date(licence.expiresAt).toISOString(),
          files: licence.files,
        },
        {
          'cache-control': 'no-store, private',
          pragma: 'no-cache',
          'referrer-policy': 'no-referrer',
          'x-content-type-options': 'nosniff',
          'x-golpo-scheme': SCHEME,
          'x-golpo-notice': LICENCE_NOTICE,
        },
      );
    },
  },
];
