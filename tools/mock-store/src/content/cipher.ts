import { createCipheriv, createHash } from 'node:crypto';
import type { Quality } from '../catalogue/audio.ts';

/**
 * AES-256-CTR exactly as the app decrypts it (`ContentKeyScheme.aes256Ctr` in golpo_core: the IV is the full
 * 16 byte initial counter block, incremented as one 128-bit big-endian integer per 16 byte block; this is also
 * what node:crypto's `aes-256-ctr` and OpenSSL do).
 *
 * IV layout of one file of a purchase (all files of a purchase share the purchase's content key):
 *
 * ```text
 * bytes 0..3   IV prefix: HKDF output, the same for every file of the purchase
 * byte  4      quality code: 1 standard, 2 high
 * bytes 5..7   chapter index, 0-based, unsigned 24-bit big-endian
 * bytes 8..15  block counter, starts at 0
 * ```
 *
 * Why counter ranges of two files can never overlap under one key: a file of n bytes uses the counter blocks
 * IV + 0 .. IV + ceil(n / 16) - 1. Files are at most MAX_FILE_BYTES = 2^36 bytes (the app's `maxDownloadBytes`),
 * so at most 2^32 blocks, and the low 64 bits (which start at 0) never reach 2^64: no carry ever reaches bytes
 * 0..7. Bytes 0..7 therefore stay constant over a whole file, and they differ between any two files of a purchase
 * because (quality, chapter) differ in bytes 4..7. Two distinct files thus use disjoint counter sets, and no file
 * wraps the 128-bit counter. Files of different purchases use different keys.
 */

export const IV_BYTES = 16;
export const BLOCK_BYTES = 16;

/** Largest file the scheme encrypts: the app's `ContractLimits.maxDownloadBytes` (64 GiB). */
export const MAX_FILE_BYTES = 2 ** 36;

/** Largest chapter index that fits bytes 5..7. */
export const MAX_CHAPTER_INDEX = 0xffffff;

export const QUALITY_CODES: Readonly<Record<Quality, number>> = { standard: 1, high: 2 };

/** One file of a title: a chapter in one quality. `chapterIndex` is 0-based. */
export interface FileRef {
  readonly quality: Quality;
  readonly chapterIndex: number;
}

/** The 16 byte initial counter block of `file`, given the purchase's 4 byte IV prefix. */
export function fileIv(prefix: Buffer, file: FileRef): Buffer {
  if (prefix.length !== 4) throw new RangeError('the IV prefix is 4 bytes');
  const code = QUALITY_CODES[file.quality];
  if (code === undefined) throw new RangeError('unknown quality');
  if (!Number.isInteger(file.chapterIndex) || file.chapterIndex < 0 || file.chapterIndex > MAX_CHAPTER_INDEX) {
    throw new RangeError('chapter index out of range');
  }
  const iv = Buffer.alloc(IV_BYTES);
  prefix.copy(iv, 0);
  iv[4] = code;
  iv.writeUIntBE(file.chapterIndex, 5, 3);
  return iv;
}

const TWO_128 = 1n << 128n;

/** The counter block for block `blockIndex` of a file whose initial counter block is `iv` (128-bit add, mod 2^128). */
export function counterAt(iv: Buffer, blockIndex: number): Buffer {
  if (iv.length !== IV_BYTES) throw new RangeError('the IV is 16 bytes');
  if (!Number.isSafeInteger(blockIndex) || blockIndex < 0) throw new RangeError('block index out of range');
  const value = (BigInt(`0x${iv.toString('hex')}`) + BigInt(blockIndex)) % TWO_128;
  return Buffer.from(value.toString(16).padStart(32, '0'), 'hex');
}

const CHUNK_BYTES = 64 * 1024;

/**
 * Encrypts bytes `start` to `end` (inclusive) of `plain` without touching the bytes before `start`: the cipher
 * starts at counter block `start / 16` and discards the first `start % 16` keystream bytes. Yields the ciphertext
 * in chunks of at most 64 KiB, so a caller can stream or hash it without holding it whole.
 */
export function* encryptRange(key: Buffer, iv: Buffer, plain: Uint8Array, start: number, end: number): Generator<Buffer> {
  if (key.length !== 32) throw new RangeError('the content key is 32 bytes');
  if (plain.length > MAX_FILE_BYTES) throw new RangeError('file larger than the scheme allows');
  if (!Number.isSafeInteger(start) || !Number.isSafeInteger(end) || start < 0 || end < start - 1 || end >= plain.length) {
    throw new RangeError('range out of bounds');
  }
  const cipher = createCipheriv('aes-256-ctr', key, counterAt(iv, Math.floor(start / BLOCK_BYTES)));
  const skip = start % BLOCK_BYTES;
  if (skip > 0) cipher.update(Buffer.alloc(skip));
  for (let at = start; at <= end; at += CHUNK_BYTES) {
    yield cipher.update(plain.subarray(at, Math.min(end + 1, at + CHUNK_BYTES)));
  }
  cipher.final();
}

/** The whole ciphertext of `plain` (tests and small files; servers stream `encryptRange`). */
export function encryptAll(key: Buffer, iv: Buffer, plain: Uint8Array): Buffer {
  return Buffer.concat([...encryptRange(key, iv, plain, 0, plain.length - 1)]);
}

/** Size and SHA-256 (lower-case hex) of the ciphertext, hashed chunk by chunk as it is produced. */
export function ciphertextDigest(key: Buffer, iv: Buffer, plain: Uint8Array): { sizeBytes: number; sha256: string } {
  const hash = createHash('sha256');
  let size = 0;
  for (const chunk of encryptRange(key, iv, plain, 0, plain.length - 1)) {
    hash.update(chunk);
    size += chunk.length;
  }
  return { sizeBytes: size, sha256: hash.digest('hex') };
}
