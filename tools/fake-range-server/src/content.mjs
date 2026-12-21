// Deterministic file content: the byte at offset `i` is a pure function of `i` and a seed, so the server never
// stores a file, any range is computed on the fly, and a test can verify any slice without holding the file.
import { createHash } from 'node:crypto';

/** The byte at `offset` of the file with `seed`. */
export function byteAt(offset, seed = 0) {
  return (offset * 131 + Math.floor(offset / 256) * 7 + seed) & 0xff;
}

/** A Buffer holding bytes [start, end) of the file with `seed`. */
export function slice(start, end, seed = 0) {
  const out = Buffer.allocUnsafe(Math.max(0, end - start));
  for (let i = 0; i < out.length; i++) out[i] = byteAt(start + i, seed);
  return out;
}

/** The SHA-256 (hex) of the whole file of `size` bytes with `seed`. */
export function sha256Of(size, seed = 0, chunk = 1 << 20) {
  const hash = createHash('sha256');
  for (let at = 0; at < size; at += chunk) hash.update(slice(at, Math.min(size, at + chunk), seed));
  return hash.digest('hex');
}
