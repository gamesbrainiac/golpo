// A minimal, dependency-free reader of zip files (JAR, AAR): the entry names and, on demand, an entry's bytes.
// Only what the notice tool needs: stored and deflated entries, no encryption, no zip64.
import { readFileSync } from 'node:fs';
import { inflateRawSync } from 'node:zlib';

/** Map of entry name -> () => Buffer, for the zip held in `bytes` (a Buffer). */
export function readZipBytes(bytes) {
  let end = bytes.length - 22;
  while (end >= 0 && bytes.readUInt32LE(end) !== 0x06054b50) end--;
  if (end < 0) throw new Error('not a zip file');
  const count = bytes.readUInt16LE(end + 10);
  let pos = bytes.readUInt32LE(end + 16);
  const entries = new Map();
  for (let i = 0; i < count; i++) {
    if (bytes.readUInt32LE(pos) !== 0x02014b50) throw new Error('damaged zip directory');
    const method = bytes.readUInt16LE(pos + 10);
    const size = bytes.readUInt32LE(pos + 20);
    const nameLength = bytes.readUInt16LE(pos + 28);
    const extraLength = bytes.readUInt16LE(pos + 30);
    const commentLength = bytes.readUInt16LE(pos + 32);
    const offset = bytes.readUInt32LE(pos + 42);
    const name = bytes.toString('utf8', pos + 46, pos + 46 + nameLength);
    entries.set(name, () => {
      const start = offset + 30 + bytes.readUInt16LE(offset + 26) + bytes.readUInt16LE(offset + 28);
      const data = bytes.subarray(start, start + size);
      if (method === 0) return data;
      if (method === 8) return inflateRawSync(data);
      throw new Error(`unsupported zip method ${method} for ${name}`);
    });
    pos += 46 + nameLength + extraLength + commentLength;
  }
  return entries;
}

export const readZip = (file) => readZipBytes(readFileSync(file));
