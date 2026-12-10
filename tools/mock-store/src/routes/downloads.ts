import { Readable } from 'node:stream';
import { pipeline } from 'node:stream/promises';
import { DOWNLOAD_PREFIX } from '../content/index.ts';
import { parseByteRange } from '../content/range.ts';
import { activeFault, corruptChunks, trigger } from '../faults.ts';
import { purchaseById } from '../entitlement.ts';
import { HttpError } from '../http/errors.ts';
import type { RouteContext } from '../http/router.ts';
import type { RouteModule } from '../service.ts';

export const CIPHERTEXT_MIME_TYPE = 'application/octet-stream';

/**
 * `GET|HEAD /v1/downloads/:purchaseId/:quality/:chapter?expires=&sig=`: one encrypted chapter file over a signed
 * URL (see src/content/signed-url.ts). No bearer token: the signature is the credential, and an `Authorization`
 * header neither replaces nor spoils it. The signature and expiry are checked before anything else is read or
 * computed; then the purchase must still exist (403 `not-entitled` after a reset; the store has no refunds).
 *
 * The body is the AES-256-CTR ciphertext, encrypted on the fly from the requested offset. Single byte ranges
 * (206, `Content-Range`), 416 for unsatisfiable ones, `Accept-Ranges: bytes`, a strong `ETag` (the ciphertext
 * SHA-256, so it is the same across fresh URLs of the same purchase and differs between purchases) and `If-Range`
 * (a range is honoured only when it equals the current ETag exactly; a weak tag or a date never does).
 */
export const downloadRoutes: RouteModule = ({ store, content }) => {
  const handler = async (ctx: RouteContext): Promise<void> => {
    const { req, res, url, params } = ctx;
    const target = content.verifyFileUrl(params, url.searchParams, store.clock());
    const state = store.state;
    const purchase = purchaseById(state, target.purchaseId);
    if (!purchase) throw new HttpError(403, 'not-entitled', 'the purchase behind this URL no longer exists');
    const title = state.titles.find((t) => t.id === purchase.titleId);
    if (!title || target.chapterIndex >= title.chapters.length) throw new HttpError(404, 'not-found', 'no such file');
    const file = { quality: target.quality, chapterIndex: target.chapterIndex };
    const info = content.encryptedFileInfo(purchase, title, file);
    const size = info.sizeBytes;
    const etag = `"${info.sha256}"`;
    const common = {
      'content-type': CIPHERTEXT_MIME_TYPE,
      'accept-ranges': 'bytes',
      etag,
      'cache-control': 'private, no-store',
      'referrer-policy': 'no-referrer',
      'x-content-type-options': 'nosniff',
    };
    const ifRange = req.headers['if-range'];
    const range = ifRange === undefined || (typeof ifRange === 'string' && ifRange.trim() === etag) ? parseByteRange(req.headers['range'], size) : null;
    const start = range ? range.start : 0;
    const end = range ? range.end : size - 1;
    res.writeHead(range ? 206 : 200, {
      ...common,
      'content-length': end - start + 1,
      ...(range ? { 'content-range': `bytes ${start}-${end}/${size}` } : {}),
    });
    if (req.method === 'HEAD') {
      res.end();
      return;
    }
    // Streamed with backpressure, encrypted chunk by chunk from `start` on.
    // REF-412 corrupt-file fault (a GET only; the headers above are the true ones, so only the digest differs).
    const corrupt = activeFault(state, 'corrupt-file', purchase.accountId, (f) => f.chapter === undefined || f.chapter === target.chapterIndex);
    const chunks = content.encryptRange(purchase, title, file, start, end);
    if (corrupt) trigger(state, corrupt);
    await pipeline(Readable.from(corrupt ? corruptChunks(chunks, start, size) : chunks), res);
  };
  const path = `${DOWNLOAD_PREFIX}/:purchaseId/:quality/:chapter`;
  return [
    { method: 'GET', path, handler },
    { method: 'HEAD', path, handler },
  ];
};
