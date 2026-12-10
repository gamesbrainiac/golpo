import { hkdfSync } from 'node:crypto';

/**
 * Key derivation of the `golpo-mock-aes` scheme (version 1). Everything secret is derived from one server
 * master secret with HKDF-SHA-256 (RFC 5869), each use under its own `info` label, so no derived value can
 * stand in for another: the per-purchase content key, the per-purchase IV prefix and the URL signing key are
 * independent outputs of the same extract step.
 *
 * `info` is an unambiguous encoding of a list of strings: each field is its UTF-8 bytes preceded by their
 * length as a 16-bit big-endian integer (`lengthPrefixed`). No choice of ids can make two different field
 * lists encode to the same bytes (`a|bc` and `ab|c` differ), unlike plain concatenation or a separator.
 */

/** Version label; the first field of every `info` and of the signed URL string. */
export const SCHEME_VERSION = 'golpo-mock-aes/v1';

/** HKDF salt (RFC 5869 2.2): a fixed, public, application-specific value. */
export const HKDF_SALT = Buffer.from('golpo-mock-store hkdf salt v1', 'utf8');

/** Smallest accepted master secret, in bytes (256 bits). */
export const MIN_SECRET_BYTES = 32;

/** Content key length: AES-256. */
export const CONTENT_KEY_BYTES = 32;

/** Length of the IV prefix taken from HKDF (bytes 0 to 3 of every IV of a purchase). */
export const IV_PREFIX_BYTES = 4;

/** Length of the URL signing key (HMAC-SHA-256). */
export const URL_KEY_BYTES = 32;

/** Node's hkdfSync refuses an `info` longer than this. */
const MAX_INFO_BYTES = 1024;

/** Encodes `fields` as `len(f1) f1 len(f2) f2 ...`, each length an unsigned 16-bit big-endian integer. */
export function lengthPrefixed(fields: readonly string[]): Buffer {
  const parts: Buffer[] = [];
  for (const field of fields) {
    const bytes = Buffer.from(field, 'utf8');
    if (bytes.length > 0xffff) throw new RangeError('field too long for the length-prefixed encoding');
    const len = Buffer.alloc(2);
    len.writeUInt16BE(bytes.length);
    parts.push(len, bytes);
  }
  return Buffer.concat(parts);
}

/** HKDF-SHA-256(secret, HKDF_SALT, lengthPrefixed(SCHEME_VERSION, ...label), length). */
export function derive(secret: Buffer, label: readonly string[], length: number): Buffer {
  const info = lengthPrefixed([SCHEME_VERSION, ...label]);
  if (info.length > MAX_INFO_BYTES) throw new RangeError('HKDF info too long');
  return Buffer.from(hkdfSync('sha256', secret, HKDF_SALT, info, length));
}

/** The identity of one purchase as key derivation sees it. */
export interface PurchaseIdentity {
  readonly id: string;
  readonly accountId: string;
  readonly titleId: string;
}

/** Field list of a purchase: account, title, purchase (design D8: `accountId | titleId | purchaseId`). */
export function purchaseFields(p: PurchaseIdentity): string[] {
  return [p.accountId, p.titleId, p.id];
}
