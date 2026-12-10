import { createHmac, timingSafeEqual } from 'node:crypto';
import { isQuality } from '../catalogue/audio.ts';
import { HttpError } from '../http/errors.ts';
import type { FileRef } from './cipher.ts';
import { MAX_CHAPTER_INDEX } from './cipher.ts';
import { SCHEME_VERSION, lengthPrefixed } from './derive.ts';

/**
 * Signed, expiring file URLs. A URL is the credential: the download route needs no bearer token and ignores one.
 *
 * ```text
 * /v1/downloads/<purchaseId>/<quality>/<chapter>?expires=<ms>&sig=<base64url>
 * ```
 *
 * `chapter` is 1-based (the catalogue's chapter `index`), `expires` is the expiry in milliseconds since the epoch
 * on the service's injectable clock, `sig` is HMAC-SHA-256 (43 base64url characters, no padding) keyed with the
 * URL signing key (HKDF label `file-url-signing`, never a content key) over the canonical string
 *
 * ```text
 * lengthPrefixed(["golpo-mock-aes/v1", "file-url", "GET", <path>, <purchaseId>, <quality>, <chapter>, <expires>])
 * ```
 *
 * Each field is length-prefixed, so no field can absorb another. `HEAD` is verified as `GET`. The URL is
 * relative (like `coverPath` and `samplePath`); the client resolves it against the store's own origin.
 */

export const DOWNLOAD_PREFIX = '/v1/downloads';
const SIG_BYTES = 32;
const PURCHASE_ID = /^[A-Za-z0-9_-]{1,64}$/;
const CHAPTER = /^[1-9][0-9]{0,7}$/;
const EXPIRES = /^[1-9][0-9]{0,15}$/;
const SIG = /^[A-Za-z0-9_-]{43}$/;

export interface SignedTarget extends FileRef {
  readonly purchaseId: string;
}

export function downloadPath(t: SignedTarget): string {
  return `${DOWNLOAD_PREFIX}/${t.purchaseId}/${t.quality}/${t.chapterIndex + 1}`;
}

function canonical(t: SignedTarget, expires: number): Buffer {
  return lengthPrefixed([
    SCHEME_VERSION,
    'file-url',
    'GET',
    downloadPath(t),
    t.purchaseId,
    t.quality,
    String(t.chapterIndex + 1),
    String(expires),
  ]);
}

export function signature(key: Buffer, t: SignedTarget, expires: number): Buffer {
  return createHmac('sha256', key).update(canonical(t, expires)).digest();
}

/** The relative signed URL of `t`, valid until `expires` (ms, exclusive). */
export function signUrl(key: Buffer, t: SignedTarget, expires: number): string {
  if (!PURCHASE_ID.test(t.purchaseId)) throw new RangeError('purchase id not URL-safe');
  if (!Number.isSafeInteger(expires) || !EXPIRES.test(String(expires))) throw new RangeError('expiry out of range');
  return `${downloadPath(t)}?expires=${expires}&sig=${signature(key, t, expires).toString('base64url')}`;
}

/** 403 for every URL that is not authentic: missing, malformed or wrong signature, altered or extra parameter. */
export const urlInvalid = (): HttpError => new HttpError(403, 'url-invalid', 'the download URL is not valid');
/** 403 for an authentic URL whose expiry has passed. */
export const urlExpired = (): HttpError => new HttpError(403, 'url-expired', 'the download URL has expired');

/**
 * Checks a request against its signature and expiry and returns the signed target. Order: shape of the path and
 * query (cheap, says nothing secret), then the HMAC in constant time over equal-length buffers, then the expiry,
 * which is reported only for an authentic URL (an altered expiry is `url-invalid`). Nothing else is looked at
 * before the signature verified. Expired when `now >= expires`.
 */
export function verifyUrl(
  key: Buffer,
  params: { purchaseId?: string; quality?: string; chapter?: string },
  query: URLSearchParams,
  now: number,
): SignedTarget {
  const { purchaseId = '', quality = '', chapter = '' } = params;
  const names = [...query.keys()];
  if (names.length !== 2 || !names.includes('expires') || !names.includes('sig')) throw urlInvalid();
  const expiresText = query.get('expires') ?? '';
  const sigText = query.get('sig') ?? '';
  if (!PURCHASE_ID.test(purchaseId) || !isQuality(quality) || !CHAPTER.test(chapter)) throw urlInvalid();
  if (!EXPIRES.test(expiresText) || !SIG.test(sigText)) throw urlInvalid();
  const expires = Number(expiresText);
  const chapterIndex = Number(chapter) - 1;
  if (!Number.isSafeInteger(expires) || chapterIndex > MAX_CHAPTER_INDEX) throw urlInvalid();
  const given = Buffer.from(sigText, 'base64url');
  // 43 base64url characters carry 258 bits: refuse a non-canonical spelling (non-zero trailing bits).
  if (given.length !== SIG_BYTES || given.toString('base64url') !== sigText) throw urlInvalid();
  const target: SignedTarget = { purchaseId, quality, chapterIndex };
  if (!timingSafeEqual(given, signature(key, target, expires))) throw urlInvalid();
  if (now >= expires) throw urlExpired();
  return target;
}
