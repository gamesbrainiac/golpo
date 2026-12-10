// Ed25519 signing keys for `golpo-plugin keygen` and `sign` (REF-108).
//
// Key id: `ed25519:` + the 32-byte public key in unpadded base64url, exactly as
// the app derives it (packages/golpo_plugin_host/lib/src/install/publisher_keys.dart).
//
// Private key formats accepted by `sign` (file or GOLPO_PLUGIN_KEY):
// * PKCS#8 PEM (`-----BEGIN PRIVATE KEY-----`), what keygen writes and what
//   `openssl genpkey -algorithm ed25519` writes;
// * the 32-byte RFC 8032 seed as 64 lowercase hex digits, the `--seed-file`
//   format of tools/plugin-fixtures/bin/sign_revocation_list.dart, so one
//   offline key file serves both tools.
//
// Hygiene (each rule is tested in test/sign.test.ts):
// * no error message, warning or output ever contains key material or the text
//   it was read from; messages are fixed text plus public facts (paths, modes,
//   key ids);
// * a key file readable or writable by group or others is refused (POSIX); on
//   Windows modes do not exist and a warning says so;
// * keygen creates the private key with an exclusive, no-follow open and mode
//   0600, so an existing file or symlink is never overwritten or followed;
// * there is no command-line option that takes key material;
// * key bytes are parsed from Buffers we own (no string copies) and those
//   Buffers are zeroed after use. Best effort: Node keeps its own copy inside
//   the KeyObject (native memory, freed by the garbage collector, not
//   clearable from JavaScript), and a key passed in the environment is a
//   JavaScript string that cannot be cleared either.
import {
  createPrivateKey,
  createPublicKey,
  type KeyObject,
  randomBytes,
  sign as cryptoSign,
  verify as cryptoVerify,
} from 'node:crypto';
import { closeSync, constants, fchmodSync, fstatSync, openSync, readSync, unlinkSync, writeSync, fsyncSync } from 'node:fs';

/** The environment variable that may hold the private key (for CI). */
export const KEY_ENV = 'GOLPO_PLUGIN_KEY';

/** Largest key file read, in bytes (a PEM Ed25519 key is 119 bytes). */
export const MAX_KEY_FILE_BYTES = 4096;

/** Prefix of every key id. */
export const KEY_ID_PREFIX = 'ed25519:';

/** A key problem. The message is safe to print: it never contains key material. */
export class KeyError extends Error {
  override readonly name = 'KeyError';
}

/** A loaded private key. Only the public half is readable. */
export interface SigningKey {
  /** `ed25519:<base64url public key>`. */
  readonly keyId: string;
  /** The raw public key in unpadded base64url. */
  readonly publicKey: string;
  /** The 64-byte Ed25519 signature of `message` (RFC 8032, deterministic). */
  sign(message: Uint8Array): Uint8Array;
}

// DER prefixes of an Ed25519 PKCS#8 private key (RFC 8410) and SPKI public key.
const PKCS8_PREFIX = Buffer.from('302e020100300506032b657004220420', 'hex');
const SPKI_PREFIX = Buffer.from('302a300506032b6570032100', 'hex');
const SEED_BYTES = 32;

const PEM_BEGIN = Buffer.from('-----BEGIN PRIVATE KEY-----', 'latin1');
const PEM_END = Buffer.from('-----END PRIVATE KEY-----', 'latin1');
const PEM_ENCRYPTED = Buffer.from('-----BEGIN ENCRYPTED PRIVATE KEY-----', 'latin1');
const PEM_ANY = Buffer.from('-----BEGIN ', 'latin1');

const B64 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
/** Value of each byte as a base64 digit, -1 when it is not one. */
const B64_VALUE = Int8Array.from({ length: 256 }, (_, c) => B64.indexOf(String.fromCharCode(c)));

/** The key id of a raw 32-byte public key. */
export function keyIdOf(publicKey: Uint8Array): string {
  if (publicKey.length !== 32) throw new KeyError('an Ed25519 public key is 32 bytes');
  return `${KEY_ID_PREFIX}${Buffer.from(publicKey).toString('base64url')}`;
}

const isSpace = (b: number): boolean => b === 0x20 || b === 0x09 || b === 0x0a || b === 0x0d;

function trim(bytes: Uint8Array): Uint8Array {
  let start = 0;
  let end = bytes.length;
  while (start < end && isSpace(bytes[start] as number)) start++;
  while (end > start && isSpace(bytes[end - 1] as number)) end--;
  return bytes.subarray(start, end);
}

function startsWith(bytes: Uint8Array, prefix: Uint8Array, at = 0): boolean {
  if (at + prefix.length > bytes.length) return false;
  for (let i = 0; i < prefix.length; i++) if (bytes[at + i] !== prefix[i]) return false;
  return true;
}

function indexOf(bytes: Uint8Array, needle: Uint8Array, from: number): number {
  for (let i = from; i + needle.length <= bytes.length; i++) if (startsWith(bytes, needle, i)) return i;
  return -1;
}

/** 64 lowercase hex digits to 32 bytes, or null. Works on bytes, never on a string. */
function hexSeed(text: Uint8Array): Buffer | null {
  if (text.length !== SEED_BYTES * 2) return null;
  const out = Buffer.alloc(SEED_BYTES);
  const nibble = (c: number): number => (c >= 0x30 && c <= 0x39 ? c - 0x30 : c >= 0x61 && c <= 0x66 ? c - 0x57 : -1);
  for (let i = 0; i < SEED_BYTES; i++) {
    const hi = nibble(text[2 * i] as number);
    const lo = nibble(text[2 * i + 1] as number);
    if (hi < 0 || lo < 0) {
      out.fill(0);
      return null;
    }
    out[i] = (hi << 4) | lo;
  }
  return out;
}

/** Strict base64 (with optional line breaks) to bytes, or null. Works on bytes. */
function base64Decode(text: Uint8Array): Buffer | null {
  const values: number[] = [];
  let padding = 0;
  for (const c of text) {
    if (isSpace(c)) continue;
    if (c === 0x3d) {
      padding++;
      continue;
    }
    if (padding > 0) return null;
    const v = B64_VALUE[c] ?? -1;
    if (v < 0) return null;
    values.push(v);
  }
  if (padding > 2 || (values.length + padding) % 4 !== 0) return null;
  const out = Buffer.alloc(Math.floor((values.length * 6) / 8));
  let acc = 0;
  let bits = 0;
  let o = 0;
  for (const v of values) {
    acc = ((acc << 6) | v) & 0xffffff;
    bits += 6;
    if (bits >= 8) {
      bits -= 8;
      out[o++] = (acc >> bits) & 0xff;
    }
  }
  values.fill(0);
  acc = 0;
  return out;
}

/** Bytes to base64 in a Buffer we own (no string holding the data). */
function base64Encode(data: Uint8Array): Buffer {
  const out = Buffer.alloc(Math.ceil(data.length / 3) * 4);
  let o = 0;
  for (let i = 0; i < data.length; i += 3) {
    const a = data[i] as number;
    const b = i + 1 < data.length ? (data[i + 1] as number) : 0;
    const c = i + 2 < data.length ? (data[i + 2] as number) : 0;
    const n = (a << 16) | (b << 8) | c;
    out[o++] = B64.charCodeAt((n >> 18) & 63);
    out[o++] = B64.charCodeAt((n >> 12) & 63);
    out[o++] = i + 1 < data.length ? B64.charCodeAt((n >> 6) & 63) : 0x3d;
    out[o++] = i + 2 < data.length ? B64.charCodeAt(n & 63) : 0x3d;
  }
  return out;
}

const NOT_A_KEY =
  'the key is not an Ed25519 private key: expected PKCS#8 PEM ("-----BEGIN PRIVATE KEY-----", as written by ' +
  '`golpo-plugin keygen`) or a 32-byte seed as 64 lowercase hex digits';

/** The PKCS#8 DER inside one PEM block, or a KeyError. */
function pemToDer(text: Uint8Array): Buffer {
  if (startsWith(text, PEM_ENCRYPTED)) {
    throw new KeyError('encrypted private keys are not supported; decrypt it into a file only you can read');
  }
  if (!startsWith(text, PEM_BEGIN)) {
    throw new KeyError(`${NOT_A_KEY} (the PEM block is of another type)`);
  }
  const end = indexOf(text, PEM_END, PEM_BEGIN.length);
  if (end < 0 || trim(text.subarray(end + PEM_END.length)).length !== 0) throw new KeyError(NOT_A_KEY);
  const der = base64Decode(text.subarray(PEM_BEGIN.length, end));
  if (der === null) throw new KeyError(NOT_A_KEY);
  return der;
}

function publicKeyBytes(privateKey: KeyObject): Buffer {
  const spki = createPublicKey(privateKey).export({ format: 'der', type: 'spki' });
  if (spki.length !== SPKI_PREFIX.length + 32 || !startsWith(spki, SPKI_PREFIX)) {
    throw new KeyError('the key has an unexpected public key encoding');
  }
  return spki.subarray(SPKI_PREFIX.length);
}

function signingKeyOf(privateKey: KeyObject): SigningKey {
  if (privateKey.type !== 'private' || privateKey.asymmetricKeyType !== 'ed25519') {
    throw new KeyError(`${NOT_A_KEY} (it is a key of another algorithm)`);
  }
  const publicKey = createPublicKey(privateKey);
  const raw = publicKeyBytes(privateKey);
  const keyId = keyIdOf(raw);
  return {
    keyId,
    publicKey: raw.toString('base64url'),
    sign(message: Uint8Array): Uint8Array {
      const signature = cryptoSign(null, message, privateKey);
      // Never hand out a signature that does not verify (fault or misuse).
      if (signature.length !== 64 || !cryptoVerify(null, message, publicKey, signature)) {
        throw new KeyError('the signature did not verify with the key that made it');
      }
      return new Uint8Array(signature);
    },
  };
}

/**
 * The signing key held in `material` (PKCS#8 PEM or 64 hex digits, surrounding whitespace
 * allowed). Throws KeyError without echoing the input. Intermediate copies are zeroed; the
 * caller zeroes `material`.
 */
export function signingKeyFromBytes(material: Uint8Array): SigningKey {
  const text = trim(material);
  let der: Buffer | null = null;
  try {
    const seed = hexSeed(text);
    if (seed !== null) {
      der = Buffer.concat([PKCS8_PREFIX, seed]);
      seed.fill(0);
    } else if (startsWith(text, PEM_ANY)) {
      der = pemToDer(text);
    } else {
      throw new KeyError(NOT_A_KEY);
    }
    return keyFromDer(der);
  } finally {
    der?.fill(0);
  }
}

/** The signing key of a PKCS#8 DER buffer (not zeroed here). */
function keyFromDer(der: Buffer): SigningKey {
  let privateKey: KeyObject;
  try {
    privateKey = createPrivateKey({ key: der, format: 'der', type: 'pkcs8' });
  } catch {
    // Node's message can quote decoder internals; report fixed text only.
    throw new KeyError(NOT_A_KEY);
  }
  return signingKeyOf(privateKey);
}

/**
 * A path for messages. Only paths that exist are shown: a value that names nothing could be key
 * material pasted where a path belongs, so errors about missing files do not repeat it.
 */
export function showPath(path: string): string {
  return JSON.stringify(path);
}

/** Said instead of a path that does not exist. */
export const PATH_NOT_SHOWN = '(the path is not repeated, in case it is key material pasted by mistake)';

export interface ReadKeyOptions {
  /** Defaults to process.platform; tests pass 'win32' to check the Windows path. */
  readonly platform?: NodeJS.Platform;
}

export interface LoadedKey {
  readonly key: SigningKey;
  /** Warnings to print (never key material). */
  readonly warnings: readonly string[];
}

/**
 * Reads a private key file. Refuses (POSIX) a file that group or others may read or write,
 * anything but a regular file, and files over MAX_KEY_FILE_BYTES. The open file descriptor is
 * checked (fstat), so the checked file is the one read.
 */
export function readKeyFile(path: string, options: ReadKeyOptions = {}): LoadedKey {
  const platform = options.platform ?? process.platform;
  let fd: number;
  try {
    fd = openSync(path, constants.O_RDONLY);
  } catch (error) {
    const code = (error as NodeJS.ErrnoException).code;
    throw new KeyError(
      code === 'ENOENT'
        ? `the key file does not exist ${PATH_NOT_SHOWN}`
        : `the key file cannot be opened (${code ?? 'error'}) ${PATH_NOT_SHOWN}`,
    );
  }
  const shown = showPath(path);
  let buffer: Buffer | null = null;
  try {
    const stat = fstatSync(fd);
    if (!stat.isFile()) throw new KeyError(`key file ${shown} is not a regular file`);
    const warnings: string[] = [];
    if (platform === 'win32') {
      warnings.push(
        `file permissions are not checked on Windows: make sure only you can read the key file ${shown}`,
      );
    } else if ((stat.mode & 0o077) !== 0) {
      const mode = (stat.mode & 0o777).toString(8).padStart(3, '0');
      throw new KeyError(
        `key file ${shown} can be read or written by other users (mode ${mode}); ` +
          `make it readable only by you with: chmod 600 ${shown}`,
      );
    }
    if (stat.size > MAX_KEY_FILE_BYTES) {
      throw new KeyError(`key file ${shown} is larger than ${MAX_KEY_FILE_BYTES} bytes; it is not a key`);
    }
    buffer = Buffer.alloc(MAX_KEY_FILE_BYTES + 1);
    let length = 0;
    for (;;) {
      const n = readSync(fd, buffer, length, buffer.length - length, null);
      if (n === 0) break;
      length += n;
      if (length > MAX_KEY_FILE_BYTES) {
        throw new KeyError(`key file ${shown} is larger than ${MAX_KEY_FILE_BYTES} bytes; it is not a key`);
      }
    }
    return { key: signingKeyFromBytes(buffer.subarray(0, length)), warnings };
  } finally {
    buffer?.fill(0);
    closeSync(fd);
  }
}

export interface ResolveKeyOptions extends ReadKeyOptions {
  /** The `--key` path, if given. */
  readonly keyFile?: string | undefined;
  /** The environment to read KEY_ENV from. */
  readonly env: Readonly<Record<string, string | undefined>>;
}

export const MISSING_KEY_MESSAGE =
  `no signing key: pass --key <file> (a key file from \`golpo-plugin keygen\`) or set the ` +
  `${KEY_ENV} environment variable to the contents of a key file (for CI secrets). ` +
  'A key is never accepted as a command-line value.';

/** The key from `--key` or from KEY_ENV (an empty variable counts as unset); exactly one source. */
export function resolveSigningKey(options: ResolveKeyOptions): LoadedKey & { readonly source: 'file' | 'env' } {
  const fromEnv = options.env[KEY_ENV];
  const hasEnv = fromEnv !== undefined && fromEnv !== '';
  if (options.keyFile !== undefined && hasEnv) {
    throw new KeyError(`both --key and ${KEY_ENV} are set; use exactly one key source`);
  }
  if (options.keyFile !== undefined) {
    return { ...readKeyFile(options.keyFile, options), source: 'file' };
  }
  if (hasEnv) {
    const bytes = Buffer.from(fromEnv, 'utf8');
    try {
      return { key: signingKeyFromBytes(bytes), warnings: [], source: 'env' };
    } catch (error) {
      if (error instanceof KeyError) throw new KeyError(`${KEY_ENV}: ${error.message}`);
      throw error;
    } finally {
      bytes.fill(0);
    }
  }
  throw new KeyError(MISSING_KEY_MESSAGE);
}

export interface KeygenOptions {
  /** Where to write the private key; the public key id goes to `<out>.pub`. */
  readonly out: string;
  readonly platform?: NodeJS.Platform;
}

export interface KeygenResult {
  readonly keyId: string;
  readonly publicKey: string;
  readonly privateKeyPath: string;
  readonly publicKeyPath: string;
  readonly warnings: readonly string[];
}

/** Creates `path` exclusively (never following or replacing an existing file or symlink). */
function createExclusive(path: string, mode: number): number {
  const flags = constants.O_WRONLY | constants.O_CREAT | constants.O_EXCL | (constants.O_NOFOLLOW ?? 0);
  try {
    return openSync(path, flags, mode);
  } catch (error) {
    const code = (error as NodeJS.ErrnoException).code;
    if (code === 'EEXIST' || code === 'ELOOP') {
      throw new KeyError(
        `${showPath(path)} already exists; keygen never replaces a file. Choose another --out path or move the old key away yourself`,
      );
    }
    throw new KeyError(`cannot create the key file (${code ?? 'error'}) ${PATH_NOT_SHOWN}`);
  }
}

function writeAll(fd: number, data: Uint8Array): void {
  let offset = 0;
  while (offset < data.length) offset += writeSync(fd, data, offset, data.length - offset);
  fsyncSync(fd);
}

/** Generates an Ed25519 key pair and writes the private key (mode 0600) and `<out>.pub`. */
export function keygen(options: KeygenOptions): KeygenResult {
  const platform = options.platform ?? process.platform;
  const privatePath = options.out;
  const publicPath = `${options.out}.pub`;
  const warnings: string[] = [];

  const privateFd = createExclusive(privatePath, 0o600);
  let publicFd: number | null = null;
  let seed: Buffer | null = null;
  let der: Buffer | null = null;
  let body: Buffer | null = null;
  let pem: Buffer | null = null;
  let done = false;
  try {
    publicFd = createExclusive(publicPath, 0o644);
    if (platform !== 'win32') {
      // The umask can only remove bits; set the mode explicitly anyway and check it.
      fchmodSync(privateFd, 0o600);
      if ((fstatSync(privateFd).mode & 0o077) !== 0) {
        throw new KeyError(`could not restrict ${showPath(privatePath)} to its owner`);
      }
    } else {
      warnings.push(
        `file permissions are not restricted on Windows: keep ${showPath(privatePath)} in a folder only you can read`,
      );
    }
    seed = randomBytes(SEED_BYTES);
    der = Buffer.concat([PKCS8_PREFIX, seed]);
    const key = keyFromDer(der);
    body = base64Encode(der);
    pem = Buffer.concat([PEM_BEGIN, Buffer.from('\n'), body, Buffer.from('\n'), PEM_END, Buffer.from('\n')]);
    writeAll(privateFd, pem);
    writeAll(publicFd, Buffer.from(`${key.keyId}\n`, 'latin1'));
    done = true;
    return { keyId: key.keyId, publicKey: key.publicKey, privateKeyPath: privatePath, publicKeyPath: publicPath, warnings };
  } finally {
    seed?.fill(0);
    der?.fill(0);
    body?.fill(0);
    pem?.fill(0);
    closeSync(privateFd);
    if (publicFd !== null) closeSync(publicFd);
    if (!done) {
      for (const path of [privatePath, ...(publicFd !== null ? [publicPath] : [])]) {
        try {
          unlinkSync(path);
        } catch {
          // Already gone; nothing else to clean up.
        }
      }
    }
  }
}
