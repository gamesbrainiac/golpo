import { HttpError } from '../http/errors.ts';

/** An inclusive byte range of a file. */
export interface ByteRange {
  readonly start: number;
  readonly end: number;
}

/** 416 with `Content-Range: bytes * /size` (RFC 9110 15.5.17). */
export const rangeNotSatisfiable = (size: number): HttpError =>
  new HttpError(416, 'range-not-satisfiable', 'the requested range cannot be served', { 'content-range': `bytes */${size}` });

/**
 * Reads a `Range` header for a file of `size` bytes (RFC 9110 14.2), single ranges only, as the catalogue's sample
 * route does. Returns null (serve the whole file, 200) when the header is absent, names another unit, is not one
 * `bytes=` range (several ranges are ignored, which RFC 9110 allows) or is not well-formed. Throws 416 for a
 * well-formed range that cannot be served: first byte at or past the end, last before first, a zero suffix, or
 * numbers too large to be exact. Accepted forms: `bytes=a-b` (b clipped to the last byte), `bytes=a-`, `bytes=-n`
 * (the last n bytes, the whole file when n >= size).
 */
export function parseByteRange(header: string | undefined, size: number): ByteRange | null {
  if (header === undefined) return null;
  const m = /^bytes=(\d*)-(\d*)$/.exec(header.trim());
  if (!m) return null;
  const [, a = '', b = ''] = m;
  if (a === '' && b === '') return null;
  if (a.length > 15 || b.length > 15) throw rangeNotSatisfiable(size);
  if (a === '') {
    const suffix = Number(b);
    if (suffix === 0 || size === 0) throw rangeNotSatisfiable(size);
    return { start: Math.max(0, size - suffix), end: size - 1 };
  }
  const start = Number(a);
  const last = b === '' ? size - 1 : Number(b);
  if (start >= size || last < start) throw rangeNotSatisfiable(size);
  return { start, end: Math.min(last, size - 1) };
}
