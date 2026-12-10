import { randomBytes } from 'node:crypto';
import { AUDIO_MIME_TYPE } from '../catalogue/audio.ts';
import type { Quality } from '../catalogue/audio.ts';
import { chapterAudio } from '../catalogue/files.ts';
import type { CatalogueTitle } from '../state/catalogue-seed.ts';
import { ciphertextDigest, encryptRange, fileIv } from './cipher.ts';
import type { FileRef } from './cipher.ts';
import { CONTENT_KEY_BYTES, IV_PREFIX_BYTES, MIN_SECRET_BYTES, URL_KEY_BYTES, derive, purchaseFields } from './derive.ts';
import type { PurchaseIdentity } from './derive.ts';
import { signUrl, verifyUrl } from './signed-url.ts';
import type { SignedTarget } from './signed-url.ts';

export type { FileRef } from './cipher.ts';
export type { PurchaseIdentity } from './derive.ts';
export type { SignedTarget } from './signed-url.ts';
export { DOWNLOAD_PREFIX } from './signed-url.ts';

/** The `contentKey.scheme` of the app's download descriptor (host API 4.8). */
export const CIPHER_SCHEME = 'aes-256-ctr';

/** Ciphertext facts of one file, as the licence reports them. */
export interface EncryptedFileInfo {
  /** Bytes the download route serves (CTR: equal to the plain size). */
  readonly sizeBytes: number;
  /** SHA-256 of the ciphertext, lower-case hex: what the app checks before decrypting. */
  readonly sha256: string;
  /** The file's 16 byte initial counter block, canonical standard base64 (the descriptor's `files[i].iv`). */
  readonly iv: string;
}

/** One file of a licence, in playback order. */
export interface LicenceFile extends EncryptedFileInfo {
  /** 0-based; the URL and the catalogue count from 1. */
  readonly chapterIndex: number;
  readonly quality: Quality;
  /** Relative signed URL on the store's own origin. */
  readonly url: string;
  /** Type of the decrypted file. */
  readonly mimeType: string;
}

/** Everything the licence endpoint (REF-411) needs for one title and quality. */
export interface LicenceContent {
  readonly scheme: typeof CIPHER_SCHEME;
  /** The purchase's 32 byte content key, canonical standard base64. Secret. */
  readonly key: string;
  readonly perFile: true;
  readonly quality: Quality;
  readonly files: readonly LicenceFile[];
  /** When every URL of `files` stops working (ms on the service clock). */
  readonly expiresAt: number;
}

const CACHE_LIMIT = 4096;

/**
 * The content-protection layer of the mock store: per-purchase keys, per-file IVs, encryption at any offset,
 * ciphertext digests and signed URLs, all derived from one master secret that never leaves this object (private
 * fields, redacted from `util.inspect` and `JSON.stringify`). One instance per running service; tests may create
 * their own with a fixed secret. See the README section "Content protection" for the construction.
 */
export class ContentProtection {
  readonly #secret: Buffer;
  readonly #urlKey: Buffer;
  readonly #infoCache = new Map<string, EncryptedFileInfo>();

  /** `masterSecret` must hold at least 32 bytes; it is copied. */
  constructor(masterSecret: Uint8Array) {
    if (masterSecret.length < MIN_SECRET_BYTES) throw new RangeError(`the master secret needs at least ${MIN_SECRET_BYTES} bytes`);
    this.#secret = Buffer.from(masterSecret);
    this.#urlKey = derive(this.#secret, ['file-url-signing'], URL_KEY_BYTES);
  }

  /** An instance with a fresh random 32 byte secret (the default when none is configured). */
  static random(): ContentProtection {
    return new ContentProtection(randomBytes(MIN_SECRET_BYTES));
  }

  /** HKDF-SHA-256(secret, salt, info = [v1, "content-key", accountId, titleId, purchaseId]), 32 bytes. Secret. */
  contentKeyFor(purchase: PurchaseIdentity): Buffer {
    return derive(this.#secret, ['content-key', ...purchaseFields(purchase)], CONTENT_KEY_BYTES);
  }

  /** The initial counter block of one file of the purchase (layout in cipher.ts). */
  ivFor(purchase: PurchaseIdentity, file: FileRef): Buffer {
    const prefix = derive(this.#secret, ['iv-prefix', ...purchaseFields(purchase)], IV_PREFIX_BYTES);
    return fileIv(prefix, file);
  }

  /** Size, ciphertext SHA-256 and IV of one file; computed once per purchase and file and remembered. */
  encryptedFileInfo(purchase: PurchaseIdentity, title: CatalogueTitle, file: FileRef): EncryptedFileInfo {
    checkTitle(purchase, title);
    const cacheKey = JSON.stringify([...purchaseFields(purchase), file.quality, file.chapterIndex]);
    const cached = this.#infoCache.get(cacheKey);
    if (cached) return cached;
    const iv = this.ivFor(purchase, file);
    const digest = ciphertextDigest(this.contentKeyFor(purchase), iv, chapterAudio(title, file.chapterIndex, file.quality));
    const info = { ...digest, iv: iv.toString('base64') };
    if (this.#infoCache.size >= CACHE_LIMIT) this.#infoCache.clear();
    this.#infoCache.set(cacheKey, info);
    return info;
  }

  /** Ciphertext of bytes `start`..`end` (inclusive) of one file, in chunks, computed from that offset on. */
  encryptRange(purchase: PurchaseIdentity, title: CatalogueTitle, file: FileRef, start: number, end: number): Generator<Buffer> {
    checkTitle(purchase, title);
    const plain = chapterAudio(title, file.chapterIndex, file.quality);
    return encryptRange(this.contentKeyFor(purchase), this.ivFor(purchase, file), plain, start, end);
  }

  /** A relative signed URL for one file, valid for `ttlSeconds` from `now` (ms). */
  signedFileUrl(purchase: PurchaseIdentity, file: FileRef, now: number, ttlSeconds: number): { url: string; expiresAt: number } {
    if (!Number.isInteger(ttlSeconds) || ttlSeconds < 1) throw new RangeError('the URL lifetime is a positive number of seconds');
    const expiresAt = now + ttlSeconds * 1000;
    return { url: signUrl(this.#urlKey, { purchaseId: purchase.id, ...file }, expiresAt), expiresAt };
  }

  /** Verifies a download request (see signed-url.ts); throws the 403 answers. */
  verifyFileUrl(params: Record<string, string>, query: URLSearchParams, now: number): SignedTarget {
    return verifyUrl(this.#urlKey, params, query, now);
  }

  /**
   * Everything a licence for `title` in `quality` carries: the purchase key, and per chapter (in order) a fresh
   * signed URL, the ciphertext size and digest and the IV. Same key and IVs every time; only the URLs change.
   */
  licenceContent(purchase: PurchaseIdentity, title: CatalogueTitle, quality: Quality, now: number, ttlSeconds: number): LicenceContent {
    checkTitle(purchase, title);
    let expiresAt = now;
    const files = title.chapters.map((_c, chapterIndex) => {
      const ref = { quality, chapterIndex };
      const signed = this.signedFileUrl(purchase, ref, now, ttlSeconds);
      expiresAt = signed.expiresAt;
      return { chapterIndex, quality, url: signed.url, mimeType: AUDIO_MIME_TYPE, ...this.encryptedFileInfo(purchase, title, ref) };
    });
    return { scheme: CIPHER_SCHEME, key: this.contentKeyFor(purchase).toString('base64'), perFile: true, quality, files, expiresAt };
  }

  /** Forget remembered digests (reset). Derived values do not change: they depend only on the secret and ids. */
  clearCache(): void {
    this.#infoCache.clear();
  }

  toJSON(): string {
    return 'ContentProtection [redacted]';
  }

  [Symbol.for('nodejs.util.inspect.custom')](): string {
    return 'ContentProtection [redacted]';
  }
}

function checkTitle(purchase: PurchaseIdentity, title: CatalogueTitle): void {
  if (purchase.titleId !== title.id) throw new RangeError('the purchase is for another title');
}

/**
 * Parses `MOCK_STORE_CONTENT_SECRET`: 64 to 256 hex digits (32 to 128 bytes). The message never repeats the value.
 */
export function parseContentSecret(text: string): Buffer {
  if (!/^(?:[0-9a-fA-F]{2}){32,128}$/.test(text)) {
    throw new Error('MOCK_STORE_CONTENT_SECRET must be 64 to 256 hex digits (32 to 128 bytes)');
  }
  return Buffer.from(text, 'hex');
}
