// A zip writer and reader for the unsigned IPA (add-open-distribution task 3.2). No dependency (node:zlib only).
//
// The writer is REPRODUCIBLE: the same app folder gives the same bytes. Entries are sorted by the bytes of their names
// (`Payload/` first, folders get an entry of their own), every entry carries the fixed time 1980-01-01 00:00:00 (the
// earliest time a zip can say), mode 0755 for folders and files with any executable bit and 0644 for other files (the
// owner, group and other bits of the build are not kept, only whether the file runs), symbolic links are stored AS
// links (their target is the content, the Unix mode says link) and no extra field (no time, no user id) is written.
// Files are deflated at level 9; the bytes of a deflate stream depend on the zlib of the Node that runs this, so two
// different Node versions can give two different but equally valid files (the content is the same).
//
// The reader parses the central directory, so what it says is what an unzip tool says. It refuses zip64 and encryption.
import { createHash } from 'node:crypto';
import { lstatSync, readFileSync, readdirSync, readlinkSync } from 'node:fs';
import { join } from 'node:path';
import { deflateRawSync, inflateRawSync } from 'node:zlib';

const CRC_TABLE = Array.from({ length: 256 }, (_, n) => {
  let c = n;
  for (let k = 0; k < 8; k += 1) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
  return c >>> 0;
});
/** CRC-32 of a buffer (zlib.crc32 needs a newer Node than the tools promise). */
export function crc32(buf) {
  let c = 0xffffffff;
  for (const byte of buf) c = CRC_TABLE[(c ^ byte) & 0xff] ^ (c >>> 8);
  return (c ^ 0xffffffff) >>> 0;
}

/** 1980-01-01 00:00:00 as a zip (MS-DOS) date and time. */
export const FIXED_DOS_DATE = 0x21;
export const FIXED_DOS_TIME = 0;
const S_IFMT = 0o170000;
const S_IFLNK = 0o120000;
const S_IFDIR = 0o040000;
const S_IFREG = 0o100000;

export const isLink = (mode) => (mode & S_IFMT) === S_IFLNK;
export const isDir = (mode) => (mode & S_IFMT) === S_IFDIR;

/** The entries of an app folder, as { path, mode, data } with `mode` the Unix mode the zip will carry. Sorted by name bytes. */
export function entriesOfFolder(appDir, zipRoot) {
  const entries = [{ path: `${zipRoot}/`, mode: S_IFDIR | 0o755, data: Buffer.alloc(0) }];
  const walk = (dir, prefix) => {
    for (const name of readdirSync(dir)) {
      const full = join(dir, name);
      const stat = lstatSync(full);
      const path = `${prefix}${name}`;
      if (stat.isSymbolicLink()) {
        entries.push({ path, mode: S_IFLNK | 0o755, data: Buffer.from(readlinkSync(full)) });
      } else if (stat.isDirectory()) {
        entries.push({ path: `${path}/`, mode: S_IFDIR | 0o755, data: Buffer.alloc(0) });
        walk(full, `${path}/`);
      } else if (stat.isFile()) {
        entries.push({ path, mode: S_IFREG | (stat.mode & 0o111 ? 0o755 : 0o644), data: readFileSync(full) });
      } else {
        throw new Error(`${full}: neither a file, a folder nor a link; it cannot go into an IPA`);
      }
    }
  };
  walk(appDir, `${zipRoot}/`);
  return entries.sort((a, b) => Buffer.compare(Buffer.from(a.path), Buffer.from(b.path)));
}

/** Zips `entries` ({ path, mode, data }, in the given order) into one Buffer. */
export function zipEntries(entries) {
  const local = [];
  const central = [];
  let offset = 0;
  for (const { path, mode, data } of entries) {
    const name = Buffer.from(path);
    const flags = /^[\x20-\x7e]*$/.test(path) ? 0 : 0x800; // bit 11: the name is UTF-8
    const stored = isDir(mode) || isLink(mode) || data.length === 0;
    const body = stored ? data : deflateRawSync(data, { level: 9 });
    const method = stored || body.length >= data.length ? 0 : 8;
    const content = method === 0 ? data : body;
    const crc = crc32(data);
    const head = Buffer.alloc(30);
    head.writeUInt32LE(0x04034b50, 0);
    head.writeUInt16LE(20, 4); // version needed
    head.writeUInt16LE(flags, 6);
    head.writeUInt16LE(method, 8);
    head.writeUInt16LE(FIXED_DOS_TIME, 10);
    head.writeUInt16LE(FIXED_DOS_DATE, 12);
    head.writeUInt32LE(crc, 14);
    head.writeUInt32LE(content.length, 18);
    head.writeUInt32LE(data.length, 22);
    head.writeUInt16LE(name.length, 26);
    head.writeUInt16LE(0, 28);
    local.push(head, name, content);
    const cd = Buffer.alloc(46);
    cd.writeUInt32LE(0x02014b50, 0);
    cd.writeUInt16LE((3 << 8) | 20, 4); // made by: Unix, zip 2.0
    cd.writeUInt16LE(20, 6);
    cd.writeUInt16LE(flags, 8);
    cd.writeUInt16LE(method, 10);
    cd.writeUInt16LE(FIXED_DOS_TIME, 12);
    cd.writeUInt16LE(FIXED_DOS_DATE, 14);
    cd.writeUInt32LE(crc, 16);
    cd.writeUInt32LE(content.length, 20);
    cd.writeUInt32LE(data.length, 24);
    cd.writeUInt16LE(name.length, 28);
    cd.writeUInt32LE(((mode & 0xffff) << 16) >>> 0, 38); // external attributes: the Unix mode
    cd.writeUInt32LE(offset, 42);
    central.push(cd, name);
    offset += 30 + name.length + content.length;
  }
  const centralBuf = Buffer.concat(central);
  const end = Buffer.alloc(22);
  end.writeUInt32LE(0x06054b50, 0);
  end.writeUInt16LE(entries.length, 8);
  end.writeUInt16LE(entries.length, 10);
  end.writeUInt32LE(centralBuf.length, 12);
  end.writeUInt32LE(offset, 16);
  return Buffer.concat([...local, centralBuf, end]);
}

/** Packs `appDir` as `<zipRoot>/...` (for the IPA: `Payload/Runner.app`, the entry `Payload/` first). */
export function packApp(appDir, appName) {
  const inner = entriesOfFolder(appDir, `Payload/${appName}`);
  return zipEntries([{ path: 'Payload/', mode: S_IFDIR | 0o755, data: Buffer.alloc(0) }, ...inner]);
}

/**
 * Reads a zip: { entries: [{ name, mode, dosDate, dosTime, size, method, flags }], read(entry) -> Buffer }.
 * Throws an Error with a reason for anything that is not a plain zip.
 */
export function readZip(buf) {
  let end = -1;
  for (let i = buf.length - 22; i >= Math.max(0, buf.length - 22 - 0xffff); i -= 1) {
    if (buf.readUInt32LE(i) === 0x06054b50) {
      end = i;
      break;
    }
  }
  if (end < 0) throw new Error('not a zip file (no end-of-central-directory record)');
  const count = buf.readUInt16LE(end + 10);
  const cdSize = buf.readUInt32LE(end + 12);
  const cdOffset = buf.readUInt32LE(end + 16);
  if (count === 0xffff || cdOffset === 0xffffffff || cdSize === 0xffffffff) throw new Error('zip64 archives are not supported');
  const entries = [];
  let p = cdOffset;
  for (let i = 0; i < count; i += 1) {
    if (buf.readUInt32LE(p) !== 0x02014b50) throw new Error(`broken central directory at entry ${i}`);
    const flags = buf.readUInt16LE(p + 8);
    if (flags & 1) throw new Error('an encrypted entry');
    const nameLength = buf.readUInt16LE(p + 28);
    const extraLength = buf.readUInt16LE(p + 30);
    const commentLength = buf.readUInt16LE(p + 32);
    const madeBy = buf.readUInt16LE(p + 4) >> 8;
    const external = buf.readUInt32LE(p + 38);
    const name = buf.subarray(p + 46, p + 46 + nameLength).toString('utf8');
    const unixMode = madeBy === 3 ? external >>> 16 : 0;
    entries.push({
      name,
      flags,
      method: buf.readUInt16LE(p + 10),
      dosTime: buf.readUInt16LE(p + 12),
      dosDate: buf.readUInt16LE(p + 14),
      crc: buf.readUInt32LE(p + 16),
      compressedSize: buf.readUInt32LE(p + 20),
      size: buf.readUInt32LE(p + 24),
      mode: unixMode || (name.endsWith('/') ? S_IFDIR | 0o755 : S_IFREG | 0o644),
      hasUnixMode: madeBy === 3,
      offset: buf.readUInt32LE(p + 42),
    });
    p += 46 + nameLength + extraLength + commentLength;
  }
  const read = (entry) => {
    const o = entry.offset;
    if (buf.readUInt32LE(o) !== 0x04034b50) throw new Error(`${entry.name}: broken local header`);
    const start = o + 30 + buf.readUInt16LE(o + 26) + buf.readUInt16LE(o + 28);
    const raw = buf.subarray(start, start + entry.compressedSize);
    let data;
    if (entry.method === 0) data = raw;
    else if (entry.method === 8) data = inflateRawSync(raw);
    else throw new Error(`${entry.name}: compression method ${entry.method} is not supported`);
    if (data.length !== entry.size || crc32(data) !== entry.crc) throw new Error(`${entry.name}: the content does not match its size and CRC-32 (damaged file)`);
    return data;
  };
  return { entries, read };
}

export const sha256 = (buf) => createHash('sha256').update(buf).digest('hex');
