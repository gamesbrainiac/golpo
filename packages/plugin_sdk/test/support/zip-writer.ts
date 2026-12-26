// Test-only zip writer that can build the hostile archives of the shared vectors. It mirrors
// tools/plugin-fixtures/lib/zip_builder.dart for the cases the vectors can express (entry names
// written exactly, stored or deflated, regular files, symbolic links, directories and FIFOs) and
// is deliberately independent of src/package/archive.ts, so the reader under test never reads
// what its own writer wrote.
import { deflateRawSync } from 'node:zlib';

export type EntryKind = 'file' | 'symlink' | 'directory' | 'fifo';

export interface TestZipEntry {
  readonly name: string;
  readonly data: Uint8Array;
  readonly method?: 'stored' | 'deflate';
  readonly kind?: EntryKind;
  /** Written as the entry's compressed bytes instead of deflating `data` (to build damaged streams). */
  readonly compressed?: Uint8Array;
}

const EXTERNAL: Record<EntryKind, number> = {
  file: 0x81a4,
  symlink: 0xa1ff,
  directory: 0x41ed,
  fifo: 0x11a4,
};

function crc32(bytes: Uint8Array): number {
  let c = 0xffffffff;
  for (const byte of bytes) {
    c ^= byte;
    for (let k = 0; k < 8; k++) c = (c & 1) !== 0 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
  }
  return (c ^ 0xffffffff) >>> 0;
}

/** A plain zip (version needed 20, no extra fields, no comments, local and central headers identical). */
export function buildTestZip(entries: readonly TestZipEntry[]): Buffer {
  const out: Buffer[] = [];
  const central: Buffer[] = [];
  let offset = 0;
  for (const e of entries) {
    const name = Buffer.from(e.name, 'utf8');
    const stored = (e.method ?? 'deflate') === 'stored';
    const data = Buffer.from(e.data);
    const payload = e.compressed !== undefined ? Buffer.from(e.compressed) : stored ? data : deflateRawSync(data, { level: 9 });
    const crc = crc32(data);
    const method = stored ? 0 : 8;
    const local = Buffer.alloc(30);
    local.writeUInt32LE(0x04034b50, 0);
    local.writeUInt16LE(20, 4);
    local.writeUInt16LE(0, 6);
    local.writeUInt16LE(method, 8);
    local.writeUInt16LE(0, 10);
    local.writeUInt16LE(0x5a21, 12);
    local.writeUInt32LE(crc, 14);
    local.writeUInt32LE(payload.length, 18);
    local.writeUInt32LE(data.length, 22);
    local.writeUInt16LE(name.length, 26);
    local.writeUInt16LE(0, 28);
    const header = Buffer.alloc(46);
    header.writeUInt32LE(0x02014b50, 0);
    header.writeUInt16LE(0x0314, 4);
    header.writeUInt16LE(20, 6);
    header.writeUInt16LE(0, 8);
    header.writeUInt16LE(method, 10);
    header.writeUInt16LE(0, 12);
    header.writeUInt16LE(0x5a21, 14);
    header.writeUInt32LE(crc, 16);
    header.writeUInt32LE(payload.length, 20);
    header.writeUInt32LE(data.length, 24);
    header.writeUInt16LE(name.length, 28);
    header.writeUInt32LE(((EXTERNAL[e.kind ?? 'file'] << 16) >>> 0), 38);
    header.writeUInt32LE(offset, 42);
    out.push(local, name, payload);
    central.push(header, name);
    offset += 30 + name.length + payload.length;
  }
  const cd = Buffer.concat(central);
  const end = Buffer.alloc(22);
  end.writeUInt32LE(0x06054b50, 0);
  end.writeUInt16LE(entries.length, 8);
  end.writeUInt16LE(entries.length, 10);
  end.writeUInt32LE(cd.length, 12);
  end.writeUInt32LE(offset, 16);
  return Buffer.concat([...out, cd, end]);
}
