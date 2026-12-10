import { createHash } from 'node:crypto';
import { crc32, deflateSync } from 'node:zlib';

/** Edge length of the generated cover. */
export const COVER_SIZE = 240;

function chunk(type: string, data: Buffer): Buffer {
  const head = Buffer.alloc(4);
  head.writeUInt32BE(data.length);
  const body = Buffer.concat([Buffer.from(type, 'latin1'), data]);
  const tail = Buffer.alloc(4);
  tail.writeUInt32BE(crc32(body));
  return Buffer.concat([head, body, tail]);
}

/**
 * A deterministic generated cover (PNG, truecolour): a diagonal gradient between two colours derived
 * from the title id, with a lighter frame. No third-party artwork and no text.
 */
export function generateCover(titleId: string): Buffer {
  const h = createHash('sha256').update(`golpo-cover:${titleId}`).digest();
  const a = [h[0] ?? 0, h[1] ?? 0, h[2] ?? 0].map((v) => 40 + (v % 140));
  const b = [h[3] ?? 0, h[4] ?? 0, h[5] ?? 0].map((v) => 90 + (v % 140));
  const n = COVER_SIZE;
  const raw = Buffer.alloc(n * (n * 3 + 1));
  let p = 0;
  for (let y = 0; y < n; y++) {
    raw[p++] = 0; // filter type: none
    for (let x = 0; x < n; x++) {
      const frame = x < 8 || y < 8 || x >= n - 8 || y >= n - 8;
      const t = (x + y) / (2 * (n - 1));
      for (let c = 0; c < 3; c++) {
        const v = Math.round((a[c] ?? 0) * (1 - t) + (b[c] ?? 0) * t);
        raw[p++] = frame ? Math.min(255, v + 90) : v;
      }
    }
  }
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(n, 0);
  ihdr.writeUInt32BE(n, 4);
  ihdr[8] = 8; // bit depth
  ihdr[9] = 2; // truecolour
  return Buffer.concat([
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    chunk('IHDR', ihdr),
    chunk('IDAT', deflateSync(raw, { level: 9 })),
    chunk('IEND', Buffer.alloc(0)),
  ]);
}
