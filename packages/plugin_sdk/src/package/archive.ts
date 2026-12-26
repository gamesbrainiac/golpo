// Reading and writing `.golpo` archives.
//
// The reader is a port of the app's strict archive reader
// (packages/golpo_plugin_host/lib/src/install/archive_reader.dart, package_staging.dart):
// the same container rules, the same checks in the same order, the same error codes. The
// archive is treated as hostile: it is read from memory (the caller bounds the read at
// `maxArchiveBytes`), nothing is extracted to disk, every offset and size is checked before it
// is used, and inflation is bounded by the size the entry declares.
//
// The container is a plain single-disk zip in one canonical layout: local headers and data
// tile the file from offset 0, then the central directory, then one end record that ends the
// file (no comment, no trailing bytes); every central field equals its local copy; methods
// stored (0) and deflate (8) only; no encryption, data descriptors, zip64, entry comments or
// unknown flags; version needed at most 2.0.
//
// The writer produces that layout deterministically: entries in the fixed order manifest,
// bundle, icon, signature; every entry STORED (method 0), so that the bytes do not depend on
// the zlib build of the Node.js that runs the tool; version needed 1.0, version made by
// Unix/2.0, DOS time 00:00:00 and date 1980-01-01, Unix regular-file mode 0644, no flags, no
// extra fields, no comments. The same inputs give the same bytes on any machine.
import { inflateRawSync } from 'node:zlib';
import { makeError, type PackageError } from '../manifest/errors.js';
import { decodeStrictJson, StrictJsonError } from '../manifest/strict-json.js';
import { getLimits } from '../policy/limits.js';

export const MANIFEST_ENTRY = 'manifest.json';
export const SIGNATURE_ENTRY = 'signature';

/** The files of a package, as read from an archive or gathered from a plugin directory. */
export interface PackageFiles {
  readonly manifest: Uint8Array;
  readonly bundleName: string;
  readonly bundle: Uint8Array;
  readonly iconName?: string;
  readonly icon?: Uint8Array;
  readonly signature?: Uint8Array;
}

/** A rejected archive: the error that stopped the read (the app's reader stops at the first). */
export class ArchiveError extends Error {
  override readonly name = 'ArchiveError';
  constructor(readonly error: PackageError) {
    super(`${error.code}: ${error.detail}`);
  }
}

export type ReadResult =
  | { readonly ok: true; readonly files: PackageFiles }
  | { readonly ok: false; readonly error: PackageError };

// ---------------------------------------------------------------- names

const FLAT_FILE_NAME = /^[A-Za-z0-9][A-Za-z0-9._-]*$/;

/** A single flat file name that may be staged: ASCII `[A-Za-z0-9._-]`, starting with a letter or digit, within the name length limit. */
export function isFlatPackageFileName(name: string): boolean {
  return name.length <= getLimits().package.maxPackageFileNameLength && FLAT_FILE_NAME.test(name);
}

/** Whether `name` is, ignoring case, one of the fixed package file names that a bundle or icon may not take. */
export function isReservedPackageFileName(name: string): boolean {
  const lower = name.toLowerCase();
  return lower === MANIFEST_ENTRY || lower === SIGNATURE_ENTRY;
}

/** Control, bidirectional-formatting and zero-width characters. */
function isForbiddenNameRune(r: number): boolean {
  return (
    r < 0x20 ||
    (r >= 0x7f && r <= 0x9f) ||
    (r >= 0x200b && r <= 0x200f) ||
    (r >= 0x202a && r <= 0x202e) ||
    (r >= 0x2066 && r <= 0x2069) ||
    r === 0xfeff
  );
}

/** Renders a name for an error field: control and invisible characters are escaped. */
export function printableName(name: string): string {
  let out = '';
  for (const ch of name) {
    const cp = ch.codePointAt(0) as number;
    out += isForbiddenNameRune(cp) ? `\\u{${cp.toString(16)}}` : ch;
  }
  return out;
}

const fail = (code: Parameters<typeof makeError>[0], init: Parameters<typeof makeError>[1]): never => {
  throw new ArchiveError(makeError(code, init));
};

const unreadable = (why: string, field?: string): never =>
  fail('package.unreadable', { ...(field === undefined ? {} : { field: printableName(field) }), detail: why });

const unsafePath = (name: string, why: string): never =>
  fail('package.unsafe-path', { field: printableName(name), detail: why });

const unexpectedEntry = (name: string, why: string): never =>
  fail('package.unexpected-entry', { field: printableName(name), detail: why });

// ---------------------------------------------------------------- content checks

const PNG_MAGIC = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];

/** Archive, compressed-stream and native-binary signatures that must never start a package entry. */
const FORBIDDEN_MAGIC: readonly (readonly [string, readonly number[], number])[] = [
  ['zip archive', [0x50, 0x4b, 0x03, 0x04], 0],
  ['zip archive', [0x50, 0x4b, 0x05, 0x06], 0],
  ['zip archive', [0x50, 0x4b, 0x07, 0x08], 0],
  ['gzip stream', [0x1f, 0x8b], 0],
  ['bzip2 stream', [0x42, 0x5a, 0x68], 0],
  ['xz stream', [0xfd, 0x37, 0x7a, 0x58, 0x5a, 0x00], 0],
  ['7z archive', [0x37, 0x7a, 0xbc, 0xaf, 0x27, 0x1c], 0],
  ['rar archive', [0x52, 0x61, 0x72, 0x21, 0x1a, 0x07], 0],
  ['zstd stream', [0x28, 0xb5, 0x2f, 0xfd], 0],
  ['lz4 stream', [0x04, 0x22, 0x4d, 0x18], 0],
  ['cab archive', [0x4d, 0x53, 0x43, 0x46], 0],
  ['ar archive', [0x21, 0x3c, 0x61, 0x72, 0x63, 0x68, 0x3e, 0x0a], 0],
  ['tar archive', [0x75, 0x73, 0x74, 0x61, 0x72], 257],
  ['ELF binary', [0x7f, 0x45, 0x4c, 0x46], 0],
  ['Mach-O binary', [0xfe, 0xed, 0xfa, 0xce], 0],
  ['Mach-O binary', [0xfe, 0xed, 0xfa, 0xcf], 0],
  ['Mach-O binary', [0xce, 0xfa, 0xed, 0xfe], 0],
  ['Mach-O binary', [0xcf, 0xfa, 0xed, 0xfe], 0],
  ['Mach-O universal binary', [0xca, 0xfe, 0xba, 0xbe], 0],
  ['WebAssembly module', [0x00, 0x61, 0x73, 0x6d], 0],
  ['Dalvik executable', [0x64, 0x65, 0x78, 0x0a], 0],
];

/** Bytes of an entry the content checks look at (the app's `archiveHeadBytes`). */
const HEAD_BYTES = 512;

function startsWith(head: Uint8Array, magic: readonly number[], at = 0): boolean {
  if (head.length < at + magic.length) return false;
  return magic.every((byte, i) => head[at + i] === byte);
}

function isSvgStart(head: Uint8Array): boolean {
  let i = startsWith(head, [0xef, 0xbb, 0xbf]) ? 3 : 0;
  while (i < head.length && [0x20, 0x09, 0x0a, 0x0d].includes(head[i] as number)) i++;
  return i < head.length && head[i] === 0x3c;
}

/** Content checks on the first bytes of an entry: no nested archive or native binary anywhere, icons must be PNG or SVG. */
export function checkEntryContent(name: string, data: Uint8Array, role: 'manifest' | 'bundle' | 'icon' | 'signature'): void {
  const head = data.subarray(0, HEAD_BYTES);
  for (const [kind, magic, at] of FORBIDDEN_MAGIC) {
    if (startsWith(head, magic, at)) unexpectedEntry(name, `the entry is a ${kind}, which a package cannot hold`);
  }
  if (role === 'icon') {
    const ok = name.endsWith('.png') ? startsWith(head, PNG_MAGIC) : isSvgStart(head);
    if (!ok) unexpectedEntry(name, 'the icon is not a PNG or SVG image');
  }
}

/**
 * The `bundle.file` and `icon.file` strings of a manifest read strictly, then checked for shape
 * (the app's `readManifestFileNames` and `checkPackageFileNames`). Throws ArchiveError.
 */
export function manifestFileNames(manifest: Uint8Array): { bundle: string; icon?: string } {
  let json;
  try {
    json = decodeStrictJson(manifest);
  } catch (e) {
    if (e instanceof StrictJsonError) throw new ArchiveError(e.error);
    throw e;
  }
  if (!(json instanceof Map)) fail('manifest.malformed', { detail: 'top level is not an object' });
  const section = (name: string, required: boolean): string | undefined => {
    if (!(json instanceof Map) || !json.has(name)) {
      if (!required) return undefined;
      return fail('manifest.missing-field', { field: name });
    }
    const value = json.get(name);
    if (!(value instanceof Map)) return fail('manifest.invalid-field', { field: name, detail: 'expected an object' });
    const field = `${name}.file`;
    if (!value.has('file')) return fail('manifest.missing-field', { field });
    const file = value.get('file');
    if (typeof file !== 'string') return fail('manifest.invalid-field', { field, detail: 'expected a string' });
    return file;
  };
  const bundle = section('bundle', true) as string;
  const icon = section('icon', false);
  if (!isFlatPackageFileName(bundle) || !bundle.endsWith('.js') || isReservedPackageFileName(bundle)) {
    fail('package.bundle-path-invalid', {
      field: 'bundle.file',
      value: bundle,
      detail: 'the bundle must be a single file name ending in .js beside the manifest',
    });
  }
  if (
    icon !== undefined &&
    (!isFlatPackageFileName(icon) ||
      !(icon.endsWith('.png') || icon.endsWith('.svg')) ||
      isReservedPackageFileName(icon) ||
      icon.toLowerCase() === bundle.toLowerCase())
  ) {
    fail('manifest.invalid-field', {
      field: 'icon.file',
      value: icon,
      detail: 'the icon must be a single file name ending in .png or .svg, different from the bundle',
    });
  }
  return icon === undefined ? { bundle } : { bundle, icon };
}

// ---------------------------------------------------------------- zip model

const SIG_LOCAL = 0x04034b50;
const SIG_CENTRAL = 0x02014b50;
const SIG_END = 0x06054b50;
const SIG_ZIP64_LOCATOR = 0x07064b50;
const EOCD_SIZE = 22;
const CENTRAL_SIZE = 46;
const LOCAL_SIZE = 30;
const METHOD_STORED = 0;
const METHOD_DEFLATE = 8;
const FLAG_ENCRYPTED = 0x0001;
const FLAG_DATA_DESCRIPTOR = 0x0008;
const FLAG_STRONG_ENCRYPTION = 0x0040;
const FLAG_UTF8 = 0x0800;
const FLAG_MASKED_HEADERS = 0x2000;
/** Flags an entry may carry: deflate options (bits 1, 2) and UTF-8 names. */
const ALLOWED_FLAGS = 0x0006 | FLAG_UTF8;
const MAX_VERSION_NEEDED = 20;
const EXTRA_ZIP64 = 0x0001;
const EXTRA_AES = 0x9901;

interface Entry {
  readonly name: string;
  readonly nameBytes: Buffer;
  readonly versionNeeded: number;
  readonly flags: number;
  readonly method: number;
  readonly crc32: number;
  readonly compressedSize: number;
  readonly uncompressedSize: number;
  readonly localOffset: number;
  dataOffset: number;
}

const CRC_TABLE = ((): Uint32Array => {
  const table = new Uint32Array(256);
  for (let n = 0; n < 256; n++) {
    let c = n;
    for (let k = 0; k < 8; k++) c = (c & 1) !== 0 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
    table[n] = c >>> 0;
  }
  return table;
})();

/** CRC-32 (ISO-HDLC). */
export function crc32(bytes: Uint8Array): number {
  let c = 0xffffffff;
  for (let i = 0; i < bytes.length; i++) c = (CRC_TABLE[(c ^ (bytes[i] as number)) & 0xff] as number) ^ (c >>> 8);
  return (c ^ 0xffffffff) >>> 0;
}

function decodeName(nameBytes: Buffer, flags: number): string {
  const limits = getLimits().package;
  if (nameBytes.length === 0) return unsafePath('', 'empty entry name');
  if (nameBytes.length > limits.maxEntryNameBytes) {
    return unsafePath(nameBytes.subarray(0, 32).toString('latin1'), `entry name longer than ${limits.maxEntryNameBytes} bytes`);
  }
  if ((flags & FLAG_UTF8) !== 0) {
    try {
      return new TextDecoder('utf-8', { fatal: true, ignoreBOM: true }).decode(nameBytes);
    } catch {
      return unsafePath(nameBytes.toString('latin1'), 'entry name is not valid UTF-8');
    }
  }
  // Without the UTF-8 flag the name is CP437 to some readers and UTF-8 to others: refuse the ambiguity.
  if (nameBytes.some((b) => b >= 0x80)) return unsafePath(nameBytes.toString('latin1'), 'non-ASCII entry name without the UTF-8 flag');
  return nameBytes.toString('latin1');
}

function checkPath(name: string): void {
  for (const ch of name) {
    if (isForbiddenNameRune(ch.codePointAt(0) as number)) unsafePath(name, 'control or invisible character in the name');
  }
  if (name.startsWith('/')) unsafePath(name, 'absolute path');
  if (name.includes('\\')) unsafePath(name, 'backslash in the name');
  if (name.includes(':')) unsafePath(name, 'drive letter or stream separator in the name');
  const path = name.endsWith('/') ? name.slice(0, -1) : name;
  for (const segment of path.split('/')) {
    if (segment === '') unsafePath(name, 'empty path segment');
    if (segment === '.' || segment === '..') unsafePath(name, `relative path segment "${segment}"`);
  }
}

class ZipParser {
  constructor(private readonly bytes: Buffer) {}

  private u16(at: number): number {
    return this.bytes.readUInt16LE(at);
  }

  private u32(at: number): number {
    return this.bytes.readUInt32LE(at);
  }

  parse(): Entry[] {
    const length = this.bytes.length;
    if (length < EOCD_SIZE) unreadable('too short to be a zip archive');
    const eocd = length - EOCD_SIZE;
    if (this.u32(eocd) !== SIG_END) {
      unreadable('no end-of-central-directory record at the end of the file (truncated, trailing bytes or an archive comment)');
    }
    const disk = this.u16(eocd + 4);
    const cdDisk = this.u16(eocd + 6);
    const onDisk = this.u16(eocd + 8);
    const count = this.u16(eocd + 10);
    const cdSize = this.u32(eocd + 12);
    const cdOffset = this.u32(eocd + 16);
    const commentLength = this.u16(eocd + 20);
    if (commentLength !== 0) unreadable('archive comments are not allowed');
    if (count === 0xffff || cdSize === 0xffffffff || cdOffset === 0xffffffff) unreadable('zip64 archives are not supported');
    if (length >= EOCD_SIZE + 20 && this.u32(eocd - 20) === SIG_ZIP64_LOCATOR) unreadable('zip64 archives are not supported');
    if (disk !== 0 || cdDisk !== 0 || onDisk !== count) unreadable('multi-disk archives are not supported');
    if (count === 0) unreadable('the archive is empty');
    if (count > getLimits().package.maxArchiveEntries) {
      fail('package.unexpected-entry', { detail: `the archive lists ${count} entries; a package has at most 4` });
    }
    if (cdOffset + cdSize !== eocd) unreadable('the central directory does not end where the end record starts');

    const entries = this.central(cdOffset, eocd, count);
    this.checkNames(entries);
    this.locals(entries, cdOffset);
    return entries;
  }

  private central(start: number, end: number, count: number): Entry[] {
    const entries: Entry[] = [];
    let at = start;
    for (let i = 0; i < count; i++) {
      if (at + CENTRAL_SIZE > end) unreadable('central directory is truncated');
      if (this.u32(at) !== SIG_CENTRAL) unreadable('bad central directory record');
      const versionNeeded = this.u16(at + 6);
      const flags = this.u16(at + 8);
      const method = this.u16(at + 10);
      const crc = this.u32(at + 16);
      const csize = this.u32(at + 20);
      const usize = this.u32(at + 24);
      const nameLength = this.u16(at + 28);
      const extraLength = this.u16(at + 30);
      const commentLen = this.u16(at + 32);
      const diskStart = this.u16(at + 34);
      const external = this.u32(at + 38);
      const localOffset = this.u32(at + 42);
      const nameAt = at + CENTRAL_SIZE;
      const extraAt = nameAt + nameLength;
      const next = extraAt + extraLength + commentLen;
      if (next > end) unreadable('central directory record overruns');
      const nameBytes = this.bytes.subarray(nameAt, extraAt);

      const name = decodeName(nameBytes, flags);
      checkPath(name);
      this.checkFlagsAndMethod(name, flags, method, versionNeeded);
      if (commentLen !== 0) unreadable('entry comments are not allowed');
      if (diskStart !== 0) unreadable('multi-disk archives are not supported');
      if (csize === 0xffffffff || usize === 0xffffffff || localOffset === 0xffffffff) unreadable('zip64 entries are not supported');
      this.checkExtra(extraAt, extraLength);
      if (method === METHOD_STORED && csize !== usize) unreadable(`stored entry ${name} has different compressed and real sizes`);
      this.checkAttributes(name, external);
      if (name.endsWith('/')) unexpectedEntry(name, 'directory entries are not allowed');
      entries.push({
        name,
        nameBytes,
        versionNeeded,
        flags,
        method,
        crc32: crc,
        compressedSize: csize,
        uncompressedSize: usize,
        localOffset,
        dataOffset: 0,
      });
      at = next;
    }
    if (at !== end) unreadable('unaccounted bytes in the central directory');
    return entries;
  }

  private checkFlagsAndMethod(name: string, flags: number, method: number, versionNeeded: number): void {
    if ((flags & (FLAG_ENCRYPTED | FLAG_STRONG_ENCRYPTION | FLAG_MASKED_HEADERS)) !== 0) unreadable(`${name} is encrypted`);
    if ((flags & FLAG_DATA_DESCRIPTOR) !== 0) unreadable(`${name} uses a data descriptor, which is not supported`);
    if ((flags & ~ALLOWED_FLAGS) !== 0) unreadable(`${name} has unsupported flags 0x${flags.toString(16)}`);
    if (method !== METHOD_STORED && method !== METHOD_DEFLATE) unreadable(`${name} uses unsupported compression method ${method}`);
    if (versionNeeded > MAX_VERSION_NEEDED) unreadable(`${name} needs zip version ${versionNeeded}, which is not supported`);
  }

  private checkExtra(at: number, extraLength: number): void {
    const end = at + extraLength;
    let p = at;
    while (p < end) {
      if (p + 4 > end) unreadable('malformed extra field');
      const id = this.u16(p);
      const size = this.u16(p + 2);
      if (p + 4 + size > end) unreadable('malformed extra field');
      if (id === EXTRA_ZIP64) unreadable('zip64 entries are not supported');
      if (id === EXTRA_AES) unreadable('encrypted entries are not supported');
      p += 4 + size;
    }
  }

  /** Rejects links and special files; the "version made by" host is not trusted, so both the Unix mode and the DOS bits are checked. */
  private checkAttributes(name: string, external: number): void {
    const mode = external >>> 16;
    if (mode !== 0) {
      const type = mode & 0xf000;
      if (type === 0xa000) unsafePath(name, 'symbolic link');
      if (type === 0x4000) unexpectedEntry(name, 'directory entries are not allowed');
      if (type !== 0x8000 && type !== 0) unsafePath(name, `special file (mode 0${mode.toString(8)})`);
    }
    const dos = external & 0xff;
    if ((dos & 0x08) !== 0) unsafePath(name, 'volume label entry');
    if ((dos & 0x10) !== 0) unexpectedEntry(name, 'directory entries are not allowed');
  }

  private checkNames(entries: readonly Entry[]): void {
    const seen = new Set<string>();
    const folded = new Map<string, string>();
    for (const e of entries) {
      if (seen.has(e.name)) unsafePath(e.name, 'duplicate entry name');
      seen.add(e.name);
      const key = e.name.toLowerCase();
      const other = folded.get(key);
      if (other !== undefined) unsafePath(e.name, `differs only by case from "${other}"`);
      folded.set(key, e.name);
    }
  }

  /** Checks every local header against its central record, and that local records tile the file from offset 0 up to the central directory. */
  private locals(entries: readonly Entry[], cdOffset: number): void {
    const byOffset = [...entries].sort((a, b) => a.localOffset - b.localOffset);
    let expected = 0;
    for (const e of byOffset) {
      if (e.localOffset !== expected) unreadable(e.localOffset < expected ? 'entries overlap' : `unaccounted bytes before ${e.name}`);
      const at = e.localOffset;
      if (at + LOCAL_SIZE > cdOffset) unreadable(`local header of ${e.name} overruns`);
      if (this.u32(at) !== SIG_LOCAL) unreadable(`bad local header for ${e.name}`);
      const nameLength = this.u16(at + 26);
      const extraLength = this.u16(at + 28);
      const nameAt = at + LOCAL_SIZE;
      const extraAt = nameAt + nameLength;
      const dataAt = extraAt + extraLength;
      if (dataAt > cdOffset) unreadable(`local header of ${e.name} overruns`);
      const localName = this.bytes.subarray(nameAt, extraAt);
      if (
        this.u16(at + 4) !== e.versionNeeded ||
        this.u16(at + 6) !== e.flags ||
        this.u16(at + 8) !== e.method ||
        this.u32(at + 14) !== e.crc32 ||
        this.u32(at + 18) !== e.compressedSize ||
        this.u32(at + 22) !== e.uncompressedSize ||
        !localName.equals(e.nameBytes)
      ) {
        unreadable(`local header of ${e.name} disagrees with the central directory`);
      }
      this.checkExtra(extraAt, extraLength);
      const dataEnd = dataAt + e.compressedSize;
      if (dataEnd > cdOffset) unreadable(`data of ${e.name} overruns`);
      e.dataOffset = dataAt;
      expected = dataEnd;
    }
    if (expected !== cdOffset) unreadable('unaccounted bytes before the central directory');
  }
}

const tooLargeEntry = (e: Entry): never =>
  fail('package.too-large', {
    field: printableName(e.name),
    detail: `${e.name} expands past its declared ${e.uncompressedSize} bytes; extraction stopped`,
  });

/**
 * The entry's bytes, inflated no further than the size it declares: a bomb stops at the
 * declared size, whatever its headers claim. A short entry, a CRC mismatch or a corrupt
 * deflate stream is `package.unreadable`. So is a deflate stream that does not end, or that
 * ends before the entry's declared compressed size (bytes left over), as in the app.
 */
function inflateEntry(archive: Buffer, e: Entry): Buffer {
  const raw = archive.subarray(e.dataOffset, e.dataOffset + e.compressedSize);
  let data: Buffer;
  let deflateInput: { consumed: number; declared: number } | undefined;
  if (e.method === METHOD_STORED) {
    data = Buffer.from(raw);
  } else {
    let consumed: number;
    try {
      // `info: true` gives the engine, whose `bytesWritten` is the input it used up: Node's
      // inflater stops silently at the end of the stream and ignores what follows.
      // The type declarations of @types/node do not model the `info` result; Node 24 returns
      // { buffer, engine } (checked by test/archive-deflate-end.test.ts).
      const inflated = inflateRawSync(raw, { info: true, maxOutputLength: Math.max(1, e.uncompressedSize) }) as unknown as {
        buffer: Buffer;
        engine: { bytesWritten: number };
      };
      data = inflated.buffer;
      consumed = inflated.engine.bytesWritten;
    } catch (error) {
      const code = (error as { code?: unknown }).code;
      if (code === 'ERR_BUFFER_TOO_LARGE') return tooLargeEntry(e);
      // Z_BUF_ERROR: the input ended before the stream did (the app's walker says the same).
      if (code === 'Z_BUF_ERROR') return unreadable(`${e.name} has a deflate stream that does not end`, e.name);
      return unreadable(`${e.name} has a corrupt deflate stream`, e.name);
    }
    deflateInput = { consumed, declared: raw.length };
  }
  if (data.length > e.uncompressedSize) return tooLargeEntry(e);
  if (data.length !== e.uncompressedSize) {
    return unreadable(`${e.name} holds ${data.length} bytes but declares ${e.uncompressedSize}`, e.name);
  }
  if (crc32(data) !== e.crc32) return unreadable(`${e.name} fails its CRC-32 check`, e.name);
  // Last, as in the app: on a stream that already gave the declared size and CRC-32.
  if (deflateInput !== undefined && deflateInput.consumed !== deflateInput.declared) {
    const extra = deflateInput.declared - deflateInput.consumed;
    return unreadable(`${e.name} has ${extra} bytes after its deflate stream`, e.name);
  }
  return data;
}

function checkDeclaredSize(e: Entry, limit: number): void {
  if (e.uncompressedSize > limit) {
    fail('package.too-large', { field: e.name, detail: `${e.name} declares ${e.uncompressedSize} bytes, limit is ${limit}` });
  }
}

/** Reads the archive's bytes the way the app's `ArchiveReader` does and returns its files, or the first error. */
export function readArchive(archive: Uint8Array): ReadResult {
  try {
    return { ok: true, files: readArchiveOrThrow(archive) };
  } catch (e) {
    if (e instanceof ArchiveError) return { ok: false, error: e.error };
    throw e;
  }
}

function readArchiveOrThrow(input: Uint8Array): PackageFiles {
  const limits = getLimits();
  if (input.length > limits.package.maxArchiveBytes) {
    fail('package.too-large', { detail: `archive is ${input.length} bytes, limit is ${limits.package.maxArchiveBytes}` });
  }
  // A private copy: the caller changing its buffer cannot alter what was checked.
  const archive = Buffer.from(input);
  const entries = new ZipParser(archive).parse();

  // Allowlist, first pass: anything that is not the manifest, the signature or a flat file name.
  for (const e of entries) {
    if (e.name !== MANIFEST_ENTRY && e.name !== SIGNATURE_ENTRY && !isFlatPackageFileName(e.name)) {
      unexpectedEntry(e.name, 'not a file the package layout allows');
    }
  }
  let total = 0;
  for (const e of entries) total += e.uncompressedSize;
  if (total > limits.package.maxPackageBytes) {
    fail('package.too-large', { detail: `entries declare ${total} bytes uncompressed, limit is ${limits.package.maxPackageBytes}` });
  }

  const byName = new Map(entries.map((e) => [e.name, e]));
  const manifestEntry = byName.get(MANIFEST_ENTRY);
  if (manifestEntry === undefined) unreadable('the archive has no manifest.json', MANIFEST_ENTRY);
  const manifestEntryChecked = manifestEntry as Entry;
  checkDeclaredSize(manifestEntryChecked, limits.manifest.maxManifestBytes);
  const manifest = inflateEntry(archive, manifestEntryChecked);
  checkEntryContent(MANIFEST_ENTRY, manifest, 'manifest');
  const names = manifestFileNames(manifest);

  // Allowlist, final pass, now that the manifest names the bundle and icon.
  const allowed = new Set([MANIFEST_ENTRY, SIGNATURE_ENTRY, names.bundle, ...(names.icon === undefined ? [] : [names.icon])]);
  for (const e of entries) if (!allowed.has(e.name)) unexpectedEntry(e.name, 'not named by the manifest');
  const bundleEntry = byName.get(names.bundle);
  if (bundleEntry === undefined) {
    fail('package.bundle-missing', { field: names.bundle, detail: 'the bundle named by the manifest is not in the archive' });
  }
  const iconEntry = names.icon === undefined ? undefined : byName.get(names.icon);
  if (names.icon !== undefined && iconEntry === undefined) {
    fail('manifest.invalid-field', { field: 'icon.file', value: names.icon, detail: 'the icon named by the manifest is not in the archive' });
  }
  if (iconEntry !== undefined) checkDeclaredSize(iconEntry, limits.icon.maxIconBytes);
  const signatureEntry = byName.get(SIGNATURE_ENTRY);
  if (signatureEntry !== undefined) checkDeclaredSize(signatureEntry, limits.package.maxSignatureBytes);

  // Extraction (in memory): bundle, icon, signature, each checked as it is read.
  const bundle = inflateEntry(archive, bundleEntry as Entry);
  checkEntryContent(names.bundle, bundle, 'bundle');
  let icon: Buffer | undefined;
  if (iconEntry !== undefined) {
    icon = inflateEntry(archive, iconEntry);
    checkEntryContent(iconEntry.name, icon, 'icon');
  }
  let signature: Buffer | undefined;
  if (signatureEntry !== undefined) {
    signature = inflateEntry(archive, signatureEntry);
    checkEntryContent(SIGNATURE_ENTRY, signature, 'signature');
  }
  return {
    manifest,
    bundleName: names.bundle,
    bundle,
    ...(names.icon === undefined || icon === undefined ? {} : { iconName: names.icon, icon }),
    ...(signature === undefined ? {} : { signature }),
  };
}

// ---------------------------------------------------------------- writer

/** DOS date 1980-01-01 and time 00:00:00: the zip epoch, so that archives are reproducible. */
const DOS_DATE = 0x0021;
const DOS_TIME = 0;
/** Version made by: Unix (3), specification 2.0 (20). */
const VERSION_MADE_BY = 0x0314;
const VERSION_NEEDED_STORED = 10;
/** Unix regular file, mode 0644, in the upper half of the external attributes. */
const EXTERNAL_ATTRIBUTES = 0x81a4 << 16;

export interface ArchiveEntry {
  readonly name: string;
  readonly data: Uint8Array;
}

/** The archive of `files`: entries manifest, bundle, icon, signature in that order, stored, with fixed header fields. */
export function packageEntries(files: PackageFiles): ArchiveEntry[] {
  return [
    { name: MANIFEST_ENTRY, data: files.manifest },
    { name: files.bundleName, data: files.bundle },
    ...(files.iconName === undefined || files.icon === undefined ? [] : [{ name: files.iconName, data: files.icon }]),
    ...(files.signature === undefined ? [] : [{ name: SIGNATURE_ENTRY, data: files.signature }]),
  ];
}

/** Writes a zip of `entries` in the canonical layout the app's reader accepts. */
export function writeArchive(entries: readonly ArchiveEntry[]): Buffer {
  const parts: Buffer[] = [];
  const central: Buffer[] = [];
  let offset = 0;
  for (const entry of entries) {
    const name = Buffer.from(entry.name, 'latin1');
    if (name.toString('latin1') !== entry.name || !/^[\x21-\x7e]+$/.test(entry.name)) {
      throw new Error(`entry name ${JSON.stringify(entry.name)} is not printable ASCII`);
    }
    const data = Buffer.from(entry.data);
    const crc = crc32(data);
    const local = Buffer.alloc(LOCAL_SIZE);
    local.writeUInt32LE(SIG_LOCAL, 0);
    local.writeUInt16LE(VERSION_NEEDED_STORED, 4);
    local.writeUInt16LE(0, 6);
    local.writeUInt16LE(METHOD_STORED, 8);
    local.writeUInt16LE(DOS_TIME, 10);
    local.writeUInt16LE(DOS_DATE, 12);
    local.writeUInt32LE(crc, 14);
    local.writeUInt32LE(data.length, 18);
    local.writeUInt32LE(data.length, 22);
    local.writeUInt16LE(name.length, 26);
    local.writeUInt16LE(0, 28);
    const header = Buffer.alloc(CENTRAL_SIZE);
    header.writeUInt32LE(SIG_CENTRAL, 0);
    header.writeUInt16LE(VERSION_MADE_BY, 4);
    header.writeUInt16LE(VERSION_NEEDED_STORED, 6);
    header.writeUInt16LE(0, 8);
    header.writeUInt16LE(METHOD_STORED, 10);
    header.writeUInt16LE(DOS_TIME, 12);
    header.writeUInt16LE(DOS_DATE, 14);
    header.writeUInt32LE(crc, 16);
    header.writeUInt32LE(data.length, 20);
    header.writeUInt32LE(data.length, 24);
    header.writeUInt16LE(name.length, 28);
    header.writeUInt32LE(EXTERNAL_ATTRIBUTES >>> 0, 38);
    header.writeUInt32LE(offset, 42);
    parts.push(local, name, data);
    central.push(header, name);
    offset += LOCAL_SIZE + name.length + data.length;
  }
  const centralBytes = Buffer.concat(central);
  const end = Buffer.alloc(EOCD_SIZE);
  end.writeUInt32LE(SIG_END, 0);
  end.writeUInt16LE(entries.length, 8);
  end.writeUInt16LE(entries.length, 10);
  end.writeUInt32LE(centralBytes.length, 12);
  end.writeUInt32LE(offset, 16);
  return Buffer.concat([...parts, centralBytes, end]);
}
