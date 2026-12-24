// The BitTorrent info hash of a `.torrent` file, with no dependency: the host offers SHA-256 only, so the SHA-1 is
// computed here. The hash is the SHA-1 of the bencoded `info` dictionary, taken from the file's own bytes.

/** Standard base64 (with or without padding) to bytes; `undefined` for any other character. */
export function base64ToBytes(text: string): Uint8Array | undefined {
  const clean = text.replace(/[\r\n=]/g, '');
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  const out = new Uint8Array(Math.floor((clean.length * 6) / 8));
  let bits = 0;
  let acc = 0;
  let n = 0;
  for (const ch of clean) {
    const v = alphabet.indexOf(ch);
    if (v < 0) return undefined;
    acc = (acc << 6) | v;
    bits += 6;
    if (bits >= 8) {
      bits -= 8;
      out[n++] = (acc >> bits) & 0xff;
      acc &= (1 << bits) - 1;
    }
  }
  return out;
}

/** SHA-1 as 40 lower-case hex digits. */
export function sha1Hex(data: Uint8Array): string {
  const words: number[] = [];
  const total = data.length + 9;
  const padded = Math.ceil(total / 64) * 64;
  const bytes = new Uint8Array(padded);
  bytes.set(data);
  bytes[data.length] = 0x80;
  const bitLength = data.length * 8;
  const view = new DataView(bytes.buffer);
  view.setUint32(padded - 8, Math.floor(bitLength / 0x100000000));
  view.setUint32(padded - 4, bitLength >>> 0);
  let h0 = 0x67452301;
  let h1 = 0xefcdab89;
  let h2 = 0x98badcfe;
  let h3 = 0x10325476;
  let h4 = 0xc3d2e1f0;
  const rol = (x: number, n: number): number => (x << n) | (x >>> (32 - n));
  for (let offset = 0; offset < padded; offset += 64) {
    for (let i = 0; i < 16; i += 1) words[i] = view.getUint32(offset + i * 4);
    for (let i = 16; i < 80; i += 1) words[i] = rol((words[i - 3] ?? 0) ^ (words[i - 8] ?? 0) ^ (words[i - 14] ?? 0) ^ (words[i - 16] ?? 0), 1);
    let a = h0;
    let b = h1;
    let c = h2;
    let d = h3;
    let e = h4;
    for (let i = 0; i < 80; i += 1) {
      let f: number;
      let k: number;
      if (i < 20) {
        f = (b & c) | (~b & d);
        k = 0x5a827999;
      } else if (i < 40) {
        f = b ^ c ^ d;
        k = 0x6ed9eba1;
      } else if (i < 60) {
        f = (b & c) | (b & d) | (c & d);
        k = 0x8f1bbcdc;
      } else {
        f = b ^ c ^ d;
        k = 0xca62c1d6;
      }
      const temp = (rol(a, 5) + f + e + k + (words[i] ?? 0)) | 0;
      e = d;
      d = c;
      c = rol(b, 30);
      b = a;
      a = temp;
    }
    h0 = (h0 + a) | 0;
    h1 = (h1 + b) | 0;
    h2 = (h2 + c) | 0;
    h3 = (h3 + d) | 0;
    h4 = (h4 + e) | 0;
  }
  return [h0, h1, h2, h3, h4].map((h) => (h >>> 0).toString(16).padStart(8, '0')).join('');
}

/** Index just past the bencoded value starting at `at`, or -1 when it is malformed. */
function skip(b: Uint8Array, at: number, depth: number): number {
  if (depth > 32 || at >= b.length) return -1;
  const c = b[at] as number;
  if (c === 0x69) {
    // i<digits>e
    let i = at + 1;
    while (i < b.length && b[i] !== 0x65) i += 1;
    return i < b.length && i > at + 1 ? i + 1 : -1;
  }
  if (c === 0x6c || c === 0x64) {
    let i = at + 1;
    while (i < b.length && b[i] !== 0x65) {
      i = skip(b, i, depth + 1);
      if (i < 0) return -1;
    }
    return i < b.length ? i + 1 : -1;
  }
  if (c >= 0x30 && c <= 0x39) {
    let i = at;
    let length = 0;
    while (i < b.length && (b[i] as number) >= 0x30 && (b[i] as number) <= 0x39) {
      length = length * 10 + ((b[i] as number) - 0x30);
      if (length > b.length) return -1;
      i += 1;
    }
    if (b[i] !== 0x3a) return -1;
    const end = i + 1 + length;
    return end <= b.length ? end : -1;
  }
  return -1;
}

/** The info hash (40 lower-case hex digits) of a `.torrent` file, or `undefined` when it is not one. */
export function infoHashOf(torrent: Uint8Array): string | undefined {
  if (torrent[0] !== 0x64) return undefined;
  let i = 1;
  while (i < torrent.length && torrent[i] !== 0x65) {
    const keyEnd = skip(torrent, i, 1);
    if (keyEnd < 0) return undefined;
    const colon = torrent.indexOf(0x3a, i);
    const key = String.fromCharCode(...torrent.subarray(colon + 1, keyEnd));
    const valueEnd = skip(torrent, keyEnd, 1);
    if (valueEnd < 0) return undefined;
    if (key === 'info') return torrent[keyEnd] === 0x64 ? sha1Hex(torrent.subarray(keyEnd, valueEnd)) : undefined;
    i = valueEnd;
  }
  return undefined;
}
