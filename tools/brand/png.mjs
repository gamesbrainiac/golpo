// Minimal PNG decode (8-bit, non-interlaced RGB or RGBA) and encode, with node:zlib only. Headless Chrome writes
// RGBA screenshots; the iOS icon must have no alpha channel at all, so it is re-encoded as RGB here.
import { deflateSync, inflateSync } from 'node:zlib';

const SIGNATURE = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);

const CRC_TABLE = (() => {
  const t = new Uint32Array(256);
  for (let n = 0; n < 256; n++) {
    let c = n;
    for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
    t[n] = c >>> 0;
  }
  return t;
})();
const crc32 = (buf) => {
  let c = 0xffffffff;
  for (const b of buf) c = CRC_TABLE[(c ^ b) & 0xff] ^ (c >>> 8);
  return (c ^ 0xffffffff) >>> 0;
};

/** The header fields of a PNG file. */
export function pngInfo(buf) {
  if (!buf.subarray(0, 8).equals(SIGNATURE)) throw new Error('not a PNG file');
  let hasTrns = false;
  for (let o = 8; o < buf.length; ) {
    const len = buf.readUInt32BE(o);
    if (buf.toString('latin1', o + 4, o + 8) === 'tRNS') hasTrns = true;
    o += 12 + len;
  }
  return {
    width: buf.readUInt32BE(16),
    height: buf.readUInt32BE(20),
    bitDepth: buf[24],
    colourType: buf[25],
    interlace: buf[28],
    // colour types 4 and 6 carry an alpha channel; a tRNS chunk makes colour types 0, 2 and 3 transparent too
    hasAlpha: buf[25] === 4 || buf[25] === 6 || hasTrns,
  };
}

export function decodePng(buf) {
  const info = pngInfo(buf);
  if (info.bitDepth !== 8 || info.interlace !== 0 || (info.colourType !== 2 && info.colourType !== 6)) {
    throw new Error('only 8-bit non-interlaced RGB and RGBA PNGs are supported');
  }
  const idat = [];
  for (let o = 8; o < buf.length; ) {
    const len = buf.readUInt32BE(o);
    if (buf.toString('latin1', o + 4, o + 8) === 'IDAT') idat.push(buf.subarray(o + 8, o + 8 + len));
    o += 12 + len;
  }
  const bpp = info.colourType === 6 ? 4 : 3;
  const stride = info.width * bpp;
  const raw = inflateSync(Buffer.concat(idat));
  const px = Buffer.alloc(stride * info.height);
  for (let y = 0; y < info.height; y++) {
    const filter = raw[y * (stride + 1)];
    const line = raw.subarray(y * (stride + 1) + 1, (y + 1) * (stride + 1));
    for (let i = 0; i < stride; i++) {
      const a = i >= bpp ? px[y * stride + i - bpp] : 0;
      const b = y > 0 ? px[(y - 1) * stride + i] : 0;
      const c = i >= bpp && y > 0 ? px[(y - 1) * stride + i - bpp] : 0;
      let v = line[i];
      if (filter === 1) v += a;
      else if (filter === 2) v += b;
      else if (filter === 3) v += (a + b) >> 1;
      else if (filter === 4) {
        const p = a + b - c;
        const pa = Math.abs(p - a);
        const pb = Math.abs(p - b);
        const pc = Math.abs(p - c);
        v += pa <= pb && pa <= pc ? a : pb <= pc ? b : c;
      }
      px[y * stride + i] = v & 0xff;
    }
  }
  return { width: info.width, height: info.height, channels: bpp, pixels: px };
}

const chunk = (type, data) => {
  const body = Buffer.concat([Buffer.from(type, 'latin1'), data]);
  const out = Buffer.alloc(body.length + 8);
  out.writeUInt32BE(data.length, 0);
  body.copy(out, 4);
  out.writeUInt32BE(crc32(body), body.length + 4);
  return out;
};

/** Encodes 8-bit RGB (channels 3) or RGBA (channels 4) pixels. */
export function encodePng({ width, height, channels, pixels }) {
  const stride = width * channels;
  const raw = Buffer.alloc((stride + 1) * height);
  for (let y = 0; y < height; y++) {
    raw[y * (stride + 1)] = 0;
    pixels.copy(raw, y * (stride + 1) + 1, y * stride, (y + 1) * stride);
  }
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(width, 0);
  ihdr.writeUInt32BE(height, 4);
  ihdr[8] = 8;
  ihdr[9] = channels === 4 ? 6 : 2;
  return Buffer.concat([SIGNATURE, chunk('IHDR', ihdr), chunk('IDAT', deflateSync(raw, { level: 9 })), chunk('IEND', Buffer.alloc(0))]);
}

/** The same picture without its alpha channel; it must be fully opaque. */
export function dropAlpha(png) {
  const d = decodePng(png);
  if (d.channels === 3) return png;
  const rgb = Buffer.alloc(d.width * d.height * 3);
  for (let i = 0, j = 0; i < d.pixels.length; i += 4) {
    if (d.pixels[i + 3] !== 255) throw new Error('the iOS icon must be fully opaque before its alpha channel is dropped');
    rgb[j++] = d.pixels[i];
    rgb[j++] = d.pixels[i + 1];
    rgb[j++] = d.pixels[i + 2];
  }
  return encodePng({ width: d.width, height: d.height, channels: 3, pixels: rgb });
}
