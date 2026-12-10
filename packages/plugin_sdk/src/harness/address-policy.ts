// Which resolved addresses `host.fetch` may connect to (task REF-113), ported
// from packages/golpo_plugin_host/lib/src/services/address_policy.dart and
// proven by the `addressCases` of the shared fetch-safety vectors.
//
// The mock host never resolves a name in replay mode. Record mode does
// connect, on the author's machine, so it applies the app's rule before every
// connection (vetted-transport.ts): every address a name resolves to must be
// public, otherwise the request is refused with `network` reason
// `address-not-allowed` and nothing is connected; a name with no address is
// `dns-failed`. That keeps plugin code under test from reaching the author's
// loopback, LAN, link-local or cloud metadata addresses through an allowlisted
// name that resolves there.

/** The app's AddressCategory. */
export type AddressCategory =
  | 'public'
  | 'unspecified'
  | 'loopback'
  | 'private'
  | 'sharedAddressSpace'
  | 'linkLocal'
  | 'multicast'
  | 'broadcast'
  | 'documentation'
  | 'benchmarking'
  | 'reserved';

const V4_BLOCKS: readonly (readonly [number, number, AddressCategory])[] = [
  [0x00000000, 8, 'unspecified'], // 0.0.0.0/8
  [0x0a000000, 8, 'private'], // 10.0.0.0/8
  [0x64400000, 10, 'sharedAddressSpace'], // 100.64.0.0/10
  [0x7f000000, 8, 'loopback'], // 127.0.0.0/8
  [0xa9fe0000, 16, 'linkLocal'], // 169.254.0.0/16
  [0xac100000, 12, 'private'], // 172.16.0.0/12
  [0xc0000200, 24, 'documentation'], // 192.0.2.0/24
  [0xc0000000, 24, 'reserved'], // 192.0.0.0/24
  [0xc0586300, 24, 'reserved'], // 192.88.99.0/24
  [0xc0a80000, 16, 'private'], // 192.168.0.0/16
  [0xc6120000, 15, 'benchmarking'], // 198.18.0.0/15
  [0xc6336400, 24, 'documentation'], // 198.51.100.0/24
  [0xcb007100, 24, 'documentation'], // 203.0.113.0/24
  [0xe0000000, 4, 'multicast'], // 224.0.0.0/4
  [0xffffffff, 32, 'broadcast'], // 255.255.255.255/32
  [0xf0000000, 4, 'reserved'], // 240.0.0.0/4
];

function classifyV4(b: readonly number[], offset = 0): AddressCategory {
  const v = (((b[offset] as number) << 24) | ((b[offset + 1] as number) << 16) | ((b[offset + 2] as number) << 8) | (b[offset + 3] as number)) >>> 0;
  for (const [network, length, category] of V4_BLOCKS) {
    const mask = length === 0 ? 0 : (0xffffffff << (32 - length)) >>> 0;
    if ((v & mask) >>> 0 === network) return category;
  }
  return 'public';
}

const v4Of = (b: readonly number[], i0: number, i1: number, i2: number, i3: number): AddressCategory =>
  classifyV4([b[i0] as number, b[i1] as number, b[i2] as number, b[i3] as number]);

function zero(b: readonly number[], from: number, to: number): boolean {
  for (let i = from; i < to; i++) if (b[i] !== 0) return false;
  return true;
}

function worst(categories: readonly AddressCategory[]): AddressCategory {
  return categories.find((c) => c !== 'public') ?? 'public';
}

function classifyV6(b: readonly number[]): AddressCategory {
  if (zero(b, 0, 15)) {
    if (b[15] === 0) return 'unspecified';
    if (b[15] === 1) return 'loopback';
  }
  // IPv4-compatible ::/96 and IPv4-mapped ::ffff:0:0/96.
  if (zero(b, 0, 10) && ((b[10] === 0 && b[11] === 0) || (b[10] === 0xff && b[11] === 0xff))) return classifyV4(b, 12);
  const w = (i: number): number => (((b[2 * i] as number) << 8) | (b[2 * i + 1] as number)) >>> 0;
  const [w0, w1, w2] = [w(0), w(1), w(2)];
  // NAT64 well-known prefix 64:ff9b::/96.
  if (w0 === 0x0064 && w1 === 0xff9b && zero(b, 4, 12)) return classifyV4(b, 12);
  // NAT64 local-use prefix 64:ff9b:1::/48: every RFC 6052 layout (see the Dart source).
  if (w0 === 0x0064 && w1 === 0xff9b && w2 === 0x0001) {
    const layouts = [v4Of(b, 6, 7, 9, 10), v4Of(b, 7, 9, 10, 11), v4Of(b, 9, 10, 11, 12), v4Of(b, 12, 13, 14, 15)].filter((c) => c !== 'unspecified');
    return layouts.length === 0 ? 'unspecified' : worst(layouts);
  }
  const b0 = b[0] as number;
  const b1 = b[1] as number;
  if (b0 === 0xff) return 'multicast';
  if (b0 === 0xfe && (b1 & 0xc0) === 0x80) return 'linkLocal';
  if (b0 === 0xfe && (b1 & 0xc0) === 0xc0) return 'private';
  if ((b0 & 0xfe) === 0xfc) return 'private';
  if ((b0 & 0xe0) !== 0x20) return 'reserved';
  if (w0 === 0x2001 && w1 === 0x0db8) return 'documentation';
  if (w0 === 0x3fff && (w1 & 0xf000) === 0) return 'documentation';
  if (w0 === 0x2001 && w1 === 0x0002 && w2 === 0) return 'benchmarking';
  if (w0 === 0x2001 && (w1 & 0xfff0) === 0x0010) return 'reserved';
  if (w0 === 0x2001 && (w1 & 0xfff0) === 0x0020) return 'reserved';
  if (w0 === 0x2002) return classifyV4(b, 2);
  if (w0 === 0x2001 && w1 === 0) {
    const client = [12, 13, 14, 15].map((i) => (b[i] as number) ^ 0xff);
    return worst([classifyV4(b, 4), classifyV4(client)]);
  }
  return 'public';
}

const DOTTED_QUAD = /^(?:(?:25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])\.){3}(?:25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])$/;

function parseV4(text: string): number[] | undefined {
  return DOTTED_QUAD.test(text) ? text.split('.').map(Number) : undefined;
}

function parseV6(text: string): number[] | undefined {
  let s = text;
  let tail: number[] | undefined;
  const lastColon = s.lastIndexOf(':');
  if (lastColon < 0) return undefined;
  if (s.substring(lastColon + 1).includes('.')) {
    tail = parseV4(s.substring(lastColon + 1));
    if (tail === undefined) return undefined;
    s = `${s.substring(0, lastColon + 1)}0:0`;
  }
  const halves = s.split('::');
  if (halves.length > 2) return undefined;
  const groupsOf = (part: string): string[] => (part === '' ? [] : part.split(':'));
  let groups: string[];
  if (halves.length === 2) {
    const a = groupsOf(halves[0] as string);
    const b = groupsOf(halves[1] as string);
    const fill = 8 - a.length - b.length;
    if (fill < 1) return undefined;
    groups = [...a, ...new Array<string>(fill).fill('0'), ...b];
  } else {
    groups = groupsOf(s);
  }
  if (groups.length !== 8 || !groups.every((g) => /^[0-9A-Fa-f]{1,4}$/.test(g))) return undefined;
  const bytes = groups.flatMap((g) => {
    const v = parseInt(g, 16);
    return [v >> 8, v & 0xff];
  });
  if (tail !== undefined) bytes.splice(12, 4, ...tail);
  return bytes;
}

/**
 * The category of an address written as text (`93.184.215.14`, `::ffff:7f00:1`, `[fe80::1%en0]`), as the app's
 * classifyAddressText: anything that is not a strict address is `reserved`.
 */
export function classifyAddress(text: string): AddressCategory {
  let t = text;
  if (t.startsWith('[') && t.endsWith(']')) t = t.substring(1, t.length - 1);
  const zone = t.indexOf('%');
  if (zone >= 0) {
    if (!t.includes(':')) return 'reserved';
    t = t.substring(0, zone);
  }
  if (!/^[0-9A-Fa-f:.]+$/.test(t)) return 'reserved';
  if (!t.includes(':')) {
    const v4 = parseV4(t);
    return v4 === undefined ? 'reserved' : classifyV4(v4);
  }
  const v6 = parseV6(t);
  return v6 === undefined ? 'reserved' : classifyV6(v6);
}

/** The refusal for a resolved address set, or undefined when every address may be connected. */
export function vetAddresses(addresses: readonly string[]): 'dns-failed' | 'address-not-allowed' | undefined {
  if (addresses.length === 0) return 'dns-failed';
  return addresses.every((a) => classifyAddress(a) === 'public') ? undefined : 'address-not-allowed';
}
