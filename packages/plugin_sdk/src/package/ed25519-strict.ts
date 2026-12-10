// Strict Ed25519 verification, ported from the app's
// packages/golpo_plugin_host/lib/src/install/ed25519_strict.dart so that `verify` gives
// the app's verdict on a signature.
//
// RFC 8032 verification plus the checks the underlying library leaves out: the public key
// `A` and the commitment `R` must be canonical encodings (`y < p`, no sign bit on a point
// with `x = 0`) of curve points of which neither has small order, and `S < L`. Only after
// that is Node's (OpenSSL) verification asked. The arithmetic handles public data only, so
// it need not be constant time.
import { createPublicKey, verify as cryptoVerify } from 'node:crypto';

export const ED25519_PUBLIC_KEY_BYTES = 32;
export const ED25519_SIGNATURE_BYTES = 64;

const P = (1n << 255n) - 19n;
const L = (1n << 252n) + 27742317777372353535851937790883648493n;

const mod = (a: bigint, m: bigint = P): bigint => {
  const r = a % m;
  return r < 0n ? r + m : r;
};

function modPow(base: bigint, exponent: bigint, modulus: bigint): bigint {
  let result = 1n;
  let b = mod(base, modulus);
  let e = exponent;
  while (e > 0n) {
    if ((e & 1n) === 1n) result = (result * b) % modulus;
    b = (b * b) % modulus;
    e >>= 1n;
  }
  return result;
}

const modInverse = (a: bigint): bigint => modPow(a, P - 2n, P);

const D = mod(-121665n * modInverse(121666n));
const SQRT_MINUS_ONE = modPow(2n, (P - 1n) / 4n, P);

type Point = readonly [bigint, bigint];

function littleEndian(bytes: Uint8Array): bigint {
  let v = 0n;
  for (let i = bytes.length - 1; i >= 0; i--) v = (v << 8n) | BigInt(bytes[i] as number);
  return v;
}

/** Decodes a 32-byte point encoding (RFC 8032 section 5.1.3), or null when it is not a canonical encoding of a curve point. */
function decode(encoded: Uint8Array): Point | null {
  if (encoded.length !== ED25519_PUBLIC_KEY_BYTES) return null;
  const bytes = Uint8Array.from(encoded);
  const sign = (bytes[31] as number) >> 7;
  bytes[31] = (bytes[31] as number) & 0x7f;
  const y = littleEndian(bytes);
  if (y >= P) return null;
  const y2 = (y * y) % P;
  const u = mod(y2 - 1n);
  const v = (D * y2 + 1n) % P;
  const x2 = (u * modInverse(v)) % P;
  if (x2 === 0n) return sign === 1 ? null : [0n, y];
  let x = modPow(x2, (P + 3n) / 8n, P);
  if (mod(x * x - x2) !== 0n) {
    x = (x * SQRT_MINUS_ONE) % P;
    if (mod(x * x - x2) !== 0n) return null;
  }
  if ((x & 1n) !== BigInt(sign)) x = P - x;
  return [x, y];
}

/** Complete twisted Edwards addition (a = -1). */
function add(a: Point, b: Point): Point {
  const [x1, y1] = a;
  const [x2, y2] = b;
  const t = (((((D * x1) % P) * x2) % P) * y1 * y2) % P;
  const x3 = (((x1 * y2 + y1 * x2) % P) * modInverse(1n + t)) % P;
  const y3 = (mod(y1 * y2 + x1 * x2) * modInverse(mod(1n - t))) % P;
  return [x3, y3];
}

function hasSmallOrder(point: Point): boolean {
  let q = point;
  for (let i = 0; i < 3; i++) q = add(q, q);
  return q[0] === 0n && q[1] === 1n;
}

/** Whether `encoded` is a canonical encoding of a curve point that does not have small order: the only public keys `verifyEd25519Strict` accepts. */
export function isAcceptableEd25519PublicKey(encoded: Uint8Array): boolean {
  const point = decode(encoded);
  return point !== null && !hasSmallOrder(point);
}

const SPKI_PREFIX = Buffer.from('302a300506032b6570032100', 'hex');

/** Verifies `signature` by `publicKey` over `message` with every strictness check above. Never throws on malformed input. */
export function verifyEd25519Strict(message: Uint8Array, signature: Uint8Array, publicKey: Uint8Array): boolean {
  if (publicKey.length !== ED25519_PUBLIC_KEY_BYTES || signature.length !== ED25519_SIGNATURE_BYTES) return false;
  if (!isAcceptableEd25519PublicKey(publicKey)) return false;
  const r = decode(signature.subarray(0, ED25519_PUBLIC_KEY_BYTES));
  if (r === null || hasSmallOrder(r)) return false;
  if (littleEndian(signature.subarray(ED25519_PUBLIC_KEY_BYTES)) >= L) return false;
  try {
    const key = createPublicKey({ key: Buffer.concat([SPKI_PREFIX, publicKey]), format: 'der', type: 'spki' });
    return cryptoVerify(null, message, key, signature);
  } catch {
    // A library error on input that passed the checks above is a failed verification.
    return false;
  }
}
